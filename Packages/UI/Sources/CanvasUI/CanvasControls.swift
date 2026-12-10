import DesignSystem
import NodalCore
import NodalCRDT
import RenderEngine
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Hình thu nhỏ của một khối, vẽ bằng cùng SceneBuilder như trên canvas (màu, trang trí, biểu tượng).
struct StencilPreview: View {
    let stencil: Stencil
    var width: CGFloat = 52
    var height: CGFloat = 40

    var body: some View {
        Group {
            if stencil == .text {
                Text("Aa").font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(hex: Palette.ink))
            } else if let image = StencilThumbnails.image(for: stencil) {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: width - 4, maxHeight: height - 4)
            }
        }
        .frame(width: width, height: height)
    }
}

/// Ảnh thu nhỏ của khối (raster một lần, giữ lại).
@MainActor
enum StencilThumbnails {
    private static var cache: [Stencil: CGImage] = [:]

    static func image(for stencil: Stencil) -> CGImage? {
        if let hit = cache[stencil] { return hit }
        let canvas = CanvasID()
        var state = CanvasState(canvas: canvas)
        var b = OperationBuilder(canvas: canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        let id = ObjectID()
        // Biểu tượng nhỏ hơn để vừa ô; bảng giữ tỉ lệ thật.
        let size = stencil.size
        b.create(id, stencil.kind)
        b.set(id, .frame, .doubles([0, 0, size.width, size.height]))
        let showsTitle = [.fragment, .lifeline, .umlState, .umlInterface, .umlEnum, .umlAbstract].contains(stencil)
        b.set(id, .title, .string(showsTitle ? stencil.defaultTitle : ""))
        if let body = stencil.defaultBody, let op = TextCRDT().makeInsert(body, at: 0, replica: b.replica, nextSeq: 0) {
            b.text(id, .body, op)
        }
        state.apply(b.operations)
        var scene = SceneBuilder()
        scene.rebuild(state, selection: [])
        let longest = max(size.width, size.height + (stencil.isNetworkIcon ? 0 : 0))
        let scale = 2 * 48 / max(longest, 1)
        guard let image = DisplayListExport.image(scene.list, scale: scale, background: nil, margin: 4) else { return nil }
        cache[stencil] = image
        return image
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
