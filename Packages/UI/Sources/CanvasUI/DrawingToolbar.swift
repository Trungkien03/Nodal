import DesignSystem
import Geometry
import NodalCRDT
import RenderEngine
import SwiftUI

// MARK: Thanh công cụ dọc (trái)

/// Thanh công cụ dọc bên trái canvas: chọn · pan · thư viện khối · đường nối · chữ · ghi chú · bút · bình luận.
struct ToolRail: View {
    @Bindable var editor: CanvasEditor
    @Namespace private var selectionPill
    @State private var showLibrary = false

    var body: some View {
        VStack(spacing: 2) {
            tool(.select, "cursorarrow", "Chọn (V)")
            tool(.hand, "hand.raised", "Kéo màn hình (H, hoặc giữ Space)")
            Divider().frame(width: 22).padding(.vertical, 4)
            shapeTool
            tool(.connector, "arrow.up.right", "Đường nối (L): kéo từ khối này sang khối khác")
            tool(.text, "textformat", "Chữ (T)")
            tool(.note, "note.text", "Ghi chú dán (N)")
            tool(.pen, "pencil.tip", "Bút vẽ tay (P)")
            tool(.comment, "text.bubble", "Bình luận (C): nhấp vào khối để bình luận")
            if editor.tool == .pen {
                penOptions.transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(5)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: editor.tool)
    }

    private func tool(_ t: CanvasEditor.Tool, _ symbol: String, _ help: String) -> some View {
        Button { editor.tool = t } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 36, height: 36)
                .foregroundStyle(editor.tool == t ? Color.white : Color.primary)
                .background { if editor.tool == t { pill } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var pill: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(LinearGradient(colors: [Color(hex: Palette.sky), Color(hex: Palette.indigo)], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color(hex: Palette.indigo).opacity(0.35), radius: 4, y: 2)
            .matchedGeometryEffect(id: "pill", in: selectionPill)
    }

    /// Công cụ khối: biểu tượng là khối dùng gần nhất; nhấp mở thư viện khối bên phải.
    private var shapeTool: some View {
        let active: Bool = if case .shape = editor.tool { true } else { false }
        return Button {
            if active { showLibrary.toggle() } else { editor.tool = .shape(editor.lastStencil); showLibrary = true }
        } label: {
            StencilPreview(stencil: editor.lastStencil, width: 36, height: 36)
                .background { if active { pill } }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold))
                        .foregroundStyle(active ? .white : .secondary).padding(2)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Thư viện khối (R): chọn khối, nhấp để đặt hoặc kéo để vẽ theo cỡ")
        .popover(isPresented: $showLibrary, arrowEdge: .trailing) {
            ShapeLibrary(editor: editor) { showLibrary = false }
        }
    }

    private var penOptions: some View {
        VStack(spacing: 6) {
            ForEach([Palette.indigo, Palette.coral, Palette.accent, 0x2F9E62, Palette.ink], id: \.self) { c in
                Button { editor.penColor = c } label: {
                    Circle().fill(Color(hex: c)).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Color(hex: Palette.accent), lineWidth: editor.penColor == c ? 2 : 0).padding(-3))
                }
                .buttonStyle(.plain)
            }
            Menu {
                Picker("Nét", selection: $editor.penWidth) {
                    ForEach([2.0, 3, 5, 8], id: \.self) { w in Text("\(Int(w)) pt").tag(w) }
                }
            } label: {
                Image(systemName: "lineweight")
            }
            .compactMenu()
            .fixedSize()
        }
        .padding(.vertical, 6)
    }
}

