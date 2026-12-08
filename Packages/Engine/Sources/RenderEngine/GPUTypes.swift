/// Bản sao phía Swift của struct trong Shaders.swift. Layout phải khớp từng byte;
/// RenderEngineTests kiểm tra stride.

struct GPUUniforms {
    var viewSize: SIMD2<Float>
    var zoom: Float
    var minStroke: Float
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
    var pad0: Float = 0, pad1: Float = 0, pad2: Float = 0
}

struct GPUGlyph {
    var origin: SIMD2<Float>
    var size: SIMD2<Float>
    var uvMin: SIMD2<Float>
    var uvMax: SIMD2<Float>
    var color: SIMD4<Float>
}
