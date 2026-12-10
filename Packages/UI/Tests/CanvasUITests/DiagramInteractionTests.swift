import DocumentStore
import Foundation
import Geometry
import ImageIO
import RenderEngine
import Metal
import NodalCore
import NodalCRDT
import Testing
@testable import CanvasUI

/// Luồng vẽ sơ đồ bằng chuột: thư viện khối, cổng nối, đổi kích thước, khung chọn, sửa tại chỗ.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct DiagramInteractionTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-ui-\(UUID().uuidString)")

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 2000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    func makeEditor() async throws -> CanvasEditor {
        let doc = try CanvasDocument(libraryRoot: root, canvas: CanvasID(), replica: ReplicaID())
        let editor = try #require(await CanvasEditor(document: doc))
        editor.session.camera.viewportSize = Size(width: 1200, height: 800)
        editor.session.camera.center = .zero
        editor.session.emptyDragSelects = true
        return editor
    }

    var edges: (CanvasEditor) -> [ObjectID] {
        { e in e.state.liveObjects.filter { e.state.kind(of: $0) == .edge } }
    }

    @Test func dragFromPortToEmptySpaceCreatesConnectedShapeInOneUndo() async throws {
        let editor = try await makeEditor()
        editor.add(.process, at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let a = editor.state.liveObjects[0]
        #expect(editor.state.kind(of: a) == .shape(stencil: "process"))

        // Rê chuột lên nút → con trỏ di chuyển; tới cổng phải → con trỏ chữ thập.
        #expect(editor.pointerMoved(to: Point(0, 0)) == .move)
        #expect(editor.pointerMoved(to: Point(80, 0)) == .crosshair)

        #expect(editor.pointerDown(at: Point(80, 0), clickCount: 1, extend: false))
        editor.pointerDragged(to: Point(200, 10))
        editor.pointerUp(at: Point(300, 0))
        try await waitUntil { editor.state.liveObjects.count == 3 }
        let b = try #require(editor.state.liveObjects.first { $0 != a && editor.state.kind(of: $0) != .edge })
        #expect(editor.state.kind(of: b) == .shape(stencil: "process"))
        let f = try #require(editor.state.frame(of: b))
        #expect(f.x == 300) // cạnh trái chạm điểm thả
        #expect(editor.state.edgeEnds(of: edges(editor)[0])?.source == a)
        #expect(editor.state.edgeEnds(of: edges(editor)[0])?.target == b)
        #expect(editor.selection == [b])

        editor.undo()
        try await waitUntil { editor.state.liveObjects.count == 1 }
    }

    @Test func dragFromPortOntoShapeConnectsThem() async throws {
        let editor = try await makeEditor()
        editor.add(.process, at: Point(0, 0))
        editor.add(.decision, at: Point(0, 300))
        try await waitUntil { editor.state.liveObjects.count == 2 }
        let (a, b) = (editor.state.liveObjects[0], editor.state.liveObjects[1])

        _ = editor.pointerMoved(to: Point(0, 0))
        #expect(editor.pointerDown(at: Point(0, 36), clickCount: 1, extend: false)) // cổng dưới
        editor.pointerDragged(to: Point(10, 290))
        editor.pointerUp(at: Point(10, 290))
        try await waitUntil { edges(editor).count == 1 }
        let e = edges(editor)[0]
        #expect(editor.state.edgeEnds(of: e)?.source == a)
        #expect(editor.state.edgeEnds(of: e)?.target == b)

        // Nhấp vào connector để chọn, Delete để xoá.
        try await waitUntil { editor.pointerMoved(to: Point(0, 150)) == .pointingHand }
        #expect(editor.pointerDown(at: Point(0, 150), clickCount: 1, extend: false))
        editor.pointerUp(at: Point(0, 150))
        #expect(editor.selection == [e])
        editor.key(.delete)
        try await waitUntil { edges(editor).isEmpty }
        #expect(editor.state.liveObjects.count == 2)
    }

    @Test func cornerResizeAndMarqueeAndInlineRename() async throws {
        let editor = try await makeEditor()
        editor.add(.process, at: Point(0, 0)) // -80…80 × -36…36
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let a = editor.state.liveObjects[0]

        // Kéo góc dưới phải.
        #expect(editor.pointerMoved(to: Point(80, 36)) == .resize(.bottomRight))
        #expect(editor.pointerDown(at: Point(80, 36), clickCount: 1, extend: false))
        editor.pointerDragged(to: Point(150, 80))
        editor.pointerUp(at: Point(120, 64))
        try await waitUntil { editor.state.frame(of: a) == [-80, -36, 200, 100] }

        // Kéo chỗ trống: khung chọn; chỉ nút nằm trọn trong khung.
        editor.add(.ellipse, at: Point(400, 0))
        try await waitUntil { editor.state.liveObjects.count == 2 }
        #expect(editor.pointerDown(at: Point(-200, -200), clickCount: 1, extend: false))
        #expect(editor.selection.isEmpty)
        editor.pointerDragged(to: Point(200, 200))
        editor.pointerUp(at: Point(200, 200))
        #expect(editor.selection == [a])

        // Nhấp đúp nút: sửa tại chỗ; nhấp ra ngoài lưu chữ đang gõ.
        #expect(editor.pointerDown(at: Point(0, 0), clickCount: 2, extend: false))
        #expect(editor.editing == a)
        editor.editingDraft = "Duyệt đơn"
        _ = editor.pointerDown(at: Point(-600, -380), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(-600, -380))
        #expect(editor.editing == nil)
        try await waitUntil { editor.state.title(of: a) == "Duyệt đơn" }
    }

    @Test func movingSnapsToNeighbourEdges() async throws {
        let editor = try await makeEditor()
        editor.add(.process, at: Point(0, 0))
        editor.add(.process, at: Point(0, 200))
        try await waitUntil { editor.state.liveObjects.count == 2 }
        let b = editor.state.liveObjects[1]
        _ = editor.pointerDown(at: Point(0, 200), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(4, 200)) // lệch 4 pt → hít về thẳng hàng
        try await waitUntil { editor.state.frame(of: b)?.x == -80 }
        #expect(editor.state.frame(of: b)?.x == -80)
    }
}

