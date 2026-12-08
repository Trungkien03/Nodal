import CoreGraphics
import Foundation
import Geometry
import Metal
import QuartzCore
import Synchronization

/// Đo hiệu năng render offscreen (không vsync, không compositor).
/// Số đo trên máy thật trong app (HUD + Instruments) vẫn là tiêu chí cuối của spike S1.
public enum RenderBenchmark {
    public struct Result: Sendable {
        public var name: String
        public var frames: Int
        public var cpuMean, cpuP95, gpuMean, gpuP95: Double
        /// Số frame/giây khi để GPU chạy hết tốc lực (3 frame song song).
        public var throughputFPS: Double
        public var avgShapes, avgSegments, avgGlyphs: Int

        /// Khung 120 Hz: CPU ≤ 4 ms và GPU ≤ 5 ms (TDD §4.1), tính theo p95.
        public var meetsBudget: Bool { cpuP95 <= 4 && gpuP95 <= 5 }
    }

    public struct Scenario: Sendable {
        public var name: String
        public var lodOverride: LODTier?
        public var camera: @Sendable (_ frame: Int, _ total: Int, _ bounds: Rect, _ viewport: Size) -> Camera

        public init(name: String, lodOverride: LODTier? = nil,
                    camera: @escaping @Sendable (Int, Int, Rect, Size) -> Camera) {
            self.name = name
            self.lodOverride = lodOverride
            self.camera = camera
        }
    }

    /// Bộ kịch bản chuẩn của spike S1.
    public static let standardScenarios: [Scenario] = {
        func pan(zoom: Double) -> @Sendable (Int, Int, Rect, Size) -> Camera {
            { f, n, b, v in
                let t = Double(f) / Double(max(n - 1, 1))
                let c = Point(b.minX + b.size.width * (0.2 + 0.6 * t),
                              b.minY + b.size.height * (0.5 + 0.3 * sin(t * 6 * .pi)))
                return Camera(center: c, zoom: zoom, viewportSize: v)
            }
        }
        return [
            Scenario(name: "Toàn cảnh, LOD tối giản") { f, _, b, v in
                var c = Camera.fitting(b, in: v)
                c.center.x += sin(Double(f) * 0.05) * 200
                return c
            },
            Scenario(name: "Zoom 30%, pan (LOD đầy đủ)", camera: pan(zoom: 0.30)),
            Scenario(name: "Zoom 100%, pan", camera: pan(zoom: 1.0)),
            Scenario(name: "Zoom 5% → 150% → 5%") { f, n, b, v in
                let t = Double(f) / Double(max(n - 1, 1))
                let zoom = exp(log(0.05) + (log(1.5) - log(0.05)) * (1 - cos(t * 2 * .pi)) / 2)
                return Camera(center: b.center, zoom: zoom, viewportSize: v)
            },
            Scenario(name: "Stress: toàn bộ scene, bỏ LOD", lodOverride: .full) { f, _, b, v in
                var c = Camera.fitting(b, in: v)
                c.center.y += sin(Double(f) * 0.05) * 100
                return c
            },
        ]
    }()

    @MainActor
    public static func run(_ scenario: Scenario, renderer: CanvasRenderer, bounds: Rect,
                           viewport: Size = Size(width: 1512, height: 982), scale: Double = 2,
                           frames: Int = 600, warmup: Int = 30) -> Result? {
        guard let target = makeTarget(renderer.device, viewport: viewport, scale: scale, shared: false) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].storeAction = .store

        let gpuTimes = SampleSink()
        var cpu: [Double] = [], shapes = 0, segments = 0, glyphs = 0
        var startTime = 0.0
        for f in 0 ..< warmup + frames {
            if f == warmup { renderer.drainInFlightFrames(); startTime = CACurrentMediaTime() }
            let measuring = f >= warmup
            let camera = scenario.camera(max(f - warmup, 0), frames, bounds, viewport)
            var record: (@Sendable (Double) -> Void)?
            if measuring { record = { @Sendable ms in gpuTimes.append(ms) } }
            let report = renderer.draw(camera: camera, pass: pass, lodOverride: scenario.lodOverride, onGPUComplete: record)
            if measuring, let report {
                cpu.append(report.cpuMs)
                shapes += report.stats.visibleShapes
                segments += report.stats.visibleSegments
                glyphs += report.stats.visibleGlyphs
            }
        }
        renderer.drainInFlightFrames()
        let elapsed = CACurrentMediaTime() - startTime
        let gpu = gpuTimes.values
        return Result(name: scenario.name, frames: frames,
                      cpuMean: mean(cpu), cpuP95: p95(cpu), gpuMean: mean(gpu), gpuP95: p95(gpu),
                      throughputFPS: Double(frames) / elapsed,
                      avgShapes: shapes / frames, avgSegments: segments / frames, avgGlyphs: glyphs / frames)
    }

    /// Render một frame ra ảnh để kiểm tra bằng mắt.
    @MainActor
    public static func snapshot(renderer: CanvasRenderer, camera: Camera, scale: Double = 2,
                                lodOverride: LODTier? = nil) -> CGImage? {
        guard let target = makeTarget(renderer.device, viewport: camera.viewportSize, scale: scale, shared: true)
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].storeAction = .store
        renderer.draw(camera: camera, pass: pass, lodOverride: lodOverride)
        renderer.drainInFlightFrames()

        let w = target.width, h = target.height, rowBytes = w * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * h)
        target.getBytes(&pixels, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                           | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private static func makeTarget(_ device: any MTLDevice, viewport: Size, scale: Double, shared: Bool) -> (any MTLTexture)? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: CanvasRenderer.colorPixelFormat,
            width: Int(viewport.width * scale), height: Int(viewport.height * scale), mipmapped: false)
        desc.usage = .renderTarget
        desc.storageMode = shared ? .shared : .private
        return device.makeTexture(descriptor: desc)
    }

    private static func mean(_ xs: [Double]) -> Double { xs.isEmpty ? 0 : xs.reduce(0, +) / Double(xs.count) }
    private static func p95(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted()
        return s[min(s.count - 1, Int(Double(s.count) * 0.95))]
    }
}

/// Nhận số đo GPU từ completion handler (luồng của Metal).
private final class SampleSink: Sendable {
    private let samples = Mutex<[Double]>([])
    func append(_ value: Double) { samples.withLock { $0.append(value) } }
    var values: [Double] { samples.withLock { $0 } }
}
