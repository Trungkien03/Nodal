import DesignSystem
import NodalCore
import NodalCRDT
import SwiftUI

// MARK: Trang

/// Thanh tab trang (dưới, trái): chuyển trang, thêm, đổi tên, nhân bản, xoá; kèm nút lớp.
struct PageTabs: View {
    let editor: CanvasEditor
    @State private var renaming: ObjectID??
    @State private var draft = ""
    @State private var showLayers = false
    @Namespace private var tabPill

    var body: some View {
        HStack(spacing: 2) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(editor.pages, id: \.id) { page in
                        tab(page)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: 520)
            .fixedSize(horizontal: true, vertical: false)
            Button("Thêm trang", systemImage: "plus") { withAnimation(.snappy) { editor.addPage() } }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 28, height: 28)
                .help("Thêm trang")
            Divider().frame(height: 18).padding(.horizontal, 2)
            Button("Lớp", systemImage: "square.3.layers.3d") { showLayers.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 28, height: 28)
                .help("Lớp của trang")
                .popover(isPresented: $showLayers, arrowEdge: .top) { LayersPanel(editor: editor).frame(width: 260) }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: editor.visiblePage)
    }

    @ViewBuilder
    private func tab(_ page: (id: ObjectID?, title: String)) -> some View {
        let active = page.id == editor.visiblePage
        if renaming == .some(page.id) {
            TextField("Tên trang", text: $draft)
                .textFieldStyle(.plain)
                .font(.callout.weight(.medium))
                .frame(width: 110)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.background))
                .onSubmit { commitRename(page.id) }
                #if os(macOS)
                .onExitCommand { renaming = nil }
                #endif
        } else {
            Button { editor.show(page: page.id) } label: {
                Text(page.title)
                    .font(.callout.weight(active ? .semibold : .regular))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .background {
                        if active {
                            Capsule()
                                .fill(LinearGradient(colors: [Color(hex: Palette.sky), Color(hex: Palette.indigo)],
                                                     startPoint: .top, endPoint: .bottom))
                                .matchedGeometryEffect(id: "tab", in: tabPill)
                        }
                    }
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture(count: 2).onEnded { startRename(page) })
            .contextMenu {
                Button("Đổi tên", systemImage: "pencil") { startRename(page) }
                Button("Nhân bản trang", systemImage: "plus.square.on.square") { editor.duplicatePage(page.id) }
                if let id = page.id, editor.pages.count > 1 {
                    Divider()
                    Button("Xoá trang", systemImage: "trash", role: .destructive) { editor.deletePage(id) }
                }
            }
        }
    }

    private func startRename(_ page: (id: ObjectID?, title: String)) {
        draft = page.title
        renaming = .some(page.id)
    }

    private func commitRename(_ id: ObjectID?) {
        let title = draft.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { editor.renamePage(id, to: title) }
        renaming = nil
    }
}

// MARK: Lớp

