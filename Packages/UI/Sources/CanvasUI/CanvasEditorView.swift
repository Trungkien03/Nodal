import DesignSystem
import DocumentStore
import NodalCore
import SwiftUI

/// Màn hình sửa một canvas thật (có lưu). Nhấp đúp: thêm nút · Tab: thêm nhánh con ·
/// Delete: xoá · kéo nút: di chuyển · ⌘Z / ⇧⌘Z: hoàn tác / làm lại.
public struct CanvasEditorView: View {
    @State private var editor: CanvasEditor?
    @State private var titleDraft = ""
    private let document: CanvasDocument

    public init(document: CanvasDocument) {
        self.document = document
    }

    public var body: some View {
        Group {
            if let editor {
                MetalCanvasView(session: editor.session)
                    .overlay(alignment: .bottom) { inspector(editor) }
                    .toolbar { toolbar(editor) }
            } else {
                ProgressView()
            }
        }
        .task { editor = await CanvasEditor(document: document) }
    }

    @ViewBuilder
    private func inspector(_ editor: CanvasEditor) -> some View {
        if editor.selection.count == 1, let id = editor.selection.first {
            HStack(spacing: Spacing.s) {
                TextField("Tiêu đề", text: $titleDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { editor.rename(id, to: titleDraft) }
                Button("Thêm nhánh con", systemImage: "arrow.turn.down.right") { editor.addChildToSelection() }
                Button("Xoá", systemImage: "trash", role: .destructive) { editor.deleteSelection() }
            }
            .labelStyle(.iconOnly)
            .padding(Spacing.s)
            .frame(maxWidth: 420)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(Spacing.m)
            .onAppear { titleDraft = editor.state.title(of: id) ?? "" }
            .onChange(of: id) { titleDraft = editor.state.title(of: id) ?? "" }
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ editor: CanvasEditor) -> some ToolbarContent {
        ToolbarItemGroup {
            Button("Hoàn tác", systemImage: "arrow.uturn.backward") { editor.undo() }
                .keyboardShortcut("z")
                .disabled(!editor.canUndo)
            Button("Làm lại", systemImage: "arrow.uturn.forward") { editor.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!editor.canRedo)
            Button("Thêm nút", systemImage: "plus.square") {
                editor.addNode(at: editor.session.camera.center)
            }
        }
    }
}
