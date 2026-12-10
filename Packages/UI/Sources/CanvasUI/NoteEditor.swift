import DesignSystem
import NodalCore
import NodalCRDT
import SwiftUI

/// Ô soạn ghi chú của một nút, dùng ô soạn thảo của hệ thống (TextKit 2).
///
/// Mỗi thay đổi đã chốt thành một lần `EditText` (op Fugue). Op từ máy khác được vá đúng đoạn đổi
/// vào ô soạn thảo, giữ con trỏ và vùng chọn; ⌘Z hoàn tác chữ bằng undo của ô soạn thảo.
///
/// TODO: con trỏ của người khác (neo theo `CharID`) khi có kênh hiện diện SharePlay.
struct NoteEditor: View {
    let editor: CanvasEditor
    let object: ObjectID
    var field: Field = .body
    var controller: MarkdownEditController?

    var body: some View {
        NoteTextView(editor: editor, object: object, field: field, stored: editor.state.text(field, of: object),
                     pendingEdits: editor.pendingTextEdits, controller: controller)
            .padding(Spacing.xs)
            .background(.background.opacity(0.6), in: .rect(cornerRadius: 8))
            .frame(minHeight: 90, maxHeight: 220)
    }
}

/// Phần dùng chung của coordinator hai nền tảng.
@MainActor
class NoteTextCoordinator: NSObject {
    let editor: CanvasEditor
    /// Undo riêng của ô ghi chú: không lẫn với undo canvas của cửa sổ, và xoá được khi op từ xa
    /// làm lệch vị trí các bước undo cũ.
    let undo = UndoManager()
    var object: ObjectID
    var field: Field
    var sync = NoteTextSync()
    /// Đang vá văn bản từ document: không coi là người dùng sửa.
    var applyingRemote = false

    init(editor: CanvasEditor, object: ObjectID, field: Field = .body) {
        self.editor = editor
        self.object = object
        self.field = field
    }

    func userEdited(_ text: String, composing: Bool) {
        guard !applyingRemote, let edit = sync.userEdited(text, composing: composing) else { return }
        editor.editText(object, field: field, from: edit.from, to: edit.to)
    }
}

#if os(macOS)
import AppKit

struct NoteTextView: NSViewRepresentable {
    let editor: CanvasEditor
    let object: ObjectID
    var field: Field = .body
    let stored: String
    let pendingEdits: Int
    var controller: MarkdownEditController?

    func makeCoordinator() -> Coordinator { Coordinator(editor: editor, object: object, field: field) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        let text = scroll.documentView as! NSTextView
        text.delegate = context.coordinator
        text.isRichText = false
        text.allowsUndo = true
        text.drawsBackground = false
        text.font = .preferredFont(forTextStyle: .body)
        text.textContainerInset = NSSize(width: 2, height: 4)
        text.setAccessibilityLabel("Ghi chú")
        context.coordinator.load(stored, into: text)
        controller?.textView = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NSTextView else { return }
        let c = context.coordinator
        controller?.textView = text
        if c.object != object || c.field != field {
            c.object = object
            c.field = field
            c.load(stored, into: text)
            return
        }
        c.remoteChanged(stored, pendingEdits: pendingEdits, in: text)
    }

    final class Coordinator: NoteTextCoordinator, NSTextViewDelegate {
        func load(_ value: String, into text: NSTextView) {
            applyingRemote = true
            text.string = value
            undo.removeAllActions()
            applyingRemote = false
            sync.reset(value)
        }

        func remoteChanged(_ stored: String, pendingEdits: Int, in text: NSTextView) {
            guard let patch = sync.remoteChanged(view: text.string, stored: stored, pendingEdits: pendingEdits,
                                                 composing: text.hasMarkedText()) else { return }
            let selections = text.selectedRanges.map { patch.map($0.rangeValue) }
            applyingRemote = true
            text.textStorage?.replaceCharacters(in: patch.range, with: patch.replacement)
            text.selectedRanges = selections.map { NSValue(range: $0) }
            applyingRemote = false
            // Bước undo cũ trỏ vào vị trí trước lần vá: bỏ để ⌘Z không làm hỏng chữ của người khác.
            undo.removeAllActions()
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? NSTextView else { return }
            userEdited(text.string, composing: text.hasMarkedText())
        }
    }
}

#else
import UIKit

struct NoteTextView: UIViewRepresentable {
    let editor: CanvasEditor
    let object: ObjectID
    var field: Field = .body
    let stored: String
    let pendingEdits: Int
    var controller: MarkdownEditController?

    func makeCoordinator() -> Coordinator { Coordinator(editor: editor, object: object, field: field) }

    func makeUIView(context: Context) -> UITextView {
        let text = NoteUITextView(usingTextLayoutManager: true)
        text.ownUndo = context.coordinator.undo
        text.delegate = context.coordinator
        text.backgroundColor = .clear
        text.font = .preferredFont(forTextStyle: .body)
        text.adjustsFontForContentSizeCategory = true
        text.accessibilityLabel = "Ghi chú"
        context.coordinator.load(stored, into: text)
        controller?.textView = text
        return text
    }

    func updateUIView(_ text: UITextView, context: Context) {
        let c = context.coordinator
        controller?.textView = text
        if c.object != object || c.field != field {
            c.object = object
            c.field = field
            c.load(stored, into: text)
            return
        }
        c.remoteChanged(stored, pendingEdits: pendingEdits, in: text)
    }

    final class Coordinator: NoteTextCoordinator, UITextViewDelegate {
        func load(_ value: String, into text: UITextView) {
            applyingRemote = true
            text.text = value
            undo.removeAllActions()
            applyingRemote = false
            sync.reset(value)
        }

        func remoteChanged(_ stored: String, pendingEdits: Int, in text: UITextView) {
            guard let patch = sync.remoteChanged(view: text.text, stored: stored, pendingEdits: pendingEdits,
                                                 composing: text.markedTextRange != nil) else { return }
            let selection = patch.map(text.selectedRange)
            applyingRemote = true
            text.textStorage.replaceCharacters(in: patch.range, with: patch.replacement)
            text.selectedRange = selection
            applyingRemote = false
            undo.removeAllActions() // bước undo cũ đã lệch vị trí
        }

        func textViewDidChange(_ text: UITextView) {
            userEdited(text.text, composing: text.markedTextRange != nil)
        }
    }
}
/// UITextView dùng undo riêng thay vì undo của cửa sổ (chung với canvas).
final class NoteUITextView: UITextView {
    var ownUndo: UndoManager?
    override var undoManager: UndoManager? { ownUndo ?? super.undoManager }
}
#endif
