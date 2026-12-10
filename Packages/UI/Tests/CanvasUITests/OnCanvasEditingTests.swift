import DocumentStore
import Foundation
import Geometry
import Metal
import NodalCore
import NodalCRDT
import RenderEngine
import Testing
@testable import CanvasUI

/// Connector nào cũng tương tác được, sửa chữ ngay trên hình, menu tuỳ chọn.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct OnCanvasEditingTests {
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
        return editor
    }

    func edges(_ e: CanvasEditor) -> [ObjectID] { e.state.liveObjects.filter { e.state.kind(of: $0) == .edge } }

    /// Nút cha ở (0,0), con ở (300,0): cạnh cây giữa hai mép.
    func tree(_ editor: CanvasEditor) async throws -> (ObjectID, ObjectID) {
        let parent = CreateNode(frame: [-80, -24, 160, 48], title: "Gốc")
        let child = CreateNode(frame: [220, -24, 160, 48], title: "Nhánh", parent: parent.id)
        editor.run(parent)
        try await waitUntil { editor.state.liveObjects.count == 1 }
        editor.run(child)
        try await waitUntil { editor.state.liveObjects.count == 2 }
        editor.select([])
        return (parent.id, child.id)
    }

    @Test func treeLinkAndConnectorBetweenSameNodesDrawOnce() async throws {
        let editor = try await makeEditor()
        let (parent, child) = try await tree(editor)
        #expect(editor.scene.list.connectors.count == 1)
        editor.run(CreateEdge(from: parent, to: child))
        try await waitUntil { edges(editor).count == 1 }
        // Chỉ còn connector thật, không còn cạnh cây chồng lên.
        #expect(editor.scene.list.connectors.count == 1)
        #expect(editor.scene.diagramEdges.count == 1)
    }

    @Test func clickingTreeLinkMakesItARealConnectorAndDeletingDetaches() async throws {
        let editor = try await makeEditor()
        let (_, child) = try await tree(editor)
        // Nhấp vào đoạn giữa của cạnh cây.
        _ = editor.pointerDown(at: Point(150, 0), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(150, 0))
        try await waitUntil { edges(editor).count == 1 }
        let edge = try #require(edges(editor).first)
        #expect(editor.selection == [edge])
        #expect(editor.scene.list.connectors.count == 1)
        #expect(editor.selectionInfo.edges == 1)

        // Đổi kiểu được như mọi connector.
        editor.applyRelation(.composition)
        try await waitUntil { editor.state.value(.startMarker, of: edge) == .string("filledDiamond") }

        editor.deleteSelection()
        try await waitUntil { edges(editor).isEmpty }
        #expect(editor.state.effectiveParent(of: child) == nil)
        #expect(editor.scene.list.connectors.isEmpty)
    }

    @Test func tabOnDiagramShapeAddsConnectedShapeNotMindmapChild() async throws {
        let editor = try await makeEditor()
        editor.add(.users, at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let source = editor.state.liveObjects[0]
        editor.select([source])
        editor.key(.tab)
        try await waitUntil { edges(editor).count == 1 }
        let added = try #require(editor.selection.first)
        #expect(editor.state.kind(of: added) == editor.state.kind(of: source))
        #expect(editor.state.effectiveParent(of: added) == nil)
        #expect(editor.state.edgeEnds(of: edges(editor)[0])?.source == source)
        #expect(editor.scene.list.connectors.count == 1)
    }

    @Test func clickSelectedShapeEditsTextInPlaceAndBodyRegionEditsBody() async throws {
        let editor = try await makeEditor()
        editor.add(.umlClass, at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let id = editor.state.liveObjects[0]
        let f = try #require(editor.scene.frame(of: id))
        editor.select([])

        // Nhấp lần đầu chọn; nhấp lại (không kéo) vào dải tiêu đề: sửa tiêu đề.
        _ = editor.pointerDown(at: Point(f.midX, f.minY + 10), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(f.midX, f.minY + 10))
        #expect(editor.editing == nil)
        _ = editor.pointerDown(at: Point(f.midX, f.minY + 10), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(f.midX, f.minY + 10))
        #expect(editor.editing == id && !editor.editingBody)
        editor.endEditing("KhachHang")
        try await waitUntil { editor.state.title(of: id) == "KhachHang" }

        // Nhấp đúp vào phần thân: sửa thuộc tính/phương thức ngay trên hình.
        _ = editor.pointerDown(at: Point(f.midX, f.maxY - 10), clickCount: 2, extend: false)
        #expect(editor.editing == id && editor.editingBody)
        let layout = try #require(editor.inlineLayout(of: id))
        #expect(layout.multiline && layout.leading)
        let body = "- id: UUID\n- ten: String\n- email: String\n- sdt: String\n--\n+ dangKy()\n+ dangNhap()\n+ datHang()"
        editor.endEditing(body)
        try await waitUntil { editor.state.text(.body, of: id) == body }
        // Khung tự cao lên cho vừa nội dung.
        try await waitUntil { (editor.state.frame(of: id)?.w ?? 0) > f.size.height }
    }

    @Test func optionsMenuAddsAttributesAndTargetsWhatWasClicked() async throws {
        let editor = try await makeEditor()
        editor.add(.umlClass, at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let id = editor.state.liveObjects[0]

        editor.secondaryClick(at: Point(0, 0))
        #expect(editor.optionsMenu?.target == id)
        #expect(editor.selection == [id])
        #expect(editor.bodyAdditions(for: id).map(\.title) == ["Thêm thuộc tính", "Thêm phương thức"])

        let before = editor.state.text(.body, of: id)
        editor.add(editor.bodyAdditions(for: id)[0], to: id)
        #expect(editor.optionsMenu == nil)
        try await waitUntil { editor.state.text(.body, of: id) != before }
        let sections = Decorations.sections(editor.state.text(.body, of: id))
        #expect(sections[0].hasSuffix("- thuocTinh: Kieu"))
        // Mở luôn ô sửa phần thân để gõ tiếp.
        try await waitUntil { editor.editing == id && editor.editingBody }
        editor.endEditing(nil)

        // Chuột phải chỗ trống: menu của trang, bỏ chọn.
        editor.secondaryClick(at: Point(500, 300))
        #expect(editor.optionsMenu != nil && editor.optionsMenu?.target == nil)
        #expect(editor.selection.isEmpty)

        // Nút "…" cạnh vùng chọn mở cùng menu.
        editor.select([id])
        let anchor = try #require(editor.optionsAnchor)
        let f = try #require(editor.viewFrame(of: id))
        #expect(anchor.x > f.maxX && anchor.y < f.minY)
        editor.showOptionsForSelection()
        #expect(editor.optionsMenu?.target == id)
    }
}
