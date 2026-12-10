import DesignSystem
import NodalCore
import NodalCRDT
import SwiftUI

/// Ngăn kéo bên phải: mô tả Markdown của một khối. Ba chế độ: Xem (Markdown đã định dạng, bấm được checklist),
/// Sửa (ô soạn + thanh định dạng), Song song (soạn và xem cùng lúc). Kéo mép trái để đổi độ rộng;
/// theme và cỡ chữ đổi trong menu "Aa" và được nhớ.
struct DescriptionDrawer: View {
    enum Mode: String, CaseIterable, Identifiable {
        case read = "Xem", edit = "Sửa", split = "Song song"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .read: "doc.richtext"
            case .edit: "square.and.pencil"
            case .split: "rectangle.split.1x2"
            }
        }
    }

    let editor: CanvasEditor
    let id: ObjectID

    @AppStorage("nodal.description.width") private var width = 460.0
    @AppStorage("nodal.description.theme") private var themeName = MarkdownTheme.standard.name
    @AppStorage("nodal.description.fontSize") private var fontSize = 14.0
    @State private var mode: Mode = .read
    @State private var titleDraft = ""
    @State private var controller = MarkdownEditController()
    @State private var dragStart: Double?

    private var theme: MarkdownTheme {
        var t = MarkdownTheme.named(themeName)
        let scale = fontSize / 14
        t.bodySize *= scale
        return t
    }

    var body: some View {
        let text = editor.descriptionText(of: id)
        HStack(spacing: 0) {
            resizeHandle
            VStack(alignment: .leading, spacing: 0) {
                header(text)
                Divider()
                switch mode {
                case .read:
                    reader(text)
                case .edit:
                    VStack(spacing: 0) {
                        formatBar
                        Divider()
                        source.padding(Spacing.s)
                    }
                case .split:
                    VStack(spacing: 0) {
                        formatBar
                        Divider()
                        source.padding(Spacing.s).frame(maxHeight: .infinity)
                        Divider()
                        reader(text).frame(maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .onAppear { load(text) }
        .onChange(of: id) { old, _ in
            saveTitle(of: old)
            load(editor.descriptionText(of: id))
        }
        .onDisappear { saveTitle(of: id) }
    }

    private func saveTitle(of object: ObjectID) {
        if editor.state.isLive(object), !titleDraft.isEmpty, editor.state.title(of: object) != titleDraft {
            editor.rename(object, to: titleDraft)
        }
    }

    private func load(_ text: String) {
        titleDraft = editor.state.title(of: id) ?? ""
        mode = text.isEmpty ? .edit : .read
    }

    // MARK: Phần

    private func header(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "text.alignleft")
                    .foregroundStyle(Color(hex: Palette.accent))
                TextField("Tiêu đề", text: $titleDraft)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .onSubmit { editor.rename(id, to: titleDraft) }
                Spacer(minLength: 0)
                appearanceMenu
                Button("Đóng", systemImage: "xmark") { editor.closeDescription() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Đóng mô tả")
            }
            HStack(spacing: Spacing.s) {
                Picker("Chế độ", selection: $mode) {
                    ForEach(Mode.allCases) { m in Label(m.rawValue, systemImage: m.symbol).tag(m) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
                let progress = MarkdownParser.taskProgress(text)
                if progress.total > 0 {
                    Gauge(value: Double(progress.done), in: 0 ... Double(progress.total)) {
                        EmptyView()
                    } currentValueLabel: {
                        Text("\(progress.done)/\(progress.total)").font(.caption2.monospacedDigit())
                    }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(Color(hex: Palette.accent))
                    .frame(width: 90)
                    .help("Tiến độ checklist")
                }
            }
        }
        .padding(Spacing.m)
    }

    private func reader(_ text: String) -> some View {
        ScrollView {
            if text.isEmpty {
                VStack(spacing: Spacing.s) {
                    Image(systemName: "doc.text").font(.largeTitle).foregroundStyle(.tertiary)
                    Text("Chưa có mô tả").font(.headline)
                    Text("Viết mô tả bằng Markdown: tiêu đề, danh sách, checklist, bảng, code, callout.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Viết mô tả", systemImage: "square.and.pencil") { mode = .edit }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
                .padding(.horizontal, Spacing.m)
            } else {
                MarkdownView(source: text, theme: theme) { line in editor.toggleTask(atLine: line, of: id) }
                    .padding(Spacing.m)
            }
        }
    }

    private var source: some View {
        NoteEditor(editor: editor, object: id, field: editor.descriptionField(of: id), controller: controller)
            .frame(maxHeight: .infinity)
    }

    private var formatBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                Menu {
                    Button("Tiêu đề 1") { controller.prefixLines("# ") }
                    Button("Tiêu đề 2") { controller.prefixLines("## ") }
                    Button("Tiêu đề 3") { controller.prefixLines("### ") }
                } label: {
                    Image(systemName: "textformat.size")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Tiêu đề")
                tool("bold", "Đậm (**)") { controller.wrap("**", "**", placeholder: "chữ đậm") }
                tool("italic", "Nghiêng (*)") { controller.wrap("*", "*", placeholder: "chữ nghiêng") }
                tool("strikethrough", "Gạch ngang (~~)") { controller.wrap("~~", "~~", placeholder: "gạch") }
                tool("chevron.left.forwardslash.chevron.right", "Code trong dòng (`)") { controller.wrap("`", "`", placeholder: "code") }
                tool("link", "Liên kết") { controller.wrap("[", "](https://)", placeholder: "liên kết") }
                Divider().frame(height: 16).padding(.horizontal, 3)
                tool("list.bullet", "Danh sách") { controller.prefixLines("- ") }
                tool("list.number", "Danh sách đánh số") { controller.prefixLines("", numbered: true) }
                tool("checklist", "Checklist") { controller.prefixLines("- [ ] ") }
                tool("text.quote", "Trích dẫn") { controller.prefixLines("> ") }
                Divider().frame(height: 16).padding(.horizontal, 3)
                tool("curlybraces", "Khối code") { controller.insertBlock("```swift\ncode\n```", selectFirst: "code") }
                tool("tablecells", "Bảng") {
                    controller.insertBlock("| Cột 1 | Cột 2 |\n| --- | --- |\n| ô | ô |", selectFirst: "Cột 1")
                }
                Menu {
                    Button("Ghi chú") { controller.insertBlock("> [!NOTE]\n> Nội dung", selectFirst: "Nội dung") }
                    Button("Mẹo") { controller.insertBlock("> [!TIP]\n> Nội dung", selectFirst: "Nội dung") }
                    Button("Quan trọng") { controller.insertBlock("> [!IMPORTANT]\n> Nội dung", selectFirst: "Nội dung") }
                    Button("Lưu ý") { controller.insertBlock("> [!WARNING]\n> Nội dung", selectFirst: "Nội dung") }
                } label: {
                    Image(systemName: "exclamationmark.bubble")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Callout")
                tool("minus", "Đường kẻ ngang") { controller.insertBlock("---") }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, 6)
        }
    }

    private func tool(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 22)
        }
        .help(help)
    }

    private var appearanceMenu: some View {
        Menu {
            Picker("Giao diện", selection: $themeName) {
                ForEach(MarkdownTheme.presets) { Text($0.name).tag($0.name) }
            }
            .pickerStyle(.inline)
            Section("Cỡ chữ") {
                Button("Lớn hơn", systemImage: "textformat.size.larger") { fontSize = min(fontSize + 1, 22) }
                Button("Nhỏ hơn", systemImage: "textformat.size.smaller") { fontSize = max(fontSize - 1, 10) }
                Button("Mặc định") { fontSize = 14 }
            }
            Section("Độ rộng") {
                Button("Hẹp") { width = 380 }
                Button("Vừa") { width = 460 }
                Button("Rộng") { width = 640 }
            }
        } label: {
            Image(systemName: "textformat")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Giao diện mô tả")
    }

    /// Mép trái: kéo để đổi độ rộng ngăn kéo.
    private var resizeHandle: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8)
            .contentShape(.rect)
            .overlay(Capsule().fill(.secondary.opacity(0.35)).frame(width: 3, height: 36))
            #if os(macOS)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            #endif
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { g in
                        let start = dragStart ?? width
                        if dragStart == nil { dragStart = width }
                        width = min(max(start - g.translation.width, 320), 900)
                    }
                    .onEnded { _ in dragStart = nil }
            )
    }
}
