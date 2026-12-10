import DesignSystem
import SwiftUI

/// Thẻ một mẫu: ảnh xem trước, tên, mô tả. Rê chuột thì nổi lên.
struct TemplateCard: View {
    let template: CanvasTemplate
    var compact = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: compact ? 6 : 10) {
                preview
                    .frame(height: compact ? 84 : 132)
                    .frame(maxWidth: .infinity)
                    .background(Color(red: 0.973, green: 0.976, blue: 0.988))
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(hovering ? AnyShapeStyle(brandGradient) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                lineWidth: hovering ? 2 : 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.title).font(compact ? .callout.weight(.semibold) : .headline)
                    if !compact {
                        Text(template.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            .padding(compact ? 8 : 10)
            .background(RoundedRectangle(cornerRadius: 16).fill(.background.opacity(hovering ? 1 : 0.6)))
            .shadow(color: Color(hex: Palette.indigo).opacity(hovering ? 0.16 : 0), radius: 14, y: 6)
            .scaleEffect(hovering ? 1.02 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { hovering = h } }
    }

    private var brandGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: Palette.sky), Color(hex: Palette.indigo)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    @ViewBuilder
    private var preview: some View {
        if let image = TemplateThumbnails.image(for: template) {
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(compact ? 6 : 10)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(brandGradient).frame(width: 44, height: 44)
                    .shadow(color: Color(hex: Palette.indigo).opacity(0.35), radius: 6, y: 3)
                Image(systemName: template.symbol).font(.title3.weight(.bold)).foregroundStyle(.white)
            }
        }
    }
}

/// Bộ sưu tập mẫu khi tạo canvas mới.
public struct TemplateGallery: View {
    let onPick: (CanvasTemplate) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    public init(onPick: @escaping (CanvasTemplate) -> Void) { self.onPick = onPick }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tạo canvas mới").font(.title2.weight(.bold))
                    Text("Chọn một mẫu để bắt đầu nhanh, hoặc canvas trống.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Đóng", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
            }
            TextField("Tìm mẫu: UML, tuần tự, Observer, MVC, triển khai…", text: $query)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    ForEach(CanvasTemplate.categories, id: \.self) { category in
                        let items = CanvasTemplate.all.filter { $0.category == category && $0.matches(query) }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: Spacing.s) {
                                Text(category).font(.headline)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Spacing.m)], spacing: Spacing.m) {
                                    ForEach(items) { t in
                                        TemplateCard(template: t) {
                                            onPick(t)
                                            dismiss()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(4)
            }
        }
        .padding(Spacing.l)
        .frame(minWidth: 680, idealWidth: 760, minHeight: 520, idealHeight: 600)
    }
}

/// Khi canvas trống: gợi ý mẫu ngay trên canvas.
struct EmptyCanvasStarter: View {
    let onPick: (CanvasTemplate) -> Void

    var body: some View {
        VStack(spacing: Spacing.m) {
            VStack(spacing: 4) {
                Text("Canvas đang trống").font(.title3.weight(.semibold))
                Text("Chọn công cụ ở thanh bên trái để vẽ, hoặc bắt đầu từ một mẫu.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: Spacing.s) {
                ForEach([CanvasTemplate.Kind.umlClass, .sequence, .crc, .flowchart].map(CanvasTemplate.init(kind:))) { t in
                    TemplateCard(template: t, compact: true) { onPick(t) }.frame(width: 150)
                }
            }
        }
        .padding(Spacing.l)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .transition(.scale(scale: 0.96).combined(with: .opacity))
    }
}
