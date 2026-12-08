import CoreGraphics
import Geometry
import Metal
import Testing
@testable import RenderEngine

@Test func gpuStructLayoutsMatchShaders() {
    #expect(MemoryLayout<GPUUniforms>.stride == 16)
    #expect(MemoryLayout<GPUShape>.stride == 64)
    #expect(MemoryLayout<GPUSegment>.stride == 48)
    #expect(MemoryLayout<GPUGlyph>.stride == 48)
}

@Test(arguments: [(0.05, LODTier.minimal), (0.149, .minimal), (0.15, .reduced), (0.29, .reduced), (0.30, .full), (2, .full)])
func lodTiers(zoom: Double, expected: LODTier) {
    #expect(LODTier(zoom: zoom) == expected)
}

@Test func zoomKeepsAnchorFixed() {
    var camera = Camera(center: Point(100, 50), zoom: 1, viewportSize: Size(width: 800, height: 600))
    let anchor = Point(600, 100)
    let before = camera.viewToWorld(anchor)
    camera.zoom(by: 2.5, anchor: anchor)
    let after = camera.viewToWorld(anchor)
    #expect(abs(before.x - after.x) < 1e-9 && abs(before.y - after.y) < 1e-9)
}

@Test func benchmarkSceneIsDeterministic() {
    let a = BenchmarkScene.make(nodes: 500, connectors: 800), b = BenchmarkScene.make(nodes: 500, connectors: 800)
    #expect(a.shapes.count == 500 && a.connectors.count == 800)
    #expect(a.shapes.map(\.frame) == b.shapes.map(\.frame))
}

/// Render một shape đỏ ở giữa màn hình rồi đọc lại pixel.
@MainActor
@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
func rendersShapeFillAtCenter() throws {
    let renderer = try #require(CanvasRenderer())
    renderer.setDisplayList(DisplayList(shapes: [
        ShapeItem(frame: Rect(x: -50, y: -30, width: 100, height: 60), fill: RGBA(1, 0, 0), label: "Đỏ"),
    ]))
    let camera = Camera(center: .zero, zoom: 1, viewportSize: Size(width: 200, height: 120))
    let image = try #require(RenderBenchmark.snapshot(renderer: renderer, camera: camera, scale: 1))

    let pixels = try #require(image.dataProvider?.data as Data?)
    func bgra(_ x: Int, _ y: Int) -> [UInt8] { Array(pixels[(y * image.bytesPerRow + x * 4)...].prefix(4)) }
    #expect(bgra(60, 60) == [0, 0, 255, 255])           // trong shape (x 50…150): đỏ, BGRA
    #expect(bgra(2, 2) == [247, 247, 247, 255])         // nền
}
