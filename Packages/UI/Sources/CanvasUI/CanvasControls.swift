import DesignSystem
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Hình bình hành cho ô xem trước khối "Dữ liệu".
private struct Parallelogram: Shape {
    func path(in r: CGRect) -> Path {
        let sk = min(r.height * 0.5, r.width * 0.3)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + sk, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - sk, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct Diamond: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// Hình thu nhỏ của một khối, cùng màu với khi vẽ trên canvas.
struct StencilPreview: View {
    let stencil: Stencil

    var body: some View {
        let style = NodeStyle.of(stencil.kind)
        let fill = style.fill.map(Color.init(hex:)) ?? .clear
        let stroke = Color(red: Double(style.stroke.r), green: Double(style.stroke.g), blue: Double(style.stroke.b))
            .opacity(Double(style.stroke.a))
        let line = max(style.strokeWidth * 0.75, 0)
        Group {
            switch stencil {
            case .rectangle:
                Rectangle().fill(fill).stroke(stroke, lineWidth: line).frame(width: 40, height: 26)
            case .container:
                RoundedRectangle(cornerRadius: 6).fill(fill).stroke(stroke, lineWidth: line).frame(width: 44, height: 32)
                    .overlay(alignment: .topLeading) {
                        Capsule().fill(Color(hex: Palette.ink).opacity(0.5)).frame(width: 14, height: 2.5).padding(5)
                    }
            case .process:
                RoundedRectangle(cornerRadius: 5).fill(fill).stroke(stroke, lineWidth: line).frame(width: 40, height: 24)
            case .decision:
                Diamond().fill(fill).stroke(stroke, lineWidth: line).frame(width: 40, height: 28)
            case .terminator:
                Capsule().fill(fill).stroke(stroke, lineWidth: line).frame(width: 42, height: 20)
            case .data:
                Parallelogram().fill(fill).stroke(stroke, lineWidth: line).frame(width: 42, height: 24)
            case .ellipse:
                Ellipse().fill(fill).stroke(stroke, lineWidth: line).frame(width: 40, height: 26)
            case .note:
                RoundedRectangle(cornerRadius: 2).fill(fill).stroke(stroke, lineWidth: line).frame(width: 30, height: 28)
            case .text:
                Text("Aa").font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(hex: Palette.ink))
            case .umlClass, .entity:
                VStack(spacing: 0) {
                    Rectangle().fill(Color(hex: style.table?.header ?? Palette.indigo)).frame(height: 8)
                    VStack(alignment: .leading, spacing: 2.5) {
                        ForEach(0 ..< 3, id: \.self) { _ in Capsule().fill(Color(hex: Palette.ink).opacity(0.35)).frame(width: 22, height: 2) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 5)
                }
                .frame(width: 38, height: 30)
                .background(Color.white)
                .clipShape(.rect(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(stroke, lineWidth: line))
            case .useCase:
                Ellipse().fill(fill).stroke(stroke, lineWidth: line).frame(width: 42, height: 24)
            case .umlPackage:
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Color(hex: 0xEEF4FF)).stroke(stroke, lineWidth: line).frame(width: 14, height: 6)
                    Rectangle().fill(fill).stroke(stroke, lineWidth: line).frame(width: 40, height: 24)
                }
            case .bpmnTask, .umlComponent:
                RoundedRectangle(cornerRadius: 6).fill(fill).stroke(stroke, lineWidth: line).frame(width: 40, height: 26)
                    .overlay(alignment: .topTrailing) {
                        if let icon = style.icon ?? (stencil == .umlComponent ? "shippingbox" : nil) {
                            Image(systemName: icon).font(.system(size: 7)).foregroundStyle(Color(hex: Palette.indigo)).padding(3)
                        }
                    }
            case .bpmnStart, .bpmnIntermediate, .bpmnEnd:
                Circle().fill(fill).stroke(stroke, lineWidth: line).frame(width: 24, height: 24)
            case .bpmnExclusive, .bpmnParallel:
                Diamond().fill(fill).stroke(stroke, lineWidth: line).frame(width: 28, height: 28)
                    .overlay { Image(systemName: style.icon ?? "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(hex: style.iconColor)) }
            case .umlActor, .bpmnData:
                Image(systemName: style.icon ?? "questionmark").font(.system(size: 22)).foregroundStyle(Color(hex: style.iconColor))
            default:
                RoundedRectangle(cornerRadius: 8).fill(fill).stroke(stroke, lineWidth: line).frame(width: 32, height: 32)
                    .overlay { Image(systemName: style.icon ?? "questionmark").font(.system(size: 15)).foregroundStyle(Color(hex: style.iconColor)) }
            }
        }
        .shadow(color: Color(hex: 0x0D1433).opacity(stencil == .text ? 0 : 0.12), radius: 3, y: 1.5)
        .frame(width: 52, height: 40)
    }
}

/// Thanh zoom góc dưới phải: − % + và vừa khít.
struct ZoomControl: View {
    let session: CanvasSession
    let onFit: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button("Thu nhỏ", systemImage: "minus") { session.zoomStep(1 / 1.25) }
            Text("\(session.zoomPercent)%")
                .font(.caption.monospacedDigit().weight(.medium))
                .frame(minWidth: 44)
                .contentTransition(.numericText())
                .animation(.snappy, value: session.zoomPercent)
            Button("Phóng to", systemImage: "plus") { session.zoomStep(1.25) }
            Divider().frame(height: 16)
            Button("Vừa khít", systemImage: "arrow.up.left.and.down.right.magnifyingglass", action: onFit)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Hàng màu nền chọn nhanh, lấy từ bảng màu của icon.
struct FillSwatches: View {
    let current: UInt32?
    let onPick: (UInt32) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Palette.fills, id: \.self) { fill in
                Button { onPick(fill) } label: {
                    Circle()
                        .fill(Color(hex: fill))
                        .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.5))
                        .overlay(Circle().stroke(Color(hex: Palette.accent), lineWidth: current == fill ? 2 : 0).padding(-3))
                        .frame(width: 18, height: 18)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help(String(format: "#%06X", fill))
            }
        }
        .animation(.snappy(duration: 0.2), value: current)
    }
}