struct LayersPanel: View {
    @Bindable var editor: CanvasEditor

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                Text("Lớp").font(.headline)
                Spacer()
                Button("Thêm lớp", systemImage: "plus") { editor.addLayer() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            ForEach(editor.layers) { layer in
                row(layer)
            }
            Text("Khối mới được thêm vào lớp đang chọn. Lớp ẩn không hiện, lớp khoá không kéo hay sửa được.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.m)
    }

    private func row(_ layer: CanvasEditor.LayerInfo) -> some View {
        let active = editor.activeLayer == layer.id
        return HStack(spacing: Spacing.s) {
            Image(systemName: active ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(active ? Color(hex: Palette.accent) : .secondary)
            Text(layer.title).lineLimit(1).opacity(layer.hidden ? 0.45 : 1)
            Spacer()
            if let id = layer.id {
                Button(layer.hidden ? "Hiện" : "Ẩn", systemImage: layer.hidden ? "eye.slash" : "eye") {
                    editor.setLayer(id, hidden: !layer.hidden)
                }
                Button(layer.locked ? "Mở khoá" : "Khoá", systemImage: layer.locked ? "lock.fill" : "lock.open") {
                    editor.setLayer(id, locked: !layer.locked)
                }
                Menu("Thêm", systemImage: "ellipsis") {
                    Button("Chuyển vùng chọn vào lớp này") { editor.moveSelection(to: id) }
                        .disabled(editor.selection.isEmpty)
                    Button("Xoá lớp", role: .destructive) { editor.deleteLayer(id) }
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                #endif
                .fixedSize()
            } else {
                Button("Chuyển vùng chọn vào lớp nền", systemImage: "arrow.down.to.line") { editor.moveSelection(to: nil) }
                    .disabled(editor.selection.isEmpty)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: Palette.accent).opacity(active ? 0.1 : 0)))
        .contentShape(.rect)
        .onTapGesture { editor.activeLayer = layer.id }
    }
}

// MARK: Bình luận

/// Bảng bình luận (cạnh phải): chuỗi bình luận theo trang, trả lời, giải quyết.
struct CommentsPanel: View {
    @Bindable var editor: CanvasEditor
    @State private var draft = ""
    @State private var replyDrafts: [ObjectID: String] = [:]
    @State private var showResolved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Bình luận", systemImage: "text.bubble").font(.headline)
                Spacer()
                Toggle("Đã giải quyết", isOn: $showResolved)
                    .toggleStyle(.button)
                    .font(.caption)
                Button("Đóng", systemImage: "xmark") { editor.showsComments = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .padding(Spacing.m)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.s) {
                        let threads = editor.comments.filter { showResolved || !$0.resolved }
                        if threads.isEmpty {
                            ContentUnavailableView("Chưa có bình luận", systemImage: "text.bubble",
                                                   description: Text("Chọn công cụ bình luận (C) rồi nhấp vào khối, hoặc viết cho cả trang bên dưới."))
                                .padding(.top, Spacing.l)
                        }
                        ForEach(threads) { thread in
                            card(thread).id(thread.id)
                        }
                    }
                    .padding(Spacing.m)
                }
                .onChange(of: editor.focusedComment) { _, id in
                    if let id { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            Divider()
            composer
        }
        .frame(width: 300)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            let target = editor.commentDraftTarget
            HStack(spacing: 4) {
                Image(systemName: target == nil ? "doc" : "square.on.circle")
                Text(target.map { "Về: \(editor.state.title(of: $0) ?? "khối")" } ?? "Bình luận cho cả trang")
                    .lineLimit(1)
                if target != nil {
                    Button("Bỏ", systemImage: "xmark.circle.fill") { editor.commentDraftTarget = nil }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack(alignment: .bottom) {
                TextField("Viết bình luận…", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .onSubmit(send)
                Button("Gửi", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.title2)
                    .foregroundStyle(Color(hex: Palette.accent))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Spacing.m)
    }

    private func send() {
        editor.addComment(draft, on: editor.commentDraftTarget)
        draft = ""
        editor.commentDraftTarget = nil
    }

    private func card(_ c: CanvasEditor.CommentInfo) -> some View {
        let focused = editor.focusedComment == c.id
        return VStack(alignment: .leading, spacing: 6) {
            if let t = c.targetTitle {
                Button { if let target = c.target { editor.reveal(target) } } label: {
                    Label(t, systemImage: "scope").font(.caption).lineLimit(1)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(hex: Palette.accent))
            }
            message(c)
            ForEach(c.replies) { r in
                message(r).padding(.leading, Spacing.m)
            }
            HStack {
                TextField("Trả lời…", text: Binding(get: { replyDrafts[c.id, default: ""] }, set: { replyDrafts[c.id] = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                    .onSubmit {
                        editor.addComment(replyDrafts[c.id, default: ""], on: c.target, replyTo: c.id)
                        replyDrafts[c.id] = nil
                    }
                Button(c.resolved ? "Mở lại" : "Giải quyết", systemImage: c.resolved ? "arrow.uturn.backward.circle" : "checkmark.circle") {
                    withAnimation(.snappy) { editor.resolveComment(c.id, resolved: !c.resolved) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(c.resolved ? Color.secondary : Color.green)
                .help(c.resolved ? "Mở lại" : "Đánh dấu đã giải quyết")
                Menu("Thêm", systemImage: "ellipsis") {
                    Button("Xoá chuỗi bình luận", role: .destructive) { editor.deleteComment(c.id) }
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                #endif
                .labelStyle(.iconOnly)
                .fixedSize()
            }
        }
        .padding(Spacing.s + 2)
        .background(RoundedRectangle(cornerRadius: 12).fill(.background.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: Palette.coral).opacity(focused ? 0.8 : 0), lineWidth: 1.5))
        .opacity(c.resolved ? 0.6 : 1)
        .onTapGesture {
            editor.focusedComment = c.id
            if let target = c.target { editor.reveal(target) }
        }
    }

    private func message(_ c: CanvasEditor.CommentInfo) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(initials(c.author))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color(hex: CollaboratorColors.color(for: c.author))))
                Text(c.author.isEmpty ? "Ẩn danh" : c.author).font(.caption.weight(.semibold))
                Text(c.date, format: .relative(presentation: .named)).font(.caption2).foregroundStyle(.secondary)
            }
            Text(c.text).font(.callout).textSelection(.enabled)
        }
    }

    private func initials(_ name: String) -> String {
        let parts = name.split(separator: " ")
        return String((parts.first?.prefix(1) ?? "?") + (parts.count > 1 ? parts.last!.prefix(1) : ""))
    }
}

/// Màu ổn định theo tên người (bình luận, con trỏ cộng tác).
enum CollaboratorColors {
    static let palette: [UInt32] = [Palette.coral, Palette.indigo, Palette.accent, 0x2F9E62, Palette.apricot, 0x9B5DE5]

    static func color(for name: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for b in name.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return palette[Int(h % UInt32(palette.count))]
    }
}

extension CanvasEditor {
    /// Màu của người cộng tác theo tên (cùng màu trong bình luận và con trỏ).
    public static func collaboratorColor(for name: String) -> UInt32 { CollaboratorColors.color(for: name) }
}
