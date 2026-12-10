import DesignSystem
import NodalCore
import SwiftUI

/// Ô sửa chữ đặt đúng chỗ chữ đang hiện trên hình, đi theo camera.
/// Tiêu đề: một ô, Enter để xong. Phần thân (thuộc tính/phương thức, hành động…): nhiều dòng, Enter xuống dòng,
/// ⌘Enter hoặc Esc hoặc nhấp ra ngoài để xong.
struct InlineTitleEditor: View {
    let editor: CanvasEditor
    let id: ObjectID
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let _ = editor.cameraTick
        if let layout = editor.inlineLayout(of: id) {
            let style = editor.textStyle(of: id)
            let r = layout.frame
            Group {
                if layout.multiline {
                    TextEditor(text: $text)
                        .scrollContentBackground(.hidden)
                        .scrollDisabled(true)
                        .font(.system(size: max(style.size - editor.session.camera.zoom, 9)))
                        .foregroundStyle(Color(hex: Palette.ink))
                        .padding(.horizontal, 4)
                        .background(Color.white.opacity(0.92), in: .rect(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: Palette.accent), lineWidth: 1.5))
                        .frame(width: max(r.width, 80), height: max(r.height, 40))
                        .position(x: r.midX, y: r.midY)
                        #if os(macOS)
                        .onExitCommand { editor.endEditing(text) }
                        #endif
                        .onKeyPress(.return, phases: .down) { press in
                            guard press.modifiers.contains(.command) else { return .ignored }
                            editor.endEditing(text)
                            return .handled
                        }
                } else {
                    TextField("", text: $text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(layout.leading ? .leading : .center)
                        .font(.system(size: max(style.size, 9)))
                        .foregroundStyle(Color(hex: style.color))
                        .padding(.horizontal, layout.leading ? 8 : 0)
                        .frame(width: max(r.width - (layout.below ? 0 : 16), 40), alignment: layout.leading ? .leading : .center)
                        .background {
                            if layout.below { Color.white.opacity(0.9).clipShape(.rect(cornerRadius: 4)) }
                        }
                        .position(x: r.midX, y: r.midY)
                        .onSubmit { editor.endEditing(text) }
                        #if os(macOS)
                        .onExitCommand { editor.endEditing(nil) }
                        #endif
                }
            }
            .tint(Color(hex: Palette.coral))
            .focused($focused)
            .onChange(of: text) { _, new in editor.editingDraft = new }
            .onChange(of: focused) { _, now in if !now, editor.editing == id { editor.endEditing(text) } }
            .onAppear {
                text = editor.editingText(of: id)
                editor.editingDraft = text
                focused = true
            }
            .transition(.opacity)
        }
    }
}

/// Nút "…" nổi cạnh vùng chọn: mở menu tuỳ chọn (cũng mở bằng chuột phải).
struct SelectionOptionsButton: View {
    let editor: CanvasEditor

    var body: some View {
        if let p = editor.optionsAnchor, editor.optionsMenu == nil {
            Button { editor.showOptionsForSelection() } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .help("Tuỳ chọn (chuột phải)")
            .position(x: p.x, y: p.y)
        }
    }
}

