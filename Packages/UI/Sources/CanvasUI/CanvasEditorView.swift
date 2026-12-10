import DesignSystem
import DocumentStore
import Geometry
import NodalCore
import NodalCRDT
import SwiftUI

/// Màn hình sửa một canvas thật (có lưu), tương tác kiểu công cụ vẽ sơ đồ:
/// thanh công cụ vẽ (chọn, pan, khối, đường nối, chữ, ghi chú, bút) · rê chuột hiện cổng nối, kéo cổng để nối (thả ra chỗ trống tạo
/// khối mới) · góc để đổi kích thước · kéo chỗ trống: khung chọn · Space/chuột phải + kéo: pan · chuột phải / nút "…": tuỳ chọn ·
/// nhấp đúp, Enter hoặc nhấp lại hình đang chọn: sửa chữ ngay trên hình · Tab: hình nối tiếp · Delete: xoá · ⌘Z / ⇧⌘Z.
public struct CanvasEditorView: View {
    @State private var editor: CanvasEditor?
    @Environment(\.undoManager) private var undoManager
    @State private var exporting: (file: ExportedFile, format: CanvasExportFormat)?
    @State private var importing = false
    private let document: CanvasDocument
    private let title: String
    private let onOpen: ((CanvasState) -> Void)?
    private let onStateChange: ((CanvasState) -> Void)?
    private let onEditorReady: ((CanvasEditor) -> Void)?
    @Binding private var reveal: ObjectID?

    /// - onOpen: state lúc mở (không phải thay đổi). onStateChange: sau mỗi thay đổi.
    public init(document: CanvasDocument, title: String = "Canvas", reveal: Binding<ObjectID?> = .constant(nil),
                onOpen: ((CanvasState) -> Void)? = nil, onEditorReady: ((CanvasEditor) -> Void)? = nil,
                onStateChange: ((CanvasState) -> Void)? = nil) {
        self.onEditorReady = onEditorReady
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
                    .overlay {
                        if let id = editor.editing {
                            InlineTitleEditor(editor: editor, id: id).id("\(id.rawValue)-\(editor.editingBody)")
                        }
                    }
                    .overlay { SelectionOptionsButton(editor: editor) }
                    .overlay {
                        if let menu = editor.optionsMenu {
                            Color.clear
                                .frame(width: 1, height: 1)
                                .popover(isPresented: Binding(get: { editor.optionsMenu?.serial == menu.serial },
                                                              set: { if !$0, editor.optionsMenu?.serial == menu.serial { editor.optionsMenu = nil } }),
                                         attachmentAnchor: .point(.center), arrowEdge: .trailing) {
                                    CanvasOptionsMenu(editor: editor, request: menu)
                                        .presentationCompactAdaptation(.popover)
                                }
                                .position(x: menu.point.x, y: menu.point.y)
                                .id(menu.serial)
                        }
                    }
                    .overlay {
                        if editor.isPageEmpty, editor.tool == .select {
                            EmptyCanvasStarter { editor.apply($0) }
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: editor.isPageEmpty)
                    .overlay(alignment: .top) {
                        FormatBar(editor: editor).padding(.top, Spacing.m).padding(.horizontal, 70)
                    }
                    .overlay(alignment: .leading) {
                        ToolRail(editor: editor).padding(.leading, Spacing.m)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        ZoomControl(session: editor.session) { editor.zoomToFit() }.padding(Spacing.m)
                    }
                    .overlay(alignment: .bottomLeading) {
                        PageTabs(editor: editor).padding(Spacing.m)
                    }
                    .overlay(alignment: .trailing) {
                        if editor.showsComments {
                            CommentsPanel(editor: editor)
                                .padding(.vertical, 64)
                                .padding(.trailing, Spacing.m)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: editor.showsComments)
                    .overlay(alignment: .bottom) {
                        inspector(editor)
                            .animation(.spring(response: 0.35, dampingFraction: 0.82), value: editor.notePanel)
                    }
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
            if let editor { onEditorReady?(editor) }
            revealIfNeeded()
        }
        .onChange(of: reveal) { revealIfNeeded() }
        .onChange(of: undoManager) { _, manager in editor?.undoManager = manager }
    }

    private func revealIfNeeded() {
        guard let id = reveal, let editor else { return }
        editor.reveal(id)
        reveal = nil
    }

    /// Ghi chú chi tiết của một khối (mở từ menu tuỳ chọn). Chữ trên hình sửa ngay trên hình.
    @ViewBuilder
    private func inspector(_ editor: CanvasEditor) -> some View {
        if let id = editor.notePanel, editor.state.isLive(id) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack {
                    Label(editor.state.title(of: id).flatMap { $0.isEmpty ? nil : $0 } ?? "Ghi chú", systemImage: "note.text")
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Button("Đóng", systemImage: "xmark") { editor.notePanel = nil }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .keyboardShortcut(.cancelAction)
                }
                NoteEditor(editor: editor, object: id)
            }
            .padding(Spacing.s + 2)
            .frame(maxWidth: 440)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .padding(Spacing.m)
            .padding(.trailing, 150)
            .transition(.move(edge: .bottom).combined(with: .opacity))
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
                ForEach(CanvasExportFormat.sections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.formats) { format in
                            Button(format.title) {
                                if let data = editor.export(format, title: title) { exporting = (ExportedFile(data: data), format) }
                            }
                        }
                    }
                }
                Menu("Chỉ vùng chọn") {
                    ForEach(CanvasExportFormat.allCases.filter(\.supportsSelection)) { format in
                        Button(format.title) {
                            if let data = editor.export(format, title: title, selectionOnly: true) {
                                exporting = (ExportedFile(data: data), format)
                            }
                        }
                    }
                }
                .disabled(editor.selection.isEmpty)
            }
            Button("Bình luận", systemImage: editor.showsComments ? "text.bubble.fill" : "text.bubble") {
                editor.showsComments.toggle()
            }
            .help("Bảng bình luận")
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
