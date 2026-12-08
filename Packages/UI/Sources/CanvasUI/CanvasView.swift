import DesignSystem
import NodalCore
import RenderEngine
import SwiftUI

/// Vùng vẽ canvas. Spike S1: hiển thị scene benchmark 5.000 node + 8.000 connector.
public struct CanvasView: View {
    public let canvasID: CanvasID
    @State private var session: CanvasSession?
    @State private var failed = false

    public init(canvasID: CanvasID) {
        self.canvasID = canvasID
    }

    public var body: some View {
        Group {
            if let session {
                MetalCanvasView(session: session)
                    .overlay(alignment: .topTrailing) { RenderStatsHUD(session: session).padding(Spacing.m) }
            } else if failed {
                ContentUnavailableView("Thiết bị không hỗ trợ Metal", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .task(id: canvasID) {
            session = CanvasSession(displayList: BenchmarkScene.make())
            failed = session == nil
        }
    }
}

/// HUD số liệu render của spike S1.
struct RenderStatsHUD: View {
    @Bindable var session: CanvasSession

    var body: some View {
        let s = session.stats
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Toggle("Autopilot (đo fps)", isOn: $session.autopilot)
                .toggleStyle(.switch)
            Divider()
            row("FPS", session.autopilot ? String(format: "%.0f", s.fps) : "theo yêu cầu")
            row("CPU", String(format: "%.2f ms", s.cpuMs))
            row("GPU", String(format: "%.2f ms (p95 %.2f)", s.gpuMs, s.gpuP95Ms))
            row("Zoom", String(format: "%.0f%% · %@", s.zoom * 100, s.lod.rawValue))
            row("Thấy", "\(s.visibleShapes) shape · \(s.visibleSegments) đoạn · \(s.visibleGlyphs) glyph")
        }
        .font(.caption.monospacedDigit())
        .padding(Spacing.s)
        .frame(width: 300)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }
}
