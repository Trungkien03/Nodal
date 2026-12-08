// Spike S1: đo render Metal với scene 5.000 node + 8.000 connector + text.
//
//   swift run -c release RenderBench                 # chạy bộ kịch bản chuẩn
//   swift run -c release RenderBench --snapshot DIR  # thêm ảnh PNG từng mức zoom vào DIR
import Foundation
import Geometry
import ImageIO
import RenderEngine
import UniformTypeIdentifiers

let args = CommandLine.arguments
let snapshotDir = args.firstIndex(of: "--snapshot").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
let frames = args.firstIndex(of: "--frames").flatMap { Int(args[$0 + 1]) } ?? 600

guard let renderer = CanvasRenderer() else {
    print("Không tạo được Metal device")
    exit(1)
}
print("GPU: \(renderer.device.name)")

let buildStart = Date()
let list = BenchmarkScene.make()
renderer.setDisplayList(list)
let bounds = list.bounds!
print("Scene: \(list.shapes.count) node, \(list.connectors.count) connector, "
    + "chuẩn bị \(Int(Date().timeIntervalSince(buildStart) * 1000)) ms"
    + (renderer.glyphAtlasIsFull ? " (CẢNH BÁO: atlas glyph đầy)" : ""))
print("Viewport 1512×982 pt @2x, \(frames) frame mỗi kịch bản. Ngân sách 120 Hz: CPU ≤ 4 ms, GPU ≤ 5 ms (p95)\n")

func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s : s + String(repeating: " ", count: n - s.count) }
func f1(_ x: Double) -> String { String(format: "%.2f", x) }

print(pad("Kịch bản", 34), "CPU tb/p95 ms   GPU tb/p95 ms   fps tối đa   shape/đoạn/glyph", "  Đạt")
var allPass = true
for scenario in RenderBenchmark.standardScenarios {
    guard let r = RenderBenchmark.run(scenario, renderer: renderer, bounds: bounds, frames: frames) else { continue }
    allPass = allPass && r.meetsBudget
    print(pad(r.name, 34),
          pad("\(f1(r.cpuMean)) / \(f1(r.cpuP95))", 15),
          pad("\(f1(r.gpuMean)) / \(f1(r.gpuP95))", 15),
          pad(String(format: "%.0f", r.throughputFPS), 12),
          pad("\(r.avgShapes)/\(r.avgSegments)/\(r.avgGlyphs)", 18),
          r.meetsBudget ? "✓" : "✗")
}
print(allPass ? "\nMọi kịch bản nằm trong ngân sách frame." : "\nCó kịch bản vượt ngân sách frame.")

if let dir = snapshotDir {
    let url = URL(filePath: dir, directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let viewport = Size(width: 1512, height: 982)
    let shots: [(String, Camera)] = [
        ("zoom-fit", Camera.fitting(bounds, in: viewport)),
        ("zoom-20", Camera(center: bounds.center, zoom: 0.2, viewportSize: viewport)),
        ("zoom-50", Camera(center: bounds.center, zoom: 0.5, viewportSize: viewport)),
        ("zoom-150", Camera(center: bounds.center, zoom: 1.5, viewportSize: viewport)),
    ]
    for (name, camera) in shots {
        guard let image = RenderBenchmark.snapshot(renderer: renderer, camera: camera),
              let dest = CGImageDestinationCreateWithURL(url.appending(path: "\(name).png") as CFURL,
                                                         UTType.png.identifier as CFString, 1, nil)
        else { continue }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
    print("Ảnh: \(url.path(percentEncoded: false))")
}
