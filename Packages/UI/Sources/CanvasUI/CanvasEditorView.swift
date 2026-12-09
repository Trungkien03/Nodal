import DesignSystem
import DocumentStore
import NodalCore
import NodalCRDT
import SwiftUI

/// Màn hình sửa một canvas thật (có lưu). Nhấp đúp: thêm nút · Tab: thêm nhánh con ·
/// Delete: xoá · kéo nút: di chuyển · ⌘Z / ⇧⌘Z (menu Edit): hoàn tác / làm lại.
public struct CanvasEditorView: View {
    @State private var editor: CanvasEditor?
    @State private var titleDraft = ""
    @Environment(\.undoManager) private var undoManager
    @State private var exporting: (file: ExportedFile, format: CanvasExportFormat)?
    @State private var importing = false
    private let document: CanvasDocument
    private let title: String
    private let onOpen: ((CanvasState) -> Void)?
    private let onStateChange: ((CanvasState) -> Void)?
    @Binding private var reveal: ObjectID?

    /// - onOpen: state lúc mở (không phải thay đổi). onStateChange: sau mỗi thay đổi.
    public init(document: CanvasDocument, title: String = "Canvas", reveal: Binding<ObjectID?> = .constant(nil),
                onOpen: ((CanvasState) -> Void)? = nil, onStateChange: ((CanvasState) -> Void)? = nil) {
        self.document = document
        self.title = title
        self._reveal = reveal
        self.onOpen = onOpen
        self.onStateChange = onStateChange
    }

    public var body: some View {
        Group {
            if let editor {
                MetalCanvasView(session: editor.session)
                    .overlay(alignment: .bottom) { inspector(editor) }
                    .toolbar { toolbar(editor) }
                    .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                                  document: exporting?.file, contentType: exporting?.format.contentType ?? .data,
                                  defaultFilename: title) { _ in exporting = nil }
                    .fileImporter(isPresented: $importing, allowedContentTypes: CanvasImportFormat.contentTypes) { result in
                        if case let .success(url) = result { editor.importOutline(from: url) }
                    }
                    .alert("Lỗi", isPresented: Binding(get: { editor.lastError != nil }, set: { if !$0 { editor.lastError = nil } })) {
                        Button("OK", role: .cancel) {}
                    } message: { Text(editor.lastError ?? "") }
            } else {
                ProgressView()
            }
        }
        .task {
            editor = await CanvasEditor(document: document)
            editor?.undoManager = undoManager
            editor?.onStateChange = onStateChange
            if let state = editor?.state { onOpen?(state) }
            revealIfNeeded()
        }
        .onChange(of: reveal) { revealIfNeeded() }
        .onChange(of: undoManager) { _, manager in editor?.undoManager = manager }
    }

    private func revealIfNeeded() {
        guard let id = reveal, let editor else { return }
        editor.reveal(id)
        titleDraft = editor.state.title(of: id) ?? ""
        reveal = nil
    }

    @ViewBuilder
    private func inspector(_ editor: CanvasEditor) -> some View {
        if editor.selection.count == 1, let id = editor.selection.first {
            VStack(spacing: Spacing.s) {
                HStack(spacing: Spacing.s) {
                    TextField("Tiêu đề", text: $titleDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { editor.rename(id, to: titleDraft) }
                    Button("Thêm nhánh con", systemImage: "arrow.turn.down.right") { editor.addChildToSelection() }
                    Button("Xoá", systemImage: "trash", role: .destructive) { editor.deleteSelection() }
                }
                .labelStyle(.iconOnly)
                NoteEditor(editor: editor, object: id)
            }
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
            // ⌘Z / ⇧⌘Z do menu Edit của hệ thống đảm nhận (qua UndoManager), để khi đang gõ
            // trong ô tiêu đề thì ⌘Z hoàn tác chữ chứ không hoàn tác canvas.
            Button("Hoàn tác", systemImage: "arrow.uturn.backward") { editor.undo() }
                .disabled(!editor.canUndo)
            Button("Làm lại", systemImage: "arrow.uturn.forward") { editor.redo() }
                .disabled(!editor.canRedo)
            Button("Nhập dàn ý…", systemImage: "square.and.arrow.down") { importing = true }
                .help("Nhập file OPML hoặc Markdown thành cây nút")
            Menu("Xuất", systemImage: "square.and.arrow.up") {
                ForEach(CanvasExportFormat.allCases) { format in
                    Button(format.title) {
                        if let data = editor.export(format, title: title) { exporting = (ExportedFile(data: data), format) }
                    }
                }
            }
            Button("Nối", systemImage: "arrow.triangle.turn.up.right.diamond") { editor.connectSelection() }
                .keyboardShortcut("k", modifiers: [.command])
                .disabled(!editor.canConnectSelection)
                .help("Chọn hai nút (⇧-nhấp) rồi nối bằng đường vuông góc (⌘K)")
            Button("Sắp xếp", systemImage: "rectangle.3.group") { editor.arrange() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Thêm nút", systemImage: "plus.square") {
                editor.addNode(at: editor.session.camera.center)
            }
        }
    }
}