/// Thư viện khối: tìm kiếm + nhóm (cơ bản, lưu đồ, UML, ERD, BPMN, mạng).
struct ShapeLibrary: View {
    let editor: CanvasEditor
    let onPick: () -> Void
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            TextField("Tìm khối (lớp, CRC, đường đời…)", text: $query)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(groups, id: \.title) { group in
                        Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(70)), count: 4), alignment: .leading, spacing: 6) {
                            ForEach(group.stencils) { s in cell(s) }
                        }
                    }
                    if groups.isEmpty {
                        Text("Không có khối nào khớp “\(query)”").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(Spacing.m)
        .frame(width: 330, height: 520)
    }

    private var groups: [(title: String, stencils: [Stencil])] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Stencil.groups }
        return Stencil.groups.compactMap { g in
            let hits = g.stencils.filter { $0.title.lowercased().contains(q) || g.title.lowercased().contains(q) || $0.rawValue.contains(q) }
            return hits.isEmpty ? nil : (g.title, hits)
        }
    }

    private func cell(_ s: Stencil) -> some View {
        Button {
            editor.lastStencil = s
            editor.tool = .shape(s)
            onPick()
        } label: {
            VStack(spacing: 2) {
                StencilPreview(stencil: s)
                Text(s.title).font(.caption2).lineLimit(1).foregroundStyle(.secondary)
            }
            .frame(width: 70, height: 64)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color(hex: Palette.accent).opacity(editor.lastStencil == s ? 0.1 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(s.title)
    }
}

// MARK: Thanh định dạng (trên)

/// Thanh định dạng phía trên canvas: cọ định dạng · chữ (cỡ, đậm, nghiêng, gạch chân, màu, căn) ·
/// khối (nền, viền, độ dày, bóng, bo góc) · đường nối (kiểu đường, nét, hai đầu, quan hệ UML) · sắp xếp.
struct FormatBar: View {
    let editor: CanvasEditor

    var body: some View {
        let info = editor.selectionInfo
        HStack(spacing: 6) {
            Button("Sao chép định dạng", systemImage: editor.formatBrush == nil ? "paintbrush" : "paintbrush.fill") {
                if editor.formatBrush == nil { editor.copyFormat() } else { editor.formatBrush = nil }
            }
            .foregroundStyle(editor.formatBrush == nil ? Color.primary : Color(hex: Palette.accent))
            .disabled(info.isEmpty && editor.formatBrush == nil)
            .help("Sao chép định dạng: chọn đối tượng mẫu, bấm, rồi nhấp đối tượng cần áp")
            separator
            if info.isEmpty {
                Text("Chọn khối hoặc đường nối để định dạng")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            } else {
                if info.nodes > 0 {
                    textControls(info)
                    separator
                    ColorWell(title: "Nền", symbol: "paintbrush.fill", color: info.fill, palette: Palette.fills) { editor.setFill($0) }
                }
                ColorWell(title: info.nodes > 0 ? "Viền" : "Nét", symbol: "square.dashed", color: info.stroke, palette: Palette.strokes) {
                    editor.setStyle(.stroke, .int(Int64($0)), name: "Đổi màu viền")
                }
                widthMenu(info)
                if info.nodes > 0 { shapeMenu(info) }
                if info.edges > 0 {
                    separator
                    lineControls(info)
                }
                separator
                arrangeMenu(info)
                Button(info.locked ? "Mở khoá" : "Khoá", systemImage: info.locked ? "lock.fill" : "lock.open") { editor.toggleLock() }
                    .foregroundStyle(info.locked ? Color(hex: Palette.coral) : .primary)
                    .help(info.locked ? "Mở khoá" : "Khoá: không kéo, sửa hay xoá được")
                Button("Bình luận", systemImage: "text.bubble") { editor.beginComment(on: editor.selection.first) }
                    .help("Bình luận về khối này")
                Button("Xoá", systemImage: "trash", role: .destructive) { editor.deleteSelection() }
                    .help("Xoá (Delete)")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: info)
    }

    private var separator: some View { Divider().frame(height: 18).padding(.horizontal, 2) }

    // MARK: Chữ

    private func textControls(_ info: CanvasEditor.SelectionInfo) -> some View {
        let size = info.fontSize ?? 15
        return HStack(spacing: 4) {
            Menu {
                ForEach([10.0, 12, 13, 14, 15, 16, 18, 20, 24, 28, 32, 40, 48, 64], id: \.self) { s in
                    Button("\(Int(s)) pt") { editor.setStyle(.fontSize, .double(s), name: "Đổi cỡ chữ") }
                }
            } label: {
                Text("\(Int(size)) pt").font(.callout.monospacedDigit()).frame(minWidth: 40)
                    .contentTransition(.numericText())
            }
            .compactMenu()
            .fixedSize()
            .help("Cỡ chữ")
            toggle("Đậm", "bold", on: info.bold) { editor.toggleStyle(.bold, current: info.bold, name: "Chữ đậm") }
                .keyboardShortcut("b", modifiers: .command)
            toggle("Nghiêng", "italic", on: info.italic) { editor.toggleStyle(.italic, current: info.italic, name: "Chữ nghiêng") }
                .keyboardShortcut("i", modifiers: .command)
            toggle("Gạch chân", "underline", on: info.underline) {
                editor.toggleStyle(.underline, current: info.underline, name: "Gạch chân")
            }
            .keyboardShortcut("u", modifiers: .command)
            ColorWell(title: "", symbol: "textformat", color: info.textColor, palette: Palette.strokes + [0xFFFFFF]) {
                editor.setStyle(.textColor, .int(Int64($0)), name: "Đổi màu chữ")
            }
            .help("Màu chữ")
            Menu {
                Button("Căn trái", systemImage: "text.alignleft") { editor.setStyle(.textAlign, .string("left"), name: "Căn chữ") }
                Button("Căn giữa", systemImage: "text.aligncenter") { editor.setStyle(.textAlign, .string("center"), name: "Căn chữ") }
                Button("Căn phải", systemImage: "text.alignright") { editor.setStyle(.textAlign, .string("right"), name: "Căn chữ") }
            } label: {
                Image(systemName: info.textAlign == "left" ? "text.alignleft" : info.textAlign == "right" ? "text.alignright" : "text.aligncenter")
            }
            .compactMenu()
            .fixedSize()
            .disabled(!info.alignable)
            .help("Căn chữ")
        }
    }

    private func toggle(_ title: String, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .foregroundStyle(on ? Color(hex: Palette.accent) : Color.primary)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: Palette.accent).opacity(on ? 0.14 : 0)).padding(-3))
            .help(title)
    }

    // MARK: Khối

    private func widthMenu(_ info: CanvasEditor.SelectionInfo) -> some View {
        Menu {
            ForEach([0.0, 1, 1.5, 2, 3, 4, 6], id: \.self) { w in
                Button(w == 0 ? "Không viền" : "\(w.formatted()) pt") {
                    editor.setStyle(.strokeWidth, .double(w), name: "Đổi độ dày nét")
                }
            }
        } label: {
            Label("\((info.strokeWidth ?? 2).formatted()) pt", systemImage: "lineweight")
                .labelStyle(.titleAndIcon)
                .font(.callout.monospacedDigit())
        }
        .compactMenu()
        .fixedSize()
        .help("Độ dày nét")
    }

    private func shapeMenu(_ info: CanvasEditor.SelectionInfo) -> some View {
        Menu {
            Toggle("Bóng đổ", isOn: Binding(get: { info.shadow },
                                             set: { editor.setStyle(.shadow, .bool($0), name: $0 ? "Bật bóng" : "Tắt bóng") }))
            if info.cornerRadius != nil {
                Section("Bo góc") {
                    ForEach([0.0, 4, 8, 12, 20, 999], id: \.self) { r in
                        Button(r == 0 ? "Góc vuông" : r == 999 ? "Viên thuốc" : "\(Int(r)) pt") {
                            editor.setStyle(.cornerRadius, .double(r), name: "Đổi bo góc")
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "square.on.square.squareshape.controlhandles")
        }
        .compactMenu()
        .fixedSize()
        .help("Bóng đổ, bo góc")
    }

    // MARK: Đường nối

    private func lineControls(_ info: CanvasEditor.SelectionInfo) -> some View {
        HStack(spacing: 4) {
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
            Menu {
                Button("Liền") { editor.setStyle(.dash, .string("solid"), name: "Đổi kiểu nét") }
                Button("Gạch") { editor.setStyle(.dash, .string("dashed"), name: "Đổi kiểu nét") }
                Button("Chấm") { editor.setStyle(.dash, .string("dotted"), name: "Đổi kiểu nét") }
            } label: {
                DashIcon(dash: info.dash).frame(width: 26, height: 14)
            }
            .compactMenu()
            .fixedSize()
            .help("Kiểu nét")
            markerMenu(start: true, current: info.startMarker)
            markerMenu(start: false, current: info.endMarker)
            Button("Đảo chiều", systemImage: "arrow.left.arrow.right") { editor.reverseSelectedEdges() }
                .help("Đảo chiều đường nối")
            relationMenu(info)
        }
    }

    private func markerMenu(start: Bool, current: String) -> some View {
        Menu {
            ForEach(ConnectorMarker.allCases, id: \.self) { m in
                Button { editor.setMarker(start: start, m) } label: {
                    Label { Text(m.title) } icon: { Image(nsOrUI: MarkerIcon.image(m, flipped: start)) }
                }
            }
        } label: {
            MarkerIcon(marker: ConnectorMarker(rawValue: current) ?? .none, flipped: start)
                .frame(width: 30, height: 16)
        }
        .compactMenu()
        .fixedSize()
        .help(start ? "Đầu nguồn" : "Đầu đích")
    }

    private func relationMenu(_ info: CanvasEditor.SelectionInfo) -> some View {
        let current = UMLRelation.matching(dash: info.dash, start: info.startMarker, end: info.endMarker)
        let sections = Dictionary(grouping: UMLRelation.allCases, by: \.section)
        return Menu {
            ForEach(["Biểu đồ lớp", "Biểu đồ tuần tự", "Ca sử dụng & trạng thái"], id: \.self) { title in
                Section(title) {
                    ForEach(sections[title] ?? []) { r in
                        Button { editor.applyRelation(r) } label: {
                            Label { Text(r.title) } icon: {
                                Image(nsOrUI: MarkerIcon.image(r.look.end, start: r.look.start, dashed: r.look.dash != "solid"))
                            }
                        }
                    }
                }
            }
        } label: {
            Text(current.map { short($0) } ?? "UML").font(.callout.weight(.medium))
        }
        .compactMenu()
        .fixedSize()
        .help("Kiểu quan hệ UML: liên kết, tập hợp, cấu thành, kế thừa, hiện thực hoá, phụ thuộc, thông điệp…")
    }

    private func short(_ r: UMLRelation) -> String {
        switch r {
        case .association: "Liên kết"
        case .directedAssociation: "Có hướng"
        case .aggregation: "Tập hợp"
        case .composition: "Cấu thành"
        case .generalization: "Kế thừa"
        case .realization: "Hiện thực"
        case .dependency: "Phụ thuộc"
        case .syncMessage: "Đồng bộ"
        case .asyncMessage: "Bất đồng bộ"
        case .returnMessage: "Trả về"
        case .include: "include"
        case .extend: "extend"
        case .transition: "Chuyển"
        }
    }

    // MARK: Sắp xếp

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
            Image(systemName: "square.grid.3x3.topleft.filled")
        }
        .compactMenu()
        .fixedSize()
        .help("Căn lề, phân bố, thứ tự, nhóm")
    }
}

