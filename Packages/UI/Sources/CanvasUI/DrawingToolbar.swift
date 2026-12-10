import DesignSystem
import NodalCRDT
import SwiftUI

/// Thanh công cụ vẽ trên canvas (giữa, phía trên): chọn · pan · khối · đường nối · chữ · ghi chú · bút.
/// Bên dưới là thanh thuộc tính theo vùng chọn (màu nền, viền, nét, cỡ chữ, kiểu đường).
struct DrawingToolbar: View {
    @Bindable var editor: CanvasEditor
    @Namespace private var selectionPill
    @State private var showStencils = false

    var body: some View {
        VStack(spacing: Spacing.s) {
            HStack(spacing: 2) {
                tool(.select, "cursorarrow", "Chọn (V)")
                tool(.hand, "hand.raised", "Kéo màn hình (H, hoặc giữ Space)")
                Divider().frame(height: 22).padding(.horizontal, 4)
                shapeTool
                tool(.connector, "arrow.up.right", "Đường nối (L): kéo từ khối này sang khối khác")
                tool(.text, "textformat", "Chữ (T)")
                tool(.note, "note.text", "Ghi chú dán (N)")
                tool(.pen, "pencil.tip", "Bút vẽ tay (P)")
                tool(.comment, "text.bubble", "Bình luận (C): nhấp vào khối để bình luận")
                if editor.tool == .pen {
                    penOptions.transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .padding(5)
            .glassEffect(.regular, in: .capsule)
            .animation(.spring(response: 0.32, dampingFraction: 0.8), value: editor.tool)

            PropertyBar(editor: editor)
        }
    }

    private func tool(_ t: CanvasEditor.Tool, _ symbol: String, _ help: String) -> some View {
        Button { editor.tool = t } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 34, height: 34)
                .foregroundStyle(editor.tool == t ? Color.white : Color.primary)
                .background { if editor.tool == t { pill } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var pill: some View {
        Capsule()
            .fill(LinearGradient(colors: [Color(hex: Palette.sky), Color(hex: Palette.indigo)], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color(hex: Palette.indigo).opacity(0.35), radius: 4, y: 2)
            .matchedGeometryEffect(id: "pill", in: selectionPill)
    }

    /// Công cụ khối: biểu tượng là khối dùng gần nhất; nút mũi tên nhỏ mở bảng chọn khối.
    private var shapeTool: some View {
        let active: Bool = if case .shape = editor.tool { true } else { false }
        return HStack(spacing: 0) {
            Button { editor.tool = .shape(editor.lastStencil) } label: {
                StencilPreview(stencil: editor.lastStencil)
                    .scaleEffect(0.55)
                    .frame(width: 34, height: 34)
                    .background { if active { pill } }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Khối (R): nhấp để đặt, kéo để vẽ theo cỡ")
            Button { showStencils.toggle() } label: {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .frame(width: 14, height: 34).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showStencils, arrowEdge: .bottom) {
                ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(Stencil.groups, id: \.title) { group in
                        Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(64)), count: 4), alignment: .leading, spacing: 6) {
                            ForEach(group.stencils) { s in
                                Button {
                                    editor.lastStencil = s
                                    editor.tool = .shape(s)
                                    showStencils = false
                                } label: {
                                    VStack(spacing: 2) {
                                        StencilPreview(stencil: s)
                                        Text(s.title).font(.caption2).lineLimit(1).foregroundStyle(.secondary)
                                    }
                                    .frame(width: 64, height: 62)
                                    .background(RoundedRectangle(cornerRadius: 10)
                                        .fill(Color(hex: Palette.accent).opacity(editor.lastStencil == s ? 0.1 : 0)))
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .help(s.title)
                            }
                        }
                    }
                }
                .padding(Spacing.m)
                }
                .frame(width: 300, height: 480)
            }
        }
    }

    private var penOptions: some View {
        HStack(spacing: 6) {
            ForEach([Palette.indigo, Palette.coral, Palette.accent, 0x2F9E62, Palette.ink], id: \.self) { c in
                Button { editor.penColor = c } label: {
                    Circle().fill(Color(hex: c)).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color(hex: Palette.accent), lineWidth: editor.penColor == c ? 2 : 0).padding(-3))
                }
                .buttonStyle(.plain)
            }
            Picker("Nét", selection: $editor.penWidth) {
                ForEach([2.0, 3, 5, 8], id: \.self) { w in Text("\(Int(w)) pt").tag(w) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.leading, 6)
    }
}

/// Thanh thuộc tính: hiện khi có vùng chọn, nội dung theo loại đối tượng đang chọn.
struct PropertyBar: View {
    let editor: CanvasEditor

