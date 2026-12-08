import CanvasUI
import DesignSystem
import DocumentStore
import NodalCore
import SwiftUI

/// Màn hình gốc dùng chung cho macOS, iPadOS, iOS.
public struct RootView: View {
    enum Item: Hashable {
        case canvas
        case renderBenchmark
    }

    @State private var selection: Item? = .canvas
    @State private var document: CanvasDocument?
    @State private var openError: String?
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Thư viện") {
                    Label("Canvas của tôi", systemImage: "point.3.connected.trianglepath.dotted").tag(Item.canvas)
                }
                Section("Phát triển") {
                    Label("Spike S1 · Render", systemImage: "speedometer").tag(Item.renderBenchmark)
                }
            }
            .navigationTitle("Nodal")
        } detail: {
            switch selection {
            case .canvas:
                if let document {
                    CanvasEditorView(document: document)
                } else if let openError {
                    ContentUnavailableView("Không mở được canvas", systemImage: "exclamationmark.triangle",
                                           description: Text(openError))
                } else {
                    ProgressView()
                }
            case .renderBenchmark:
                CanvasView(canvasID: CanvasID())
            case nil:
                ContentUnavailableView("Chọn một canvas", systemImage: "square.on.square.dashed")
            }
        }
        .task {
            do { document = try Library.openDefaultCanvas() } catch { openError = "\(error)" }
        }
        .onChange(of: scenePhase) { _, phase in
            // Vào nền: ghi snapshot để lần mở sau nhanh và không mất dữ liệu.
            guard phase != .active, let document else { return }
            Task { try? await document.writeSnapshot() }
        }
    }
}
