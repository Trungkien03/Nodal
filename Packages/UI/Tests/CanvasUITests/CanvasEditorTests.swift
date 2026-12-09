import DocumentStore
import Foundation
import Geometry
import Metal
import NodalCore
import NodalCRDT
import Testing
@testable import CanvasUI

/// Luồng chỉnh sửa đầu-cuối: input → Command → CanvasDocument → state → display list.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct CanvasEditorTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-ui-\(UUID().uuidString)")
    let canvas = CanvasID(), replica = ReplicaID()

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 2000 where !condition() { try await Task.sleep(for: .milliseconds(5)) } // tối đa 10 s: máy bận khi chạy song song
        #expect(condition())
    }

    @Test func createDragChildDeleteUndoAndReopen() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
        let editor = try #require(await CanvasEditor(document: doc))

        // Nhấp đúp chỗ trống → thêm nút ở đó.
        #expect(editor.pointerDown(at: Point(0, 0), clickCount: 2, extend: false) == false)
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let root = editor.state.liveObjects[0]
        #expect(editor.selection == [root])

        // Kéo nút 100 sang phải.
        #expect(editor.pointerDown(at: Point(10, 5), clickCount: 1, extend: false))
        editor.pointerDragged(to: Point(60, 5))
        editor.pointerUp(at: Point(110, 5))
        try await waitUntil { editor.state.frame(of: root)?.x == -90 + 100 }

        // Tab → nhánh con.
        editor.key(.tab)
        try await waitUntil { editor.state.liveObjects.count == 2 }
        let child = try #require(editor.state.liveObjects.last)
        #expect(editor.state.effectiveParent(of: child) == root)

        // Xoá gốc xoá luôn con; hoàn tác đưa cả hai về.
        editor.pointerDown(at: Point(110, 5), clickCount: 1, extend: false)
        editor.pointerUp(at: Point(110, 5))
        editor.key(.delete)
        try await waitUntil { editor.state.liveObjects.isEmpty }
        editor.undo()
        try await waitUntil { editor.state.liveObjects.count == 2 }

        // Mở lại từ đĩa.
        try await doc.close()
        let reopened = try CanvasDocument(libraryRoot: self.root, canvas: canvas, replica: replica)
        let state = await reopened.state
        #expect(Set(state.liveObjects) == [root, child])
        #expect(state.frame(of: root)?.x == 10)
    }
}

extension CanvasEditorTests {
    @Test func systemUndoManagerDrivesDocumentUndoRedo() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
        let editor = try #require(await CanvasEditor(document: doc))
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        editor.undoManager = undoManager

        editor.addNode(at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 && undoManager.canUndo }
        #expect(undoManager.undoActionName == "Thêm nút")

        undoManager.undo()
        try await waitUntil { editor.state.liveObjects.isEmpty }
        #expect(undoManager.canRedo)

        undoManager.redo()
        try await waitUntil { editor.state.liveObjects.count == 1 }
        #expect(undoManager.canUndo)
    }
}

extension CanvasEditorTests {
    @Test func tabAddsArrangedChildrenInOneUndoStep() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
        let editor = try #require(await CanvasEditor(document: doc))
        editor.addNode(at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let rootID = editor.state.liveObjects[0]
        for n in 2 ... 4 {
            editor.pointerDown(at: Point(0, 0), clickCount: 1, extend: false)
            editor.pointerUp(at: Point(0, 0))
            editor.key(.tab)
            try await waitUntil { editor.state.liveObjects.count == n }
        }
        let kids = editor.state.children(of: rootID).compactMap(editor.state.frame(of:)).sorted { $0.y < $1.y }
        #expect(kids.count == 3)
        for (a, b) in zip(kids, kids.dropFirst()) { #expect(b.y >= a.y + a.w) } // không chồng nhau
        let r = try #require(editor.state.frame(of: rootID))
        #expect(abs((r.y + r.w / 2) - (kids.first!.y + kids.last!.y + kids.last!.w) / 2) < 1) // gốc căn giữa các con

        editor.undo() // một bước: bỏ nhánh thứ ba và trả bố cục cũ
        try await waitUntil { editor.state.liveObjects.count == 3 }
    }

    /// Gõ nhanh nhiều phím liền (các lần sửa nối tiếp nhau), op từ máy khác chen giữa,
    /// và canvas undo không đụng tới chữ.
    @Test func noteTypingIsSerializedAndMergesRemoteEdits() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
        let editor = try #require(await CanvasEditor(document: doc))
        editor.addNode(at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let node = editor.state.liveObjects[0]

        var text = ""
        for ch in "Xin chào các bạn" {
            editor.editText(node, from: text, to: text + String(ch))
            text += String(ch)
        }
        try await waitUntil { editor.pendingTextEdits == 0 }
        #expect(editor.state.text(.body, of: node) == "Xin chào các bạn")

        // Máy khác thêm chữ ở đầu trong khi ô soạn của mình vẫn giữ chuỗi cũ.
        var other = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        var remote = editor.state
        _ = try Transaction.perform(EditText(node, from: text, to: "Chào! " + text), on: &remote, builder: &other)
        try await doc.receive(other.operations)
        editor.editText(node, from: text, to: text + ".")
        try await waitUntil { editor.pendingTextEdits == 0 }
        try await waitUntil { editor.state.text(.body, of: node) == "Chào! Xin chào các bạn." }

        // Undo canvas = bỏ thao tác tạo nút, không phải bỏ chữ.
        #expect(await doc.undoName == "Thêm nút")
    }

    /// Nhập file Markdown: tạo cây có ghi chú, chọn gốc, một lần hoàn tác bỏ hết.
    @Test func importMarkdownFileAndUndo() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: replica)
        let editor = try #require(await CanvasEditor(document: doc))
        let file = FileManager.default.temporaryDirectory.appending(path: "dàn ý \(UUID().uuidString).md")
        try "# Họp\n\n- Việc A\n  chi tiết A\n  - A1\n- Việc B\n".write(to: file, atomically: true, encoding: .utf8)

        editor.importOutline(from: file)
        try await waitUntil { editor.state.liveObjects.count == 3 }
        let a = try #require(editor.state.liveObjects.first { editor.state.title(of: $0) == "Việc A" })
        #expect(editor.state.text(.body, of: a) == "chi tiết A")
        #expect(editor.selection.count == 2)
        #expect(await doc.undoName == "Nhập dàn ý")

        editor.undo()
        try await waitUntil { editor.state.liveObjects.isEmpty }

        editor.importOutline(from: file.appending(path: "không có"))
        #expect(editor.lastError != nil)
    }
}
