import CoreGraphics
import CoreText
import Foundation
import Metal

/// Atlas glyph một kênh (R8). Core Text tách glyph và đặt vị trí (đúng dấu tiếng Việt,
/// font dự phòng), sau đó mỗi glyph được raster một lần ở `rasterSize`.
///
/// TODO(S1): chuyển sang MSDF để chữ nét ở mọi mức zoom (TDD §4.3). Bản bitmap này
/// đủ để đo hiệu năng; phóng to > 200% chữ sẽ hơi mờ.
@MainActor
final class GlyphAtlas {
    struct Entry {
        var uvMin: SIMD2<Float>
        var uvMax: SIMD2<Float>
        /// Kích thước bitmap, đơn vị pixel raster.
        var size: SIMD2<Float>
        /// Từ vị trí bút tới góc dưới-trái bitmap (pixel raster, y hướng lên như Core Text).
        var bearing: SIMD2<Float>
    }

    struct PlacedGlyph {
        var entry: Entry
        var pen: CGPoint
    }

    struct Line {
        var glyphs: [PlacedGlyph]
        var width: CGFloat
        var ascent: CGFloat
        var descent: CGFloat
    }

    private struct Key: Hashable {
        var font: String
        var glyph: CGGlyph
    }

    let texture: any MTLTexture
    let rasterSize: CGFloat = 32
    private let dimension = 2048
    private let padding = 2
    private let baseFont: CTFont
    private var cache: [Key: Entry?] = [:]
    /// Dòng đã xếp, theo nội dung. Nhãn không đổi giữa các lần dựng scene không phải gọi lại Core Text.
    private var lines: [String: Line] = [:]
    private static let lineCacheLimit = 50_000
    private var shelfX = 0, shelfY = 0, shelfHeight = 0
    private(set) var isFull = false

    init?(device: any MTLDevice) {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: dimension, height: dimension, mipmapped: false)
        desc.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        self.texture = texture
        baseFont = CTFontCreateUIFontForLanguage(.system, rasterSize, "vi" as CFString)
            ?? CTFontCreateWithName("Helvetica" as CFString, rasterSize, nil)
    }

    func layout(_ text: String) -> Line {
        if let cached = lines[text] { return cached }
        let line = shape(text)
        if lines.count >= Self.lineCacheLimit { lines.removeAll(keepingCapacity: true) }
        lines[text] = line
        return line
    }

    private func shape(_ text: String) -> Line {
        let attributed = NSAttributedString(
            string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): baseFont])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        var placed: [PlacedGlyph] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName] as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for i in 0 ..< count {
                if let entry = entry(for: glyphs[i], font: font) {
                    placed.append(PlacedGlyph(entry: entry, pen: positions[i]))
                }
            }
        }
        return Line(glyphs: placed, width: width, ascent: ascent, descent: descent)
    }

    private func entry(for glyph: CGGlyph, font: CTFont) -> Entry? {
        let key = Key(font: CTFontCopyPostScriptName(font) as String, glyph: glyph)
        if let cached = cache[key] { return cached }
        let made = rasterize(glyph, font: font)
        cache[key] = made
        return made
    }

    private func rasterize(_ glyph: CGGlyph, font: CTFont) -> Entry? {
        var g = glyph
        var bounds = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &g, &bounds, 1)
        guard bounds.width > 0, bounds.height > 0 else { return nil } // khoảng trắng

        let w = Int(bounds.width.rounded(.up)) + 2 * padding
        let h = Int(bounds.height.rounded(.up)) + 2 * padding
        if shelfX + w > dimension { shelfX = 0; shelfY += shelfHeight; shelfHeight = 0 }
        guard shelfY + h <= dimension else { isFull = true; return nil }

        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = ctx.data else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.setShouldSmoothFonts(false)
        var origin = CGPoint(x: CGFloat(padding) - bounds.minX, y: CGFloat(padding) - bounds.minY)
        CTFontDrawGlyphs(font, &g, &origin, 1, ctx)

        // Hàng đầu tiên trong bộ nhớ CGContext là mép trên ảnh → v = 0 là mép trên.
        texture.replace(region: MTLRegionMake2D(shelfX, shelfY, w, h), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: ctx.bytesPerRow)

        let dim = Float(dimension)
        let entry = Entry(
            uvMin: SIMD2(Float(shelfX), Float(shelfY)) / dim,
            uvMax: SIMD2(Float(shelfX + w), Float(shelfY + h)) / dim,
            size: SIMD2(Float(w), Float(h)),
            bearing: SIMD2(Float(bounds.minX) - Float(padding), Float(bounds.minY) - Float(padding)))
        shelfX += w
        shelfHeight = max(shelfHeight, h)
        return entry
    }
}
