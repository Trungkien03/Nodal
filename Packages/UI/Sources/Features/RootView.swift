import CanvasUI
import DesignSystem
import NodalCore
import SwiftUI

/// Màn hình gốc dùng chung cho macOS, iPadOS, iOS.
public struct RootView: View {
    @State private var selection: CanvasID?
    private let sample = CanvasID()

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Thư viện") {
                    Label("Canvas mẫu", systemImage: "scribble.variable")
                        .tag(sample)
                }
            }
            .navigationTitle("Nodal")
        } detail: {
            if let selection {
                CanvasView(canvasID: selection)
            } else {
                ContentUnavailableView("Chọn một canvas", systemImage: "square.on.square.dashed")
            }
        }
        .onAppear { selection = selection ?? sample }
    }
}

// TODO: Library, Editor, Inspector, Outline, Review, Settings.
