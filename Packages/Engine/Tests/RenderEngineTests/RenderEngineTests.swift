import CoreGraphics
import ImageIO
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

struct DisplayListExportTests {
    let list = DisplayList(
        shapes: [ShapeItem(frame: Rect(x: 0, y: 0, width: 100, height: 50), fill: RGBA(1, 0, 0), label: "A & <B>"),
                 ShapeItem(frame: Rect(x: 200, y: 0, width: 100, height: 50), kind: .ellipse, fill: RGBA(0, 0, 1))],
        connectors: [ConnectorItem(points: [Point(100, 25), Point(200, 25)])])

    @Test func svgHasEveryElementAndEscapesText() {
        let svg = DisplayListExport.svg(list)
        #expect(svg.contains("<rect x=\"0\" y=\"0\" width=\"100\" height=\"50\""))
        #expect(svg.contains("<ellipse cx=\"250\""))
        // Đường dừng ở chân mũi tên (nửa dài 4 + 2 × 1.5 = 7).
        #expect(svg.contains("<polyline points=\"100,25 193,25\""))
        #expect(svg.contains(">A &amp; &lt;B&gt;</text>"))
        #expect(svg.contains("viewBox=\"-40 -40 380 130\""))
    }

    @Test(arguments: ConnectorMarker.allCases)
    func everyMarkerHasGeometryAndExports(_ marker: ConnectorMarker) {
        let c = ConnectorItem(points: [Point(0, 0), Point(100, 0)], width: 2, startMarker: .none, endMarker: marker)
        let (path, parts) = MarkerGeometry.resolve(c, path: c.points)
        #expect(parts.isEmpty == (marker == .none))
        #expect(path.last!.x <= 100 && path.last!.x > 60)
        // Ký hiệu rỗng: đường không xuyên qua (dừng trước ký hiệu).
        if [.triangle, .diamond, .circle].contains(marker) { #expect(path.last!.x < 90) }
        let svg = DisplayListExport.svg(DisplayList(connectors: [c]))
        #expect(marker == .none || svg.components(separatedBy: "<polyline").count > 2 || svg.contains("<polygon") || svg.contains("<circle"))
    }

    @Test func markersPointAlongTheLine() throws {
        // Tam giác kế thừa ở đầu đích của đường đi lên: đỉnh trùng điểm cuối.
        let c = ConnectorItem(points: [Point(0, 100), Point(0, 0)], endMarker: .triangle)
        guard case let .shape(kind, center, half, rotation, filled)? = MarkerGeometry.resolve(c, path: c.points).parts.first
        else { Issue.record("thiếu ký hiệu"); return }
        #expect(!filled)
        let poly = try #require(MarkerGeometry.polygon(kind: kind, center: center, halfSize: half, rotation: rotation))
        #expect(abs(poly[0].x) < 1e-9 && abs(poly[0].y) < 1e-9)
    }

    @Test func pdfHasOnePageOfTheRightSize() throws {
        let data = DisplayListExport.pdf(list)
        let doc = try #require(CGPDFDocument(CGDataProvider(data: data as CFData)!))
        #expect(doc.numberOfPages == 1)
        let box = try #require(doc.page(at: 1)).getBoxRect(.mediaBox)
        #expect(box.width == 380 && box.height == 130)
    }

    @Test func pngDrawsShapesWhereExpected() throws {
        let data = try #require(DisplayListExport.png(list, scale: 1))
        let image = try #require(CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        #expect(image.width == 380 && image.height == 130)
        // Pixel (x 50, y 60) ảnh = điểm thế giới (10, 20): trong hình chữ nhật đỏ.
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -50, y: -(130 - 60 - 1), width: 380, height: 130))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        #expect(px[0] > 240 && px[1] < 15 && px[2] < 15)
    }
}
