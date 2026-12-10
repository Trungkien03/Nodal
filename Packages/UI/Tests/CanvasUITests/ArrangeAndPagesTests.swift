import DocumentStore
import Foundation
import Geometry
import Metal
import NodalCore
import NodalCRDT
import Testing
@testable import CanvasUI

/// Phase 1–4: connector tự do/nét đứt, nhân bản, nhóm, căn lề, thứ tự, khoá, trang, lớp, bình luận, xuất vùng chọn.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct ArrangeAndPagesTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-arrange-\(UUID().uuidString)")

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

    /// Ba khối process ở (−300,0), (0,40), (250,−20).
    func threeShapes(_ editor: CanvasEditor) async throws -> [ObjectID] {
        editor.add(.process, at: Point(-300, 0))
        editor.add(.process, at: Point(0, 40))
        editor.add(.process, at: Point(250, -20))
        try await waitUntil { editor.state.liveObjects.count == 3 }
        return editor.state.liveObjects
    }

    func nodes(_ e: CanvasEditor) -> [ObjectID] {
        e.state.liveObjects.filter { if case .shape? = e.state.kind(of: $0) { true } else { false } }
    }

    @Test func freeConnectorDashedAndDoubleArrow() async throws {
        let editor = try await makeEditor()
        editor.tool = .connector
        #expect(editor.pointerDown(at: Point(-100, 0), clickCount: 1, extend: false))
        editor.pointerDragged(to: Point(50, 50))
        editor.pointerUp(at: Point(100, 80))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let e = editor.state.liveObjects[0]
        #expect(editor.state.kind(of: e) == .edge)
        #expect(editor.state.value(.sourcePoint, of: e) == .doubles([-100, 0]))
        #expect(editor.state.value(.targetPoint, of: e) == .doubles([100, 80]))

        editor.selection = [e]
        editor.setStyle(.dash, .string("dashed"))
        editor.setStyle(.startArrow, .bool(true))
        try await waitUntil { editor.selectionInfo.dash == "dashed" && editor.selectionInfo.startArrow }
        let item = try #require(editor.scene.list.connectors.first)
        #expect(item.dash > 0 && item.gap > 0)
        #expect(item.startArrow)
    }

    @Test func duplicateGroupAlignDistributeAndReorder() async throws {
        let editor = try await makeEditor()
        let ids = try await threeShapes(editor)

        // Nhân bản: bản sao lệch 24 pt và được chọn.
        editor.selection = [ids[0]]
        editor.duplicateSelection()
        try await waitUntil { nodes(editor).count == 4 }
        let copy = try #require(editor.selection.first)
        #expect(copy != ids[0])
        let f0 = try #require(editor.state.frame(of: ids[0])), fc = try #require(editor.state.frame(of: copy))
        #expect(fc.x == f0.x + 24 && fc.y == f0.y + 24)
        editor.undo()
        try await waitUntil { nodes(editor).count == 3 }

        // Căn trên.
        editor.selection = Set(ids)
        editor.align(.top)
        try await waitUntil { Set(ids.compactMap { editor.state.frame(of: $0)?.y }).count == 1 }
        #expect(editor.state.frame(of: ids[0])?.y == editor.state.frame(of: ids[2])?.y)

        // Phân bố ngang: khoảng hở bằng nhau.
        editor.distribute(horizontally: true)
        try await waitUntil {
            let f = ids.compactMap { editor.state.frame(of: $0) }
            return abs((f[1].x - (f[0].x + f[0].z)) - (f[2].x - (f[1].x + f[1].z))) < 0.001
        }

        // Nhóm: nhấp một khối chọn cả nhóm.
        editor.selection = [ids[0], ids[1]]
        editor.groupSelection()
        try await waitUntil { editor.selectionInfo.grouped }
        editor.selection = []
        let c0 = try #require(editor.scene.frame(of: ids[0]))
        _ = editor.pointerDown(at: Point(c0.midX, c0.midY), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(c0.midX, c0.midY))
        #expect(editor.selection == [ids[0], ids[1]])
        editor.ungroupSelection()
        try await waitUntil { !editor.selectionInfo.grouped }

        // Đưa lên trên cùng.
        editor.selection = [ids[0]]
        editor.reorderSelection(toFront: true)
        try await waitUntil { editor.state.liveObjects.last == ids[0] }
        editor.reorderSelection(toFront: false)
        try await waitUntil { editor.state.liveObjects.first == ids[0] }
    }

    @Test func lockedShapesCannotBeMovedOrDeleted() async throws {
        let editor = try await makeEditor()
        let ids = try await threeShapes(editor)
        editor.selection = [ids[1]]
        editor.toggleLock()
        try await waitUntil { editor.selectionInfo.locked }
        let before = try #require(editor.state.frame(of: ids[1]))
        _ = editor.pointerDown(at: Point(0, 40), clickCount: 1, extend: false)
        editor.pointerDragged(to: Point(100, 140))
        editor.pointerUp(at: Point(100, 140))
        editor.selection = [ids[1]]
        editor.deleteSelection()
        try await Task.sleep(for: .milliseconds(100))
        #expect(editor.state.isLive(ids[1]))
        #expect(editor.state.frame(of: ids[1]) == before)
    }

    @Test func pagesKeepContentSeparateAndDuplicate() async throws {
        let editor = try await makeEditor()
        let ids = try await threeShapes(editor)
        editor.addPage()
        try await waitUntil { editor.pages.count == 2 }
        let second = try #require(editor.pages.last?.id)
        #expect(editor.visiblePage == second)
        #expect(editor.isPageEmpty)
        #expect(editor.scene.nodes.isEmpty)

        editor.add(.decision, at: .zero)
        try await waitUntil { editor.scene.nodes.count == 1 }
        let d = try #require(editor.scene.nodes.map(\.id).first)
        #expect(!ids.contains(d))

        editor.show(page: editor.pages[0].id)
        #expect(Set(editor.scene.nodes.map(\.id)) == Set(ids))
        #expect(editor.pages[0].title == "Trang 1")

        editor.duplicatePage(editor.pages[0].id)
        try await waitUntil { editor.pages.count == 3 }
        try await waitUntil { editor.scene.nodes.count == 3 }
        #expect(Set(editor.scene.nodes.map(\.id)).isDisjoint(with: ids))

        editor.renamePage(editor.visiblePage, to: "Bản nháp")
        try await waitUntil { editor.pages.contains { $0.title == "Bản nháp" } }

        let page = try #require(editor.visiblePage)
        editor.deletePage(page)
        try await waitUntil { editor.pages.count == 2 }
        #expect(editor.visiblePage != page)
    }

    @Test func renamingImplicitPageMakesItReal() async throws {
        let editor = try await makeEditor()
        _ = try await threeShapes(editor)
        editor.renamePage(nil, to: "Tổng quan")
        try await waitUntil { editor.pages.first?.title == "Tổng quan" && editor.pages.count == 1 }
        #expect(editor.scene.nodes.count == 3)
    }

    @Test func hiddenLayerIsNotDrawnAndNewShapesGoToActiveLayer() async throws {
        let editor = try await makeEditor()
        let ids = try await threeShapes(editor)
        editor.addLayer()
        try await waitUntil { editor.layers.count == 2 && editor.activeLayer != nil }
        let layer = try #require(editor.activeLayer)
        editor.add(.terminator, at: Point(0, 300))
        try await waitUntil { editor.scene.nodes.count == 4 }
        let added = try #require(editor.scene.nodes.map(\.id).first { !ids.contains($0) })
        #expect(editor.structure.layer(of: added) == layer)

        editor.setLayer(layer, hidden: true)
        try await waitUntil { editor.scene.nodes.count == 3 }
        editor.setLayer(layer, hidden: false, locked: true)
        try await waitUntil { editor.scene.nodes.count == 4 }
        #expect(editor.structure.isLocked(added))

        editor.deleteLayer(layer)
        try await waitUntil { editor.layers.count == 1 }
        #expect(editor.state.isLive(added)) // nội dung về lớp nền
        #expect(editor.structure.layer(of: added) == nil)
    }

    @Test func commentThreadsReplyResolveDelete() async throws {
        let editor = try await makeEditor()
        let ids = try await threeShapes(editor)
        editor.authorName = "Kiểm Thử"
        editor.tool = .comment
        _ = editor.pointerDown(at: Point(0, 40), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(0, 40))
        #expect(editor.showsComments)
        #expect(editor.commentDraftTarget == ids[1])

        editor.addComment("Bước này cần duyệt?", on: ids[1])
        try await waitUntil { editor.comments.count == 1 }
        let thread = try #require(editor.comments.first)
        #expect(thread.target == ids[1] && thread.author == "Kiểm Thử" && thread.targetTitle != nil)
        #expect(editor.scene.nodes.count == 3) // bình luận không vẽ như khối

        editor.addComment("Có", on: ids[1], replyTo: thread.id)
        try await waitUntil { editor.comments.first?.replies.count == 1 }
        editor.resolveComment(thread.id)
        try await waitUntil { editor.comments.first?.resolved == true }
        editor.deleteComment(thread.id)
        try await waitUntil { editor.comments.isEmpty }
    }

    @Test func exportSelectionOnlyContainsSelectedShapes() async throws {
        let editor = try await makeEditor()
        let ids = try await threeShapes(editor)
        editor.selection = [ids[0]]
        let one = try #require(editor.export(.svg, title: "t", selectionOnly: true))
        let all = try #require(editor.export(.svg, title: "t"))
        let count = { (d: Data) in String(decoding: d, as: UTF8.self).components(separatedBy: "<rect").count }
        #expect(count(one) < count(all))
        #expect(editor.export(.png, title: "t", selectionOnly: true) != nil)
        #expect(editor.export(.pdf, title: "t", selectionOnly: true) != nil)
    }
}
