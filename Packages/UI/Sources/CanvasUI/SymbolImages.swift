import CoreGraphics
import RenderEngine
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Raster SF Symbol cho biểu tượng trong khối (mạng, đám mây, BPMN…), cấp cho RenderEngine.
enum SymbolImages {
    static func install() {
        guard SymbolRaster.provider == nil else { return }
        SymbolRaster.provider = { name, pointSize in
            #if canImport(AppKit)
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular))?
                .cgImage(forProposedRect: nil, context: nil, hints: nil)
            #else
            UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize))?
                .withTintColor(.white).cgImage
            #endif
        }
    }
}