    var body: some View {
        let info = editor.selectionInfo
        Group {
            if !info.isEmpty {
                HStack(spacing: Spacing.m) {
                    if info.nodes > 0 {
                        ColorWell(title: "Nền", symbol: "paintbrush.fill", color: info.fill, palette: Palette.fills) {
                            editor.setFill($0)
                        }
                    }
                    ColorWell(title: info.nodes > 0 ? "Viền" : "Màu nét", symbol: "square.dashed", color: info.stroke, palette: Palette.strokes) {
                        editor.setStyle(.stroke, .int(Int64($0)), name: "Đổi màu viền")
                    }
                    widthMenu(info)
                    if info.nodes > 0 { fontStepper(info) }
                    if info.edges > 0 { lineControls(info) }
                    Divider().frame(height: 18)
                    arrangeMenu(info)
                    Button(info.locked ? "Mở khoá" : "Khoá", systemImage: info.locked ? "lock.fill" : "lock.open") { editor.toggleLock() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(info.locked ? Color(hex: Palette.coral) : .primary)
                        .help(info.locked ? "Mở khoá" : "Khoá: không kéo, sửa hay xoá được")
                    Button("Bình luận", systemImage: "text.bubble") { editor.beginComment(on: editor.selection.first) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Bình luận về khối này")
                    Button("Xoá", systemImage: "trash", role: .destructive) { editor.deleteSelection() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Xoá (Delete)")
                }
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, 7)
                .glassEffect(.regular, in: .capsule)
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.95, anchor: .top)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: info.isEmpty)
    }

    private func widthMenu(_ info: CanvasEditor.SelectionInfo) -> some View {
        Menu {
            ForEach([0.0, 1, 1.5, 2, 3, 4, 6], id: \.self) { w in
                Button(w == 0 ? "Không viền" : "\(w.formatted()) pt") {
                    editor.setStyle(.strokeWidth, .double(w), name: "Đổi độ dày nét")
                }
            }
        } label: {
            Label("\((info.strokeWidth ?? 2).formatted()) pt", systemImage: "lineweight")
                .font(.callout.monospacedDigit())
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        #endif
        .fixedSize()
        .help("Độ dày nét")
    }

    private func fontStepper(_ info: CanvasEditor.SelectionInfo) -> some View {
        let size = info.fontSize ?? 15
        return HStack(spacing: 4) {
            Button("Chữ nhỏ hơn", systemImage: "textformat.size.smaller") {
                editor.setStyle(.fontSize, .double(max(size - 2, 8)), name: "Đổi cỡ chữ")
            }
            Text("\(Int(size))").font(.callout.monospacedDigit()).frame(minWidth: 22)
                .contentTransition(.numericText())
                .animation(.snappy, value: size)
            Button("Chữ lớn hơn", systemImage: "textformat.size.larger") {
                editor.setStyle(.fontSize, .double(min(size + 2, 96)), name: "Đổi cỡ chữ")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Cỡ chữ")
    }

    private func arrangeMenu(_ info: CanvasEditor.SelectionInfo) -> some View {
        let many = info.nodes + info.edges + info.inks >= 2
        return Menu {
            Section("Căn lề") {
                Button("Trái", systemImage: "align.horizontal.left") { editor.align(.left) }
                Button("Giữa ngang", systemImage: "align.horizontal.center") { editor.align(.centerX) }
                Button("Phải", systemImage: "align.horizontal.right") { editor.align(.right) }
                Button("Trên", systemImage: "align.vertical.top") { editor.align(.top) }
                Button("Giữa dọc", systemImage: "align.vertical.center") { editor.align(.centerY) }
                Button("Dưới", systemImage: "align.vertical.bottom") { editor.align(.bottom) }
            }
            .disabled(!many)
            Section("Phân bố đều") {
                Button("Theo chiều ngang", systemImage: "distribute.horizontal.center") { editor.distribute(horizontally: true) }
                Button("Theo chiều dọc", systemImage: "distribute.vertical.center") { editor.distribute(horizontally: false) }
            }
            .disabled(info.nodes + info.inks < 3)
            Section {
                Button("Đưa lên trên cùng", systemImage: "square.3.layers.3d.top.filled") { editor.reorderSelection(toFront: true) }
                Button("Đưa xuống dưới cùng", systemImage: "square.3.layers.3d.bottom.filled") { editor.reorderSelection(toFront: false) }
            }
            Section {
                Button("Nhóm", systemImage: "rectangle.3.group") { editor.groupSelection() }.disabled(!many)
                Button("Bỏ nhóm", systemImage: "rectangle.dashed") { editor.ungroupSelection() }.disabled(!info.grouped)
                Button("Nhân bản", systemImage: "plus.square.on.square") { editor.duplicateSelection() }
            }
            if editor.layers.count > 1 {
                Section("Chuyển sang lớp") {
                    ForEach(editor.layers) { l in
                        Button(l.title) { editor.moveSelection(to: l.id) }
                    }
                }
            }
        } label: {
            Label("Sắp xếp", systemImage: "square.grid.3x3.topleft.filled")
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        #endif
        .labelStyle(.iconOnly)
        .fixedSize()
        .help("Căn lề, phân bố, thứ tự, nhóm")
    }

    private func lineControls(_ info: CanvasEditor.SelectionInfo) -> some View {
        HStack(spacing: Spacing.s) {
            Picker("Kiểu đường", selection: Binding(
                get: { info.lineStyle },
                set: { editor.setStyle(.lineStyle, .string($0), name: "Đổi kiểu đường") })) {
                Image(systemName: "arrow.turn.down.right").tag("orthogonal").help("Vuông góc")
                Image(systemName: "line.diagonal").tag("straight").help("Thẳng")
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").tag("curved").help("Cong")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Picker("Nét", selection: Binding(
                get: { info.dash },
                set: { editor.setStyle(.dash, .string($0), name: "Đổi kiểu nét") })) {
                Text("━").tag("solid").help("Liền")
                Text("╍").tag("dashed").help("Gạch")
                Text("┉").tag("dotted").help("Chấm")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Toggle(isOn: Binding(
                get: { info.startArrow },
                set: { editor.setStyle(.startArrow, .bool($0), name: "Đổi mũi tên") })) {
                Image(systemName: "arrow.left")
            }
            .toggleStyle(.button)
            .help("Mũi tên ở đầu nguồn")
            Toggle(isOn: Binding(
                get: { info.endArrow },
                set: { editor.setStyle(.endArrow, .bool($0), name: "Đổi mũi tên") })) {
                Image(systemName: "arrow.right")
            }
            .toggleStyle(.button)
            .help("Mũi tên ở đầu đích")
        }
    }
}

/// Ô màu mở bảng màu.
struct ColorWell: View {
    let title: String
    let symbol: String
    let color: UInt32?
    let palette: [UInt32]
    let onPick: (UInt32) -> Void
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(color.map(Color.init(hex:)) ?? .clear)
                    .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
                    .overlay { if color == nil { Image(systemName: "slash.circle").font(.caption2).foregroundStyle(.secondary) } }
                    .frame(width: 16, height: 16)
                Text(title).font(.callout)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            FillSwatches(current: color) { onPick($0); open = false }
                .padding(Spacing.m)
        }
        .help(title)
    }
}
