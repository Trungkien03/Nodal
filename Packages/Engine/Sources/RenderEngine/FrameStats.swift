import Foundation
import Synchronization

/// Số liệu khung hình gần nhất (trung bình trượt).
public struct FrameStats: Sendable, Equatable {
    public var fps: Double = 0
    public var cpuMs: Double = 0
    public var gpuMs: Double = 0
    public var gpuP95Ms: Double = 0
    public var visibleShapes = 0
    public var visibleSegments = 0
    public var visibleGlyphs = 0
    public var lod: LODTier = .full
    public var zoom: Double = 1

    public init() {}
}

/// Gom số liệu từ luồng render (CPU) và completion handler của Metal (GPU).
public final class FrameStatsCollector: Sendable {
    private struct State {
        var cpu = Window(), gpu = Window(), interval = Window()
        var lastFrameTime: Double?
        var latest = FrameStats()
    }

    struct Window {
        private(set) var samples: [Double] = []
        mutating func add(_ value: Double, limit: Int = 240) {
            samples.append(value)
            if samples.count > limit { samples.removeFirst(samples.count - limit) }
        }
        var mean: Double { samples.isEmpty ? 0 : samples.reduce(0, +) / Double(samples.count) }
        var p95: Double {
            guard !samples.isEmpty else { return 0 }
            let sorted = samples.sorted()
            return sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        }
    }

    private let state = Mutex(State())

    public init() {}

    func recordCPU(ms: Double, frame: FrameStats, at time: Double) {
        state.withLock { s in
            s.cpu.add(ms)
            if let last = s.lastFrameTime, time - last < 0.25 { s.interval.add(time - last) }
            s.lastFrameTime = time
            let gpu = s.latest
            s.latest = frame
            s.latest.gpuMs = gpu.gpuMs
            s.latest.gpuP95Ms = gpu.gpuP95Ms
        }
    }

    func recordGPU(ms: Double) {
        state.withLock { s in
            s.gpu.add(ms)
            s.latest.gpuMs = s.gpu.mean
            s.latest.gpuP95Ms = s.gpu.p95
        }
    }

    public func snapshot() -> FrameStats {
        state.withLock { s in
            var out = s.latest
            out.cpuMs = s.cpu.mean
            out.fps = s.interval.mean > 0 ? 1 / s.interval.mean : 0
            return out
        }
    }

    public func reset() {
        state.withLock { $0 = State() }
    }
}