// MARK: Biểu tượng nét / đầu nối

/// Mẫu kiểu nét (liền / gạch / chấm).
struct DashIcon: View {
    let dash: String

    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            p.move(to: CGPoint(x: 2, y: size.height / 2))
            p.addLine(to: CGPoint(x: size.width - 2, y: size.height / 2))
            let pattern: [CGFloat] = switch dash {
            case "dashed": [5, 3]
            case "dotted": [0.1, 3.5]
            default: []
            }
            ctx.stroke(p, with: .color(.primary), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: pattern))
        }
    }
}

/// Đoạn thẳng ngắn kèm ký hiệu đầu nối, vẽ từ cùng hình học với canvas.
struct MarkerIcon: View {
    let marker: ConnectorMarker
    var flipped = false

    var body: some View {
        Canvas { ctx, size in
            MarkerIcon.draw(in: &ctx, size: size, end: marker, start: .none, dashed: false, flipped: flipped, color: .primary)
        }
    }

    @MainActor
    static func draw(in ctx: inout GraphicsContext, size: CGSize, end: ConnectorMarker, start: ConnectorMarker, dashed: Bool,
                     flipped: Bool, color: Color) {
        let y = size.height / 2
        var a = Point(3, y), b = Point(size.width - 3, y)
        if flipped { swap(&a, &b) }
        let item = ConnectorItem(points: [a, b], width: 1.2, startMarker: start, endMarker: end)
        let (path, parts) = MarkerGeometry.resolve(item, path: item.points)
        var line = Path()
        line.addLines(path.map { CGPoint(x: $0.x, y: $0.y) })
        ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: dashed ? [3, 2.5] : []))
        for part in parts {
            switch part {
            case let .shape(kind, center, half, rotation, filled):
                var p = Path()
                if let poly = MarkerGeometry.polygon(kind: kind, center: center, halfSize: half, rotation: rotation) {
                    p.addLines(poly.map { CGPoint(x: $0.x, y: $0.y) })
                    p.closeSubpath()
                } else {
                    p.addEllipse(in: CGRect(x: center.x - half.x, y: center.y - half.y, width: half.x * 2, height: half.y * 2))
                }
                if filled {
                    ctx.fill(p, with: .color(color))
                } else {
                    ctx.fill(p, with: .color(.white))
                    ctx.stroke(p, with: .color(color), lineWidth: 1.2)
                }
            case let .polyline(pts):
                var p = Path()
                p.addLines(pts.map { CGPoint(x: $0.x, y: $0.y) })
                ctx.stroke(p, with: .color(color), lineWidth: 1.2)
            }
        }
    }

    /// Ảnh cho mục menu (menu hệ thống không vẽ được view tuỳ ý).
    @MainActor
    static func image(_ end: ConnectorMarker, start: ConnectorMarker = .none, dashed: Bool = false, flipped: Bool = false) -> CGImage? {
        let renderer = ImageRenderer(content: Canvas { ctx, size in
            draw(in: &ctx, size: size, end: end, start: start, dashed: dashed, flipped: flipped, color: .black)
        }.frame(width: 40, height: 16))
        renderer.scale = 2
        return renderer.cgImage
    }
}

