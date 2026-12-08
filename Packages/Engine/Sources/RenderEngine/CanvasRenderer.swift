import Foundation
import Geometry
import Metal
import QuartzCore
import simd

/// Renderer Metal của canvas.
///
/// Mỗi frame: vùng nhìn → truy vấn R-tree → chọn LOD → ghi instance của đối tượng thấy được vào
/// buffer (triple buffering) → 3 lượt vẽ instanced: connector, shape (+ đầu mũi tên), text.
@MainActor
public final class CanvasRenderer {
    public nonisolated static let colorPixelFormat: MTLPixelFormat = .bgra8Unorm
    public nonisolated static let maxFramesInFlight = 3

    public let device: any MTLDevice
    public let commandQueue: any MTLCommandQueue
    public let stats = FrameStatsCollector()
    public var clearColor = MTLClearColor(red: 0.97, green: 0.97, blue: 0.97, alpha: 1)

    private let shapePipeline: any MTLRenderPipelineState
    private let segmentPipeline: any MTLRenderPipelineState
    private let glyphPipeline: any MTLRenderPipelineState
    private let atlas: GlyphAtlas
    private let inFlight = DispatchSemaphore(value: maxFramesInFlight)

    private var scene: PreparedScene?
    private var frames: [FrameBuffers] = []
    private var frameIndex = 0
    private var visibleScratch: [Int] = []

    public struct FrameReport: Sendable {
        public var cpuMs: Double
        public var stats: FrameStats
    }

    private struct FrameBuffers {
        var shapes: any MTLBuffer
        var segments: any MTLBuffer
        var glyphs: any MTLBuffer
    }