/// Menu tuỳ chọn theo ngữ cảnh: hình, connector, hoặc chỗ trống.
struct CanvasOptionsMenu: View {
    let editor: CanvasEditor
    let request: OptionsMenuRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let id = request.target, editor.state.isLive(id) || editor.selection.contains(id) {
                if editor.state.kind(of: id) == .edge { edgeItems(id) } else { nodeItems(id) }
            } else {
                canvasItems
            }
        }
        .padding(6)
        .frame(minWidth: 230)
        .labelStyle(.titleAndIcon)
        .buttonStyle(OptionRowStyle())
    }

    private func close() { editor.optionsMenu = nil }

    private func item(_ title: String, _ image: String, shortcut: String? = nil, role: ButtonRole? = nil,
                      _ action: @escaping () -> Void) -> some View {
        Button(role: role) {
            close()
            action()
        } label: {
            HStack {
                Label(title, systemImage: image)
                Spacer(minLength: 16)
                if let shortcut { Text(shortcut).foregroundStyle(.secondary).font(.caption) }
            }
        }
    }

    @ViewBuilder
    private func nodeItems(_ id: ObjectID) -> some View {
        let additions = editor.bodyAdditions(for: id)
        item("Sửa chữ", "character.cursor.ibeam", shortcut: "↩") { editor.beginEditing(id) }
        if editor.hasBody(id) {
            item("Sửa nội dung", "text.alignleft") { editor.beginEditing(id, body: true) }
        }
        if !additions.isEmpty {
            Divider().padding(.vertical, 3)
            ForEach(additions) { a in
                item(a.title, a.systemImage) { editor.add(a, to: id) }
            }
        }
        Divider().padding(.vertical, 3)
        item("Thêm hình nối tiếp", "arrow.right.square", shortcut: "⇥") { editor.addChildToSelection() }
        item("Mô tả (Markdown)…", "text.alignleft") { editor.openDescription(id) }
        item("Bình luận", "text.bubble") { editor.beginComment(on: id) }
        Divider().padding(.vertical, 3)
        commonItems(id)
    }

    @ViewBuilder
    private func edgeItems(_ id: ObjectID) -> some View {
        let info = editor.selectionInfo
        item(editor.state.title(of: id)?.isEmpty == false ? "Sửa nhãn" : "Thêm nhãn", "character.cursor.ibeam", shortcut: "↩") {
            editor.beginEditing(id)
        }
        Menu {
            ForEach(["Biểu đồ lớp", "Biểu đồ tuần tự", "Ca sử dụng & trạng thái"], id: \.self) { section in
                Section(section) {
                    ForEach(UMLRelation.allCases.filter { $0.section == section }) { r in
                        Button(r.title) { close(); editor.applyRelation(r) }
                    }
                }
            }
        } label: {
            Label("Quan hệ UML", systemImage: "point.3.connected.trianglepath.dotted")
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 8).padding(.vertical, 4)
        Menu {
            Button("Thẳng") { close(); editor.setLineStyle("straight") }
            Button("Gấp khúc") { close(); editor.setLineStyle("orthogonal") }
            Button("Cong") { close(); editor.setLineStyle("curved") }
        } label: {
            Label("Kiểu đường: " + (info.lineStyle == "straight" ? "thẳng" : info.lineStyle == "curved" ? "cong" : "gấp khúc"),
                  systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 8).padding(.vertical, 4)
        item("Đảo chiều", "arrow.left.arrow.right") { editor.reverseSelectedEdges() }
        item("Mô tả (Markdown)…", "text.alignleft") { editor.openDescription(id) }
        item("Bình luận", "text.bubble") { editor.beginComment(on: id) }
        Divider().padding(.vertical, 3)
        commonItems(id)
    }

    @ViewBuilder
    private func commonItems(_ id: ObjectID) -> some View {
        let locked = editor.selectionInfo.locked
        item("Sao chép định dạng", "paintbrush.pointed") { editor.copyFormat() }
        item("Nhân bản", "plus.square.on.square", shortcut: "⌘D") { editor.duplicateSelection() }
        item("Đưa lên trên cùng", "square.3.layers.3d.top.filled", shortcut: "⌘]") { editor.reorderSelection(toFront: true) }
        item("Đưa xuống dưới cùng", "square.3.layers.3d.bottom.filled", shortcut: "⌘[") { editor.reorderSelection(toFront: false) }
        item(locked ? "Mở khoá" : "Khoá", locked ? "lock.open" : "lock") { editor.toggleLock() }
        Divider().padding(.vertical, 3)
        item("Xoá", "trash", shortcut: "⌫", role: .destructive) { editor.deleteSelection() }
    }

    @ViewBuilder
    private var canvasItems: some View {
        item("Thêm hình tại đây", "square.on.circle") { editor.addShape(at: request.world) }
        item("Thêm chữ tại đây", "textformat") { editor.addText(at: request.world) }
        item("Thêm ghi chú dán", "note") { editor.addShape(.note, at: request.world) }
        Divider().padding(.vertical, 3)
        item("Dán", "doc.on.clipboard", shortcut: "⌘V") { editor.paste() }
        item("Chọn tất cả", "checkmark.rectangle.stack", shortcut: "⌘A") { editor.key(.selectAll) }
        item("Bình luận trang", "text.bubble") { editor.beginComment(on: nil) }
    }
}

/// Dòng menu: nền nổi khi rê chuột.
private struct OptionRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(configuration.role == .destructive ? Color.red : Color.primary)
                .background(hovering || configuration.isPressed ? Color.accentColor.opacity(0.14) : .clear,
                            in: .rect(cornerRadius: 6))
                .contentShape(.rect)
                .onHover { hovering = $0 }
        }
    }
}
