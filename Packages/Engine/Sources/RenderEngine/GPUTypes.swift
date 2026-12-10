/// Bản sao phía Swift của struct trong Shaders.swift. Layout phải khớp từng byte;
/// RenderEngineTests kiểm tra stride.

struct GPUUniforms {
    var viewSize: SIMD2<Float>
    var zoom: Float
    var minStroke: Float
}

struct GPUGridUniforms {
    var viewSize: SIMD2<Float>
    var zoom: Float
    var spacing: Float
    var offset: SIMD2<Float>
    var pad: SIMD2<Float> = .zero
    var color: SIMD4<Float>
}

struct GPUShape {
    var center: SIMD2<Float>
    var halfSize: SIMD2<Float>
    var fill: SIMD4<Float>
    var stroke: SIMD4<Float>
    var cornerRadius: Float
    var strokeWidth: Float
    var kind: UInt32
    var rotation: Float
}

struct GPUSegment {
    var a: SIMD2<Float>
    var b: SIMD2<Float>
    var color: SIMD4<Float>
    var halfWidth: Float
    /// Nét đứt: độ dài vạch, khoảng hở, quãng đường đã đi tới đầu đoạn (0 = nét liền).
    var dash: Float = 0, gap: Float = 0, offset: Float = 0
}

struct GPUGlyph {
    var origin: SIMD2<Float>
    var size: SIMD2<Float>
    var uvMin: SIMD2<Float>
    var uvMax: SIMD2<Float>
    var color: SIMD4<Float>
}