    public init?(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(),
              let atlas = GlyphAtlas(device: device),
              let library = try? device.makeLibrary(source: ShaderSource.metal, options: nil)
        else { return nil }

        func pipeline(_ vertex: String, _ fragment: String) -> (any MTLRenderPipelineState)? {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex)
            desc.fragmentFunction = library.makeFunction(name: fragment)
            let color = desc.colorAttachments[0]!
            color.pixelFormat = Self.colorPixelFormat
            color.isBlendingEnabled = true
            color.rgbBlendOperation = .add
            color.alphaBlendOperation = .add
            color.sourceRGBBlendFactor = .one          // màu đã nhân alpha
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: desc)
        }

        guard let shape = pipeline("shapeVertex", "shapeFragment"),
              let segment = pipeline("segmentVertex", "segmentFragment"),
              let glyph = pipeline("glyphVertex", "glyphFragment")
        else { return nil }

        self.device = device
        self.commandQueue = queue
        self.atlas = atlas
        self.shapePipeline = shape
        self.segmentPipeline = segment
        self.glyphPipeline = glyph
    }

    /// Thay toàn bộ nội dung. Nhãn đã xếp chữ được cache theo nội dung, buffer GPU chỉ cấp phát lại
    /// khi không đủ chỗ, nên dựng lại thường xuyên (mỗi bước kéo) vẫn rẻ.
    /// TODO: cập nhật R-tree tăng dần theo đối tượng đổi thay vì dựng lại.
    public func setDisplayList(_ list: DisplayList) {
        let prepared = PreparedScene(list, atlas: atlas)
        scene = prepared
        let need = (shapes: prepared.shapes.count + prepared.arrows.count,
                    segments: prepared.segments.count, glyphs: prepared.glyphs.count)
        let fits = frames.first.map {
            $0.shapes.length >= need.shapes * MemoryLayout<GPUShape>.stride
                && $0.segments.length >= need.segments * MemoryLayout<GPUSegment>.stride
                && $0.glyphs.length >= need.glyphs * MemoryLayout<GPUGlyph>.stride
        } ?? false
        guard !fits else { return }

        // Buffer đang được GPU đọc: chờ xong rồi mới thay. Cấp dư 50% để lần sau khỏi cấp lại.
        drainInFlightFrames()
        func grow(_ n: Int) -> Int { n + n / 2 + 64 }
        frames = (0 ..< Self.maxFramesInFlight).compactMap { _ in
            guard
                let s = makeBuffer(GPUShape.self, count: grow(need.shapes)),
                let g = makeBuffer(GPUSegment.self, count: grow(need.segments)),
                let t = makeBuffer(GPUGlyph.self, count: grow(need.glyphs))
            else { return nil }
            return FrameBuffers(shapes: s, segments: g, glyphs: t)
        }
    }

    public var glyphAtlasIsFull: Bool { atlas.isFull }

    /// Shape trên cùng (chỉ số trong display list) chứa điểm thế giới `p`.
    public func hitTest(_ p: Point) -> Int? {
        guard let scene else { return nil }
        var hits: [Int] = []
        scene.shapeIndex.query(Rect(origin: p, size: Size(width: 0, height: 0)), into: &hits)
        return hits.filter { i in
            let s = scene.shapes[i], d = simd_abs(SIMD2<Float>(p - s.center))
            return d.x <= s.halfSize.x && d.y <= s.halfSize.y
        }.max()
    }

    /// Vẽ một frame vào `pass`. `drawable` nil khi render offscreen (benchmark, snapshot).
    @discardableResult
    public func draw(camera: Camera, pass: MTLRenderPassDescriptor, drawable: (any MTLDrawable)? = nil,
                     lodOverride: LODTier? = nil,
                     onGPUComplete: (@Sendable (Double) -> Void)? = nil) -> FrameReport? {
        guard let scene, !frames.isEmpty else { return nil }
        inFlight.wait()
        let start = CACurrentMediaTime()

        let lod = lodOverride ?? LODTier(zoom: camera.zoom)
        let buffers = frames[frameIndex]
        frameIndex = (frameIndex + 1) % frames.count
        let origin = camera.center
        @inline(__always) func rel(_ p: Point) -> SIMD2<Float> { SIMD2<Float>(p - origin) }
        let view = camera.visibleRect(margin: 0.2)

        // Shape + nhãn
        visibleScratch.removeAll(keepingCapacity: true)
        scene.shapeIndex.query(view, into: &visibleScratch)
        visibleScratch.sort() // giữ z-order
        let shapeOut = buffers.shapes.contents().bindMemory(to: GPUShape.self, capacity: buffers.shapes.length / MemoryLayout<GPUShape>.stride)
        let glyphOut = buffers.glyphs.contents().bindMemory(to: GPUGlyph.self, capacity: buffers.glyphs.length / MemoryLayout<GPUGlyph>.stride)
        var shapeCount = 0, glyphCount = 0
        for i in visibleScratch {
            let s = scene.shapes[i]
            shapeOut[shapeCount] = GPUShape(
                center: rel(s.center), halfSize: s.halfSize, fill: s.fill, stroke: s.stroke,
                cornerRadius: s.cornerRadius, strokeWidth: lod.showsStrokes ? s.strokeWidth : 0,
                kind: s.kind, rotation: s.rotation)
            shapeCount += 1
            if lod.showsText {
                for g in scene.glyphs[scene.labels[i]] {
                    glyphOut[glyphCount] = GPUGlyph(origin: rel(g.origin), size: g.size,
                                                    uvMin: g.uvMin, uvMax: g.uvMax, color: g.color)
                    glyphCount += 1
                }
            }
        }
        let visibleShapes = shapeCount

        // Connector (+ đầu mũi tên nối vào cuối buffer shape)
        visibleScratch.removeAll(keepingCapacity: true)
        scene.connectorIndex.query(view, into: &visibleScratch)
        let segmentOut = buffers.segments.contents().bindMemory(to: GPUSegment.self, capacity: buffers.segments.length / MemoryLayout<GPUSegment>.stride)
        var segmentCount = 0
        for c in visibleScratch {
            for seg in scene.segments[scene.connectorSegments[c]] {
                segmentOut[segmentCount] = GPUSegment(a: rel(seg.a), b: rel(seg.b), color: seg.color, halfWidth: seg.halfWidth)
                segmentCount += 1
            }
            if lod.showsArrows, let a = scene.arrows[c] {
                shapeOut[shapeCount] = GPUShape(
                    center: rel(a.center), halfSize: a.halfSize, fill: a.fill, stroke: a.stroke,
                    cornerRadius: 0, strokeWidth: 0, kind: a.kind, rotation: a.rotation)
                shapeCount += 1
            }
        }

        // Encode
        var uniforms = GPUUniforms(
            viewSize: SIMD2(Float(camera.viewportSize.width), Float(camera.viewportSize.height)),
            zoom: Float(camera.zoom), minStroke: 1)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = clearColor
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass)
        else { inFlight.signal(); return nil }

        func drawInstances(_ pipeline: any MTLRenderPipelineState, _ buffer: any MTLBuffer, _ count: Int) {
            guard count > 0 else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<GPUUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        drawInstances(segmentPipeline, buffers.segments, segmentCount)
        drawInstances(shapePipeline, buffers.shapes, shapeCount)
        encoder.setFragmentTexture(atlas.texture, index: 0)
        drawInstances(glyphPipeline, buffers.glyphs, glyphCount)
        encoder.endEncoding()

        if let drawable { commandBuffer.present(drawable) }
        let semaphore = inFlight, collector = stats
        commandBuffer.addCompletedHandler { cb in
            let gpuMs = (cb.gpuEndTime - cb.gpuStartTime) * 1000
            collector.recordGPU(ms: gpuMs)
            onGPUComplete?(gpuMs)
            semaphore.signal()
        }
        commandBuffer.commit()

        let end = CACurrentMediaTime()
        var frame = FrameStats()
        frame.visibleShapes = visibleShapes
        frame.visibleSegments = segmentCount
        frame.visibleGlyphs = glyphCount
        frame.lod = lod
        frame.zoom = camera.zoom
        let cpuMs = (end - start) * 1000
        stats.recordCPU(ms: cpuMs, frame: frame, at: end)
        return FrameReport(cpuMs: cpuMs, stats: frame)
    }

    /// Chờ mọi frame đang chạy trên GPU xong.
    public func drainInFlightFrames() {
        for _ in 0 ..< Self.maxFramesInFlight { inFlight.wait() }
        for _ in 0 ..< Self.maxFramesInFlight { inFlight.signal() }
    }

    private func makeBuffer<T>(_: T.Type, count: Int) -> (any MTLBuffer)? {
        device.makeBuffer(length: max(1, count) * MemoryLayout<T>.stride, options: .storageModeShared)
    }
}
