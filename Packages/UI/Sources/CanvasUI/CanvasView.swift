import DesignSystem
import Geometry
import NodalCore
import RenderEngine
import SwiftUI

/// Vùng vẽ canvas. Sẽ bọc MTKView (AppKit/UIKit) + PKCanvasView cho Pencil.
public struct CanvasView: View {
    public let canvasID: CanvasID

    public init(canvasID: CanvasID) {
        self.canvasID = canvasID
    }

    public var body: some View {
        ZStack {
            Color.canvasBackground
            Text("Canvas \(canvasID.description.prefix(8))")
                .foregroundStyle(.secondary)
        }
    }
}

// TODO(S1): NSViewRepresentable / UIViewRepresentable bọc MTKView, tool, gesture,
// selection, snapping, PKCanvasView overlay.
