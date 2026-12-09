import DocumentStore
import Foundation
import Metal
import NodalCore
import NodalCRDT
import Testing
@testable import CanvasUI
#if os(macOS)
import AppKit
#endif

struct NoteTextSyncTests {
    @Test func userEditsAreSentOnlyWhenCommitted() {
        var s = NoteTextSync()
        s.reset("Vi")
        #expect(s.userEdited("Viê", composing: true) == nil) // Telex đang giữ chữ tạm
        let edit = s.userEdited("Việt", composing: false)
        #expect(edit?.from == "Vi" && edit?.to == "Việt")
        #expect(s.userEdited("Việt", composing: false) == nil)
        #expect(s.base == "Việt")
    }

    @Test func remotePatchKeepsCursor() throws {
        var s = NoteTextSync()
        s.reset("đầu cuối")
        let result = s.remoteChanged(view: "đầu cuối", stored: "😀 đầu cuối", pendingEdits: 0, composing: false)
        let patch = try #require(result)
        #expect(patch == .init(range: NSRange(location: 0, length: 0), replacement: "😀 "))
        // Con trỏ sau "đầu" (UTF-16 = 3) dịch theo emoji 2 đơn vị + khoảng trắng.
        #expect(patch.map(NSRange(location: 3, length: 0)) == NSRange(location: 6, length: 0))
        // Vùng chọn trước chỗ vá giữ nguyên; vùng trong chỗ bị thay về cuối phần mới.
        let replace = NoteTextSync.Patch(range: NSRange(location: 4, length: 4), replacement: "ab")
        #expect(replace.map(NSRange(location: 0, length: 2)) == NSRange(location: 0, length: 2))
        #expect(replace.map(NSRange(location: 5, length: 1)) == NSRange(location: 6, length: 0))
        #expect(replace.map(NSRange(location: 9, length: 1)) == NSRange(location: 7, length: 1))
    }

    @Test func remotePatchWaitsForPendingEditsAndComposition() {
        var s = NoteTextSync()
        s.reset("a")
        #expect(s.remoteChanged(view: "a", stored: "ab", pendingEdits: 1, composing: false) == nil)
        #expect(s.remoteChanged(view: "a", stored: "ab", pendingEdits: 0, composing: true) == nil)
        #expect(s.remoteChanged(view: "ax", stored: "ab", pendingEdits: 0, composing: false) == nil) // chữ chưa gửi
        #expect(s.remoteChanged(view: "a", stored: "ab", pendingEdits: 0, composing: false) != nil)
        #expect(s.base == "ab")
    }
}

#if os(macOS)
/// Ô soạn thảo thật (NSTextView, TextKit 2) nối với CanvasDocument.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct NoteTextViewTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-note-\(UUID().uuidString)")
    let canvas = CanvasID()

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 2000 where !condition() { try await Task.sleep(for: .milliseconds(5)) } // tối đa 10 s: máy bận khi chạy song song
        #expect(condition())
    }

    @Test func typingCompositionAndRemotePatch() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: canvas, replica: ReplicaID())
        let editor = try #require(await CanvasEditor(document: doc))
        editor.addNode(at: .zero)
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let node = editor.state.liveObjects[0]

        let c = NoteTextView.Coordinator(editor: editor, object: node)
        let text = NSTextView(usingTextLayoutManager: true)
        #expect(text.textLayoutManager != nil)
        text.delegate = c
        c.load("", into: text)

        text.insertText("Xin chào", replacementRange: text.selectedRange())
        // Telex: chữ tạm chưa chốt không được gửi.
        text.setMarkedText(" b", selectedRange: NSRange(location: 2, length: 0), replacementRange: text.selectedRange())
        #expect(text.hasMarkedText())
        try await waitUntil { editor.pendingTextEdits == 0 }
        #expect(editor.state.text(.body, of: node) == "Xin chào")
        text.insertText(" bạn", replacementRange: text.markedRange())
        try await waitUntil { editor.pendingTextEdits == 0 && editor.state.text(.body, of: node) == "Xin chào bạn" }

        // Máy khác chèn ở đầu; con trỏ đang ở cuối phải giữ nguyên chỗ (sau "bạn").
        text.setSelectedRange(NSRange(location: 4, length: 4)) // chọn "chào"
        var other = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        var remote = editor.state
        _ = try Transaction.perform(EditText(node, from: "Xin chào bạn", to: "Ồ! Xin chào bạn"), on: &remote, builder: &other)
        try await doc.receive(other.operations)
        try await waitUntil { editor.state.text(.body, of: node) == "Ồ! Xin chào bạn" }
        c.remoteChanged(editor.state.text(.body, of: node), pendingEdits: editor.pendingTextEdits, in: text)
        #expect(text.string == "Ồ! Xin chào bạn")
        #expect((text.string as NSString).substring(with: text.selectedRange()) == "chào")
        // Lần vá không bị gửi ngược như người dùng sửa.
        #expect(editor.pendingTextEdits == 0)
    }
}
#endif