extension Image {
    /// Ảnh mẫu (template) từ CGImage: menu tự tô theo màu chữ hệ thống.
    init(nsOrUI image: CGImage?) {
        if let image {
            self = Image(decorative: image, scale: 2).renderingMode(.template)
        } else {
            self = Image(systemName: "line.diagonal")
        }
    }
}

// MARK: Ô màu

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
                if title.isEmpty {
                    // Ô màu chữ: chữ A gạch màu bên dưới.
                    VStack(spacing: 1) {
                        Text("A").font(.system(size: 13, weight: .semibold))
                        Capsule().fill(color.map(Color.init(hex:)) ?? .primary).frame(width: 14, height: 3)
                    }
                } else {
                    Circle()
                        .fill(color.map(Color.init(hex:)) ?? .clear)
                        .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 0.5))
                        .overlay { if color == nil { Image(systemName: "slash.circle").font(.caption2).foregroundStyle(.secondary) } }
                        .frame(width: 16, height: 16)
                    Text(title).font(.callout)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ColorPalette(current: color, palette: palette) { onPick($0); open = false }
                .padding(Spacing.m)
        }
        .help(title.isEmpty ? "Màu" : title)
    }
}

/// Bảng màu: hàng màu gợi ý + bộ chọn màu bất kỳ của hệ thống.
struct ColorPalette: View {
    let current: UInt32?
    let palette: [UInt32]
    let onPick: (UInt32) -> Void
    @State private var custom: Color = .blue

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 6), count: 8), spacing: 6) {
                ForEach(Array(Set(palette + Palette.fills + Palette.strokes)).sorted(), id: \.self) { c in
                    Button { onPick(c) } label: {
                        Circle()
                            .fill(Color(hex: c))
                            .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.5))
                            .overlay(Circle().stroke(Color(hex: Palette.accent), lineWidth: current == c ? 2 : 0).padding(-3))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(String(format: "#%06X", c))
                }
            }
            ColorPicker("Màu khác…", selection: Binding(get: { custom }, set: { c in
                custom = c
                if let hex = c.hex { onPick(hex) }
            }), supportsOpacity: false)
            .font(.callout)
        }
        .frame(width: 236)
    }
}

extension Color {
    /// Mã 0xRRGGBB của màu (sRGB).
    var hex: UInt32? {
        guard let cg = self.resolve(in: EnvironmentValues()).cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                                              intent: .defaultIntent, options: nil),
              let c = cg.components, c.count >= 3 else { return nil }
        func v(_ x: CGFloat) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
        return v(c[0]) << 16 | v(c[1]) << 8 | v(c[2])
    }
}

extension View {
    /// Menu gọn trên thanh công cụ: không viền, không mũi tên chỉ báo.
    @ViewBuilder
    func compactMenu() -> some View {
        #if os(macOS)
        self.menuStyle(.borderlessButton).menuIndicator(.hidden)
        #else
        self.menuIndicator(.hidden)
        #endif
    }
}
