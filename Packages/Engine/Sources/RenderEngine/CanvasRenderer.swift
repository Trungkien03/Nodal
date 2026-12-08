import Geometry
import Metal
import NodalCore

/// Renderer Metal của canvas. Chỉ vẽ khi có thay đổi (render on demand).
@MainActor
public final class CanvasRenderer {
    public let device: any MTLDevice
    public let commandQueue: any MTLCommandQueue

    public init?(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.commandQueue = queue
    }
}

// TODO(S1): display list (backend Metal + Core Graphics cho xuất file), culling R-tree,
// LOD, instancing SDF, atlas glyph MSDF. Shader .metal thêm sau spike S1.