extension DiagramInteractionTests {
    /// Ảnh chụp sơ đồ mẫu (lưới chấm, bóng, tay nắm, cổng nối, connector đang kéo) để xem bằng mắt.
    /// Chạy với `NODAL_SNAPSHOT=/thư/mục`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NODAL_SNAPSHOT"] != nil))
    func flowchartSnapshot() async throws {
        let editor = try await makeEditor()
        let steps: [(Stencil, Point, String)] = [
            (.terminator, Point(0, -260), "Bắt đầu"), (.process, Point(0, -130), "Nhận đơn hàng"),
            (.decision, Point(0, 10), "Còn hàng?"), (.process, Point(-240, 170), "Đặt thêm hàng"),
            (.data, Point(240, 170), "Hoá đơn"), (.terminator, Point(240, 310), "Kết thúc"),
            (.note, Point(-330, -200), "Hỏi lại kho trước 17h"), (.ellipse, Point(-240, 320), "Chờ NCC"),
        ]
        for (s, p, _) in steps { editor.add(s, at: p) }
        try await waitUntil { editor.state.liveObjects.count == steps.count }
        let ids = editor.state.liveObjects
        for (id, step) in zip(ids, steps) { editor.rename(id, to: step.2) }
        for (a, b) in [(0, 1), (1, 2), (2, 3), (2, 4), (4, 5), (3, 7)] {
            editor.run(CreateEdge(from: ids[a], to: ids[b]))
        }
        try await waitUntil { editor.state.liveObjects.count == steps.count + 6 && editor.state.title(of: ids[7]) == "Chờ NCC" }
        // Một đường cong không mũi tên và một nét bút khoanh "Còn hàng?".
        let curved = try #require(edges(editor).first { editor.state.edgeEnds(of: $0)?.target == ids[7] })
        editor.select([curved])
        editor.setStyle(.lineStyle, .string("curved"))
        editor.setStyle(.strokeWidth, .double(2.5))
        let circle = (0 ... 40).map { i in
            let a = Double(i) / 40 * 2.1 * .pi
            return Point(110 * cos(a) - 0, 70 * sin(a) + 10)
        }
        editor.run(try #require(CreateInk(points: circle, color: Palette.coral, width: 3)))
        try await waitUntil { editor.state.liveObjects.contains { editor.state.kind(of: $0) == .ink } }
        try await Task.sleep(for: .milliseconds(500)) // hết hoạt ảnh xuất hiện

        // Chọn "Hoá đơn", rê chuột lên "Nhận đơn hàng", đang kéo connector từ "Đặt thêm hàng".
        _ = editor.pointerDown(at: Point(240, 170), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(240, 170))
        _ = editor.pointerMoved(to: Point(-240, 170))
        _ = editor.pointerDown(at: Point(-320, 170), clickCount: 1, extend: false)
        editor.pointerDragged(to: Point(-420, 40))
        try await Task.sleep(for: .milliseconds(300))
        editor.pointerDragged(to: Point(-420, 40))

        var camera = editor.session.camera
        camera.center = Point(-20, 20)
        camera.zoom = 1
        let image = try #require(RenderBenchmark.snapshot(renderer: editor.session.renderer, camera: camera))
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NODAL_SNAPSHOT"]!)
        let url = dir.appending(path: "flowchart.png")
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
    }
}

extension DiagramInteractionTests {
    @Test func toolbarToolsDrawShapesTextInkAndConnectors() async throws {
        let editor = try await makeEditor()

        // Công cụ khối (phím R): kéo để vẽ đúng khung, xong tự về công cụ chọn.
        editor.key(.character("r"))
        #expect(editor.tool == .shape(.process))
        #expect(editor.pointerMoved(to: Point(0, 0)) == .crosshair)
        #expect(editor.pointerDown(at: Point(-100, -50), clickCount: 1, extend: false))
        editor.pointerDragged(to: Point(0, 0))
        editor.pointerUp(at: Point(100, 50))
        #expect(editor.tool == .select)
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let a = editor.state.liveObjects[0]
        #expect(editor.state.frame(of: a) == [-100, -50, 200, 100])

        // Công cụ khối "Quyết định", nhấp = cỡ mặc định.
        editor.tool = .shape(.decision)
        _ = editor.pointerDown(at: Point(400, 0), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(400, 0))
        try await waitUntil { editor.state.liveObjects.count == 2 }
        let b = editor.state.liveObjects[1]
        #expect(editor.state.kind(of: b) == .shape(stencil: "decision"))

        // Công cụ đường nối (L): kéo từ thân khối này sang khối kia.
        editor.key(.character("l"))
        _ = editor.pointerDown(at: Point(50, 0), clickCount: 1, extend: false)
        editor.pointerDragged(to: Point(380, 10))
        editor.pointerUp(at: Point(390, 0))
        try await waitUntil { edges(editor).count == 1 }
        #expect(editor.tool == .select)
        let e = edges(editor)[0]

        // Thanh thuộc tính: đổi đường thành cong, bỏ mũi tên.
        editor.select([e])
        #expect(editor.selectionInfo.edges == 1)
        editor.setStyle(.lineStyle, .string("curved"))
        editor.setStyle(.endArrow, .bool(false))
        try await waitUntil { editor.selectionInfo.lineStyle == "curved" && !editor.selectionInfo.endArrow }
        let curve = try #require(editor.scene.list.connectors.first)
        #expect(curve.points.count == 25 && !curve.endArrow) // đường cong lấy mẫu 25 điểm

        // Chữ (T): nhấp đặt ô chữ và vào chế độ gõ ngay.
        editor.key(.character("t"))
        _ = editor.pointerDown(at: Point(0, 300), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(0, 300))
        try await waitUntil { editor.state.liveObjects.count == 4 }
        let text = try #require(editor.selection.first)
        #expect(editor.state.kind(of: text) == .shape(stencil: "text"))
        #expect(editor.editing == text)
        editor.endEditing("Ghi chú quy trình")
        try await waitUntil { editor.state.title(of: text) == "Ghi chú quy trình" }

        // Bút (P): vẽ tay; nét giữ nguyên công cụ, chọn được và đổi màu được.
        editor.key(.character("p"))
        _ = editor.pointerDown(at: Point(-300, 200), clickCount: 1, extend: false)
        for i in 1 ... 20 { editor.pointerDragged(to: Point(-300 + Double(i) * 10, 200 + sin(Double(i) / 3) * 30)) }
        editor.pointerUp(at: Point(-90, 200))
        try await waitUntil { editor.state.liveObjects.contains { editor.state.kind(of: $0) == .ink } }
        #expect(editor.tool == .pen)
        let ink = try #require(editor.state.liveObjects.first { editor.state.kind(of: $0) == .ink })
        editor.key(.escape)
        #expect(editor.tool == .select)
        editor.select([ink])
        #expect(editor.selectionInfo.inks == 1)
        editor.setStyle(.stroke, .int(Int64(Palette.coral)))
        try await waitUntil { editor.selectionInfo.stroke == Palette.coral }

        // Pan (H): không bắt đầu thao tác nào để view tự pan.
        editor.key(.character("h"))
        #expect(editor.pointerDown(at: Point(0, 0), clickCount: 1, extend: false) == false)
    }
}
