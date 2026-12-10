/// Mã Metal được biên dịch lúc chạy (`makeLibrary(source:)`) vì `swift build` không biên dịch
/// file .metal trong package. TODO: chuyển sang .metal + metallib dựng sẵn khi chốt pipeline.
enum ShaderSource {
    static let metal = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float2 viewSize; float zoom; float minStroke; };
    struct ShapeInstance {
        float2 center; float2 halfSize; float4 fill; float4 stroke;
        float cornerRadius; float strokeWidth; uint kind; float rotation;
    };
    struct SegmentInstance { float2 a; float2 b; float4 color; float halfWidth; float dash; float gap; float offset; };
    struct GlyphInstance { float2 origin; float2 size; float2 uvMin; float2 uvMax; float4 color; };
    struct GridUniforms { float2 viewSize; float zoom; float spacing; float2 offset; float2 pad; float4 color; };

    // Toạ độ đã tương đối với camera (Float), y hướng xuống.
    static float4 toClip(float2 rel, constant Uniforms& u) {
        float2 v = rel * u.zoom + u.viewSize * 0.5;
        return float4(v.x / u.viewSize.x * 2.0 - 1.0, 1.0 - v.y / u.viewSize.y * 2.0, 0.0, 1.0);
    }

    constant float2 kCorners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };

    static float4 premul(float4 c) { return float4(c.rgb * c.a, c.a); }
    static float coverage(float d) {
        float aa = max(fwidth(d), 1e-4);
        return 1.0 - smoothstep(-0.5 * aa, 0.5 * aa, d);
    }

    // ---- Signed distance (Inigo Quilez) ----
    static float sdRoundBox(float2 p, float2 b, float r) {
        r = min(r, min(b.x, b.y));
        float2 q = abs(p) - b + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }
    static float sdEllipse(float2 p, float2 ab) {
        float k0 = length(p / ab);
        float k1 = length(p / (ab * ab));
        return k0 < 1e-5 ? -min(ab.x, ab.y) : k0 * (k0 - 1.0) / k1;
    }
    static float ndot(float2 a, float2 b) { return a.x * b.x - a.y * b.y; }
    static float sdRhombus(float2 p, float2 b) {
        p = abs(p);
        float h = clamp(ndot(b - 2.0 * p, b) / dot(b, b), -1.0, 1.0);
        float d = length(p - 0.5 * b * float2(1.0 - h, 1.0 + h));
        return d * sign(p.x * b.y + p.y * b.x - b.x * b.y);
    }
    static float sdTriangleIsosceles(float2 p, float2 q) {
        p.x = abs(p.x);
        float2 a = p - q * clamp(dot(p, q) / dot(q, q), 0.0, 1.0);
        float2 b = p - q * float2(clamp(p.x / q.x, 0.0, 1.0), 1.0);
        float s = -sign(q.y);
        float2 d = min(float2(dot(a, a), s * (p.x * q.y - p.y * q.x)),
                       float2(dot(b, b), s * (p.y - q.y)));
        return -sqrt(d.x) * sign(d.y);
    }

    // Hình bình hành, cạnh trên lệch phải (y hướng xuống). wi: nửa chiều rộng cạnh, sk: độ lệch.
    static float sdParallelogram(float2 p, float wi, float he, float sk) {
        p.x = -p.x;
        float2 e = float2(sk, he);
        p = (p.y < 0.0) ? -p : p;
        float2 w = p - e; w.x -= clamp(w.x, -wi, wi);
        float2 d = float2(dot(w, w), -w.y);
        float s = p.x * e.y - p.y * e.x;
        p = (s < 0.0) ? -p : p;
        float2 v = p - float2(wi, 0.0); v -= e * clamp(dot(v, e) / dot(e, e), -1.0, 1.0);
        d = min(d, float2(dot(v, v), wi * he - abs(s)));
        return sqrt(d.x) * sign(-d.y);
    }

    static float sdShape(uint kind, float2 p, float2 b, float r) {
        switch (kind) {
            case 0: return sdRoundBox(p, b, r);
            case 1: return sdEllipse(p, b);
            case 2: return sdRhombus(p, b);
            case 4: {
                float sk = min(b.y * 0.5, b.x * 0.3);
                return sdParallelogram(p, b.x - sk, b.y, sk);
            }
            default: return sdTriangleIsosceles(float2(p.x, p.y + b.y), float2(b.x, 2.0 * b.y));
        }
    }

    // ---- Lưới chấm nền: một quad phủ màn hình ----
    struct GridOut { float4 position [[position]]; float2 world; };

    vertex GridOut gridVertex(uint vid [[vertex_id]], constant GridUniforms& g [[buffer(0)]]) {
        float2 c = kCorners[vid];
        GridOut o;
        o.position = float4(c.x, -c.y, 0.0, 1.0);
        o.world = c * g.viewSize * 0.5 / g.zoom + g.offset;
        return o;
    }

    fragment float4 gridFragment(GridOut in [[stage_in]], constant GridUniforms& g [[buffer(0)]]) {
        // Chấm nhỏ mỗi `spacing`, chấm đậm mỗi 5 ô; chấm nhỏ mờ dần khi thu nhỏ.
        float minorPx = g.spacing * g.zoom;
        float2 cell = (fract(in.world / g.spacing + 0.5) - 0.5) * minorPx;
        float2 major = (fract(in.world / (g.spacing * 5.0) + 0.5) - 0.5) * minorPx * 5.0;
        float minorA = smoothstep(6.0, 14.0, minorPx) * (1.0 - smoothstep(0.6, 1.6, length(cell)));
        float majorA = smoothstep(2.0, 5.0, minorPx) * (1.0 - smoothstep(0.9, 1.9, length(major)));
        float a = max(minorA * 0.55, majorA) * g.color.a;
        if (a < 0.002) discard_fragment();
        return float4(g.color.rgb * a, a);
    }

    // ---- Shape: instancing + SDF, một draw call cho mọi loại ----
    struct ShapeOut {
        float4 position [[position]];
        float2 local;
        float2 halfSize [[flat]];
        float4 fill [[flat]];
        float4 stroke [[flat]];
        float radius [[flat]];
        float strokeWidth [[flat]];
        uint kind [[flat]];
    };

    vertex ShapeOut shapeVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                const device ShapeInstance* items [[buffer(0)]],
                                constant Uniforms& u [[buffer(1)]]) {
        ShapeInstance s = items[iid];
        float pad = s.strokeWidth * 0.5 + 1.5 / u.zoom + ((s.kind & 0x100u) ? 14.0 : 0.0);
        float2 local = kCorners[vid] * (s.halfSize + pad);
        float c = cos(s.rotation), sn = sin(s.rotation);
        float2 world = s.center + float2(local.x * c - local.y * sn, local.x * sn + local.y * c);
        ShapeOut o;
        o.position = toClip(world, u);
        o.local = local; o.halfSize = s.halfSize; o.fill = s.fill; o.stroke = s.stroke;
        o.radius = s.cornerRadius; o.strokeWidth = s.strokeWidth; o.kind = s.kind;
        return o;
    }

    fragment float4 shapeFragment(ShapeOut in [[stage_in]]) {
        float2 p = in.local;
        uint kind = in.kind & 0xFFu;
        float d = sdShape(kind, p, in.halfSize, in.radius);
        float4 f = premul(in.fill) * coverage(d);
        float hw = in.strokeWidth * 0.5;
        float4 s = hw > 0.0 ? premul(in.stroke) * coverage(abs(d) - hw) : float4(0.0);
        float4 o = s + f * (1.0 - s.a);
        if (in.kind & 0x100u) {
            // Bóng mềm: lệch xuống 3, nhoè ±8 (đơn vị thế giới).
            float ds = sdShape(kind, p - float2(0.0, 3.0), in.halfSize, in.radius);
            float sa = 0.13 * max(in.fill.a, in.stroke.a) * (1.0 - smoothstep(-8.0, 8.0, ds));
            float4 sh = float4(0.05, 0.08, 0.2, 1.0) * sa;
            o = o + sh * (1.0 - o.a);
        }
        if (o.a < 0.002) discard_fragment();
        return o;
    }

    // ---- Connector: mỗi đoạn là một capsule ----
    struct SegmentOut {
        float4 position [[position]];
        float2 p;
        float2 a [[flat]];
        float2 b [[flat]];
        float halfWidth [[flat]];
        float4 color [[flat]];
        float dash [[flat]];
        float gap [[flat]];
        float offset [[flat]];
    };

    vertex SegmentOut segmentVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                    const device SegmentInstance* items [[buffer(0)]],
                                    constant Uniforms& u [[buffer(1)]]) {
        SegmentInstance s = items[iid];
        float hw = max(s.halfWidth, 0.5 * u.minStroke / u.zoom);
        float pad = hw + 1.5 / u.zoom;
        float2 dir = s.b - s.a;
        float len = length(dir);
        dir = len > 1e-6 ? dir / len : float2(1.0, 0.0);
        float2 n = float2(-dir.y, dir.x);
        float2 c = kCorners[vid];
        float2 world = (c.x < 0.0 ? s.a - dir * pad : s.b + dir * pad) + n * (c.y * pad);
        SegmentOut o;
        o.position = toClip(world, u);
        o.p = world; o.a = s.a; o.b = s.b; o.halfWidth = hw; o.color = s.color;
        o.dash = s.dash; o.gap = s.gap; o.offset = s.offset;
        return o;
    }

    fragment float4 segmentFragment(SegmentOut in [[stage_in]]) {
        float2 pa = in.p - in.a, ba = in.b - in.a;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8), 0.0, 1.0);
        float d = length(pa - ba * h) - in.halfWidth;
        if (in.dash > 0.0) {
            // Vạch dạng capsule: khoảng cách tới vạch gần nhất trên trục đoạn thẳng.
            float period = in.dash + in.gap;
            float along = h * length(ba) + in.offset;
            float m = fmod(along, period);
            float outside = max(m - in.dash, 0.0) > 0.0 ? min(m - in.dash, period - m) : 0.0;
            d = length(float2(length(pa - ba * h), outside)) - in.halfWidth;
        }
        float4 o = premul(in.color) * coverage(d);
        if (o.a < 0.002) discard_fragment();
        return o;
    }

    // ---- Text: quad glyph lấy mẫu từ atlas ----
    struct GlyphOut {
        float4 position [[position]];
        float2 uv;
        float4 color [[flat]];
    };

    vertex GlyphOut glyphVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                const device GlyphInstance* items [[buffer(0)]],
                                constant Uniforms& u [[buffer(1)]]) {
        GlyphInstance g = items[iid];
        float2 t = (kCorners[vid] + 1.0) * 0.5;
        GlyphOut o;
        o.position = toClip(g.origin + t * g.size, u);
        o.uv = mix(g.uvMin, g.uvMax, t);
        o.color = g.color;
        return o;
    }

    fragment float4 glyphFragment(GlyphOut in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float a = atlas.sample(s, in.uv).r * in.color.a;
        if (a < 0.002) discard_fragment();
        return float4(in.color.rgb * a, a);
    }
    """#
}
