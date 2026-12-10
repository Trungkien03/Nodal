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
    /// Lưới chấm nền (nil = không vẽ).
    public var grid: Grid? = nil

    public struct Grid: Sendable {
        /// Khoảng cách giữa hai chấm nhỏ, đơn vị thế giới; chấm đậm mỗi 5 ô.
        public var spacing: Double
        public var color: RGBA
        public init(spacing: Double = 20, color: RGBA = RGBA(hex: 0x2633C7, alpha: 0.28)) {
            self.spacing = spacing
            self.color = color
        }
    }

    private let shapePipeline: any MTLRenderPipelineState
    private let segmentPipeline: any MTLRenderPipelineState
    private let glyphPipeline: any MTLRenderPipelineState
    private let gridPipeline: any MTLRenderPipelineState
    private let atlas: GlyphAtlas
    private let inFlight = DispatchSemaphore(value: maxFramesInFlight)

    private var scene: PreparedScene?
    private var frames: [FrameBuffers] = []
    /// Lớp phủ tương tác (tay nắm, cổng nối, connector đang kéo, khung chọn): vẽ trên cùng,
    /// thay độc lập với nội dung nên rê chuột không phải chuẩn bị lại cả scene.
    private var overlay: PreparedScene?
    private var overlayFrames: [FrameBuffers] = []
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
              let glyph = pipeline("glyphVertex", "glyphFragment"),
              let grid = pipeline("gridVertex", "gridFragment")
        else { return nil }

        self.device = device
        self.commandQueue = queue
        self.atlas = atlas
        self.shapePipeline = shape
        self.segmentPipeline = segment
        self.glyphPipeline = glyph
        self.gridPipeline = grid
    }

    /// Thay toàn bộ nội dung. Nhãn đã xếp chữ được cache theo nội dung, buffer GPU chỉ cấp phát lại
    /// khi không đủ chỗ, nên dựng lại thường xuyên (mỗi bước kéo) vẫn rẻ.
    /// TODO: cập nhật R-tree tăng dần theo đối tượng đổi thay vì dựng lại.
    public func setDisplayList(_ list: DisplayList) {
        let prepared = PreparedScene(list, atlas: atlas)
        scene = prepared
        frames = buffers(for: prepared, reusing: frames)
    }

    /// Thay lớp phủ (rỗng = bỏ).
    public func setOverlay(_ list: DisplayList) {
        guard !list.shapes.isEmpty || !list.connectors.isEmpty else { overlay = nil; return }
        let prepared = PreparedScene(list, atlas: atlas)
        overlay = prepared
        overlayFrames = buffers(for: prepared, reusing: overlayFrames)
    }

    private func buffers(for prepared: PreparedScene, reusing current: [FrameBuffers]) -> [FrameBuffers] {
        let need = (shapes: prepared.shapes.count + 2 * prepared.arrows.count,
                    segments: prepared.segments.count, glyphs: prepared.glyphs.count)
        let fits = current.first.map {
            $0.shapes.length >= need.shapes * MemoryLayout<GPUShape>.stride
                && $0.segments.length >= need.segments * MemoryLayout<GPUSegment>.stride
                && $0.glyphs.length >= need.glyphs * MemoryLayout<GPUGlyph>.stride
        } ?? false
        guard !fits else { return current }

        // Buffer đang được GPU đọc: chờ xong rồi mới thay. Cấp dư 50% để lần sau khỏi cấp lại.
        drainInFlightFrames()
        func grow(_ n: Int) -> Int { n + n / 2 + 64 }
        return (0 ..< Self.maxFramesInFlight).compactMap { _ in
            guard
                let s = makeBuffer(GPUShape.self, count: grow(need.shapes)),
                let g = makeBuffer(GPUSegment.self, count: grow(need.segments)),
                let t = makeBuffer(GPUGlyph.self, count: grow(need.glyphs))
            else { return nil }
            return FrameBuffers(shapes: s, segments: g, glyphs: t)
        }
    }

    public var glyphAtlasIsFull: Bool { atlas.isFull }

    /// Shape trên cùng (chỉ số trong display list) chứa điểm thế giới `p`, nới thêm `tolerance`.
    public func hitTest(_ p: Point, tolerance: Double = 0) -> Int? {
        guard let scene else { return nil }
        var hits: [Int] = []
        let t = Float(tolerance)
        scene.shapeIndex.query(Rect(origin: p, size: Size(width: 0, height: 0)).insetBy(dx: -tolerance, dy: -tolerance), into: &hits)
        return hits.filter { i in
            let s = scene.shapes[i], d = simd_abs(SIMD2<Float>(p - s.center))
            return d.x <= s.halfSize.x + t && d.y <= s.halfSize.y + t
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
        let overlayBuffers = overlayFrames.isEmpty ? nil : overlayFrames[frameIndex % overlayFrames.count]
        frameIndex = (frameIndex + 1) % frames.count
        let origin = camera.center
        let view = camera.visibleRect(margin: 0.2)

        var uniforms = GPUUniforms(
            viewSize: SIMD2(Float(camera.viewportSize.width), Float(camera.viewportSize.height)),
            zoom: Float(camera.zoom), minStroke: 1)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = clearColor
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass)
        else { inFlight.signal(); return nil }

        if let grid {
            let period = grid.spacing * 5
            func wrap(_ v: Double) -> Float { Float(v - (v / period).rounded(.down) * period) }
            var g = GPUGridUniforms(viewSize: uniforms.viewSize, zoom: uniforms.zoom, spacing: Float(grid.spacing),
                                    offset: SIMD2(wrap(origin.x), wrap(origin.y)), color: grid.color.simd)
            encoder.setRenderPipelineState(gridPipeline)
            encoder.setVertexBytes(&g, length: MemoryLayout<GPUGridUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&g, length: MemoryLayout<GPUGridUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        var frame = FrameStats()
        let counts = encode(scene, into: buffers, view: view, origin: origin, lod: lod, uniforms: &uniforms, encoder: encoder)
        frame.visibleShapes = counts.shapes
        frame.visibleSegments = counts.segments
        frame.visibleGlyphs = counts.glyphs
        if let overlay, let overlayBuffers {
            // Lớp phủ luôn đầy đủ nét và chữ, không theo LOD.
            _ = encode(overlay, into: overlayBuffers, view: view, origin: origin, lod: .full, uniforms: &uniforms, encoder: encoder)
        }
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
        frame.lod = lod
        frame.zoom = camera.zoom
        let cpuMs = (end - start) * 1000
        stats.recordCPU(ms: cpuMs, frame: frame, at: end)
        return FrameReport(cpuMs: cpuMs, stats: frame)
    }

    /// Ghi instance thấy được của `scene` vào `buffers` rồi encode 3 lượt: connector, shape, chữ.
    private func encode(_ scene: PreparedScene, into buffers: FrameBuffers, view: Rect, origin: Point, lod: LODTier,
                        uniforms: inout GPUUniforms, encoder: any MTLRenderCommandEncoder) -> (shapes: Int, segments: Int, glyphs: Int) {
        @inline(__always) func rel(_ p: Point) -> SIMD2<Float> { SIMD2<Float>(p - origin) }

        // Shape + nhãn
        visibleScratch.removeAll(keepingCapacity: true)
        scene.shapeIndex.query(view, into: &visibleScratch)
        visibleScratch.sort() // giữ z-order
        let shapeOut = buffers.shapes.contents().bindMemory(to: GPUShape.self, capacity: buffers.shapes.length / MemoryLayout<GPUShape>.stride)
        let glyphOut = buffers.glyphs.contents().bindMemory(to: GPUGlyph.self, capacity: buffers.glyphs.length / MemoryLayout<GPUGlyph>.stride)
        var shapeCount = 0, glyphCount = 0
        // Shape nền (vùng chứa) ghi trước, vẽ trước connector; z-order giữ trong từng nhóm.
        func emit(_ i: Int) {
            let s = scene.shapes[i]
            shapeOut[shapeCount] = GPUShape(
                center: rel(s.center), halfSize: s.halfSize, fill: s.fill, stroke: s.stroke,
                cornerRadius: s.cornerRadius, strokeWidth: lod.showsStrokes ? s.strokeWidth : 0,
                kind: lod.showsStrokes ? s.kind : s.kind & ~PreparedScene.shadowFlag, rotation: s.rotation)
            shapeCount += 1
            if lod.showsText {
                for g in scene.glyphs[scene.labels[i]] {
                    glyphOut[glyphCount] = GPUGlyph(origin: rel(g.origin), size: g.size,
                                                    uvMin: g.uvMin, uvMax: g.uvMax, color: g.color)
                    glyphCount += 1
                }
            }
        }
        for i in visibleScratch where scene.shapes[i].background { emit(i) }
        let backgroundCount = shapeCount
        for i in visibleScratch where !scene.shapes[i].background { emit(i) }
        let visibleShapes = shapeCount

        // Connector (+ đầu mũi tên nối vào cuối buffer shape)
        visibleScratch.removeAll(keepingCapacity: true)
        scene.connectorIndex.query(view, into: &visibleScratch)
        let segmentOut = buffers.segments.contents().bindMemory(to: GPUSegment.self, capacity: buffers.segments.length / MemoryLayout<GPUSegment>.stride)
        var segmentCount = 0
        var top: [Int] = []
        for c in visibleScratch {
            if scene.connectorOnTop[c] { top.append(c); continue }
            for seg in scene.segments[scene.connectorSegments[c]] {
                segmentOut[segmentCount] = GPUSegment(a: rel(seg.a), b: rel(seg.b), color: seg.color, halfWidth: seg.halfWidth,
                                                      dash: seg.dash, gap: seg.gap, offset: seg.offset)
                segmentCount += 1
            }
            if lod.showsArrows {
                for a in [scene.arrows[c], scene.startArrows[c]].compactMap({ $0 }) {
                    shapeOut[shapeCount] = GPUShape(
                        center: rel(a.center), halfSize: a.halfSize, fill: a.fill, stroke: a.stroke,
                        cornerRadius: 0, strokeWidth: 0, kind: a.kind, rotation: a.rotation)
                    shapeCount += 1
                }
            }
        }
        // Nét vẽ tay: ghi sau, vẽ sau cùng (trên shape và chữ).
        let belowCount = segmentCount
        for c in top {
            for seg in scene.segments[scene.connectorSegments[c]] {
                segmentOut[segmentCount] = GPUSegment(a: rel(seg.a), b: rel(seg.b), color: seg.color, halfWidth: seg.halfWidth,
                                                      dash: seg.dash, gap: seg.gap, offset: seg.offset)
                segmentCount += 1
            }
        }

        func drawInstances(_ pipeline: any MTLRenderPipelineState, _ buffer: any MTLBuffer, _ count: Int, from first: Int = 0, stride: Int = 0) {
            guard count > 0 else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: first * stride, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<GPUUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        let shapeStride = MemoryLayout<GPUShape>.stride
        drawInstances(shapePipeline, buffers.shapes, backgroundCount)
        drawInstances(segmentPipeline, buffers.segments, belowCount)
        drawInstances(shapePipeline, buffers.shapes, shapeCount - backgroundCount, from: backgroundCount, stride: shapeStride)
        encoder.setFragmentTexture(atlas.texture, index: 0)
        drawInstances(glyphPipeline, buffers.glyphs, glyphCount)
        drawInstances(segmentPipeline, buffers.segments, segmentCount - belowCount,
                      from: belowCount, stride: MemoryLayout<GPUSegment>.stride)
        return (visibleShapes, segmentCount, glyphCount)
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
