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
/// Nguồn ảnh SF Symbol cho biểu tượng trong khối. Tầng UI gán lúc khởi động (AppKit/UIKit),
/// vì Engine không phụ thuộc framework UI. Chưa gán: khối vẫn vẽ, chỉ thiếu biểu tượng.
public enum SymbolRaster {
    /// (tên symbol, cỡ pt) → ảnh có kênh alpha.
    nonisolated(unsafe) public static var provider: (@Sendable (String, Double) -> CGImage?)?
}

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
    private let boldFont: CTFont
    private let italicFont: CTFont
    private let boldItalicFont: CTFont
    /// Ô đặc trong atlas để vẽ hình chữ nhật đặc bằng pipeline chữ (gạch chân).
    private(set) var solid: Entry?
    private var icons: [String: Entry?] = [:]
    /// Cạnh ảnh biểu tượng (SF Symbols) trong atlas, pixel.
    static let iconRaster = 64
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
        boldFont = CTFontCreateCopyWithSymbolicTraits(baseFont, rasterSize, nil, .traitBold, .traitBold) ?? baseFont
        italicFont = Self.italic(baseFont, size: rasterSize)
        boldItalicFont = Self.italic(boldFont, size: rasterSize)
        if let region = allocate(8, 8) {
            let bytes = [UInt8](repeating: 255, count: 64)
            texture.replace(region: MTLRegionMake2D(region.x, region.y, 8, 8), mipmapLevel: 0, withBytes: bytes, bytesPerRow: 8)
            let dim = Float(dimension)
            // Lấy mẫu phần giữa để bộ lọc tuyến tính không lẫn pixel bên ngoài.
            solid = Entry(uvMin: SIMD2(Float(region.x + 3), Float(region.y + 3)) / dim,
                          uvMax: SIMD2(Float(region.x + 5), Float(region.y + 5)) / dim, size: SIMD2(8, 8), bearing: .zero)
        }
    }

    /// Bản nghiêng: dùng nét nghiêng của font nếu có, không thì nghiêng bằng ma trận (12°).
    private static func italic(_ font: CTFont, size: CGFloat) -> CTFont {
        if let f = CTFontCreateCopyWithSymbolicTraits(font, size, nil, .traitItalic, .traitItalic) { return f }
        var shear = CGAffineTransform(a: 1, b: 0, c: 0.21, d: 1, tx: 0, ty: 0)
        return CTFontCreateCopyWithAttributes(font, size, &shear, nil)
    }

    func layout(_ text: String, bold: Bool = false, italic: Bool = false) -> Line {
        let key = (bold ? "\u{1}" : "") + (italic ? "\u{2}" : "") + text
        if let cached = lines[key] { return cached }
        let font = switch (bold, italic) {
        case (false, false): baseFont
        case (true, false): boldFont
        case (false, true): italicFont
        case (true, true): boldItalicFont
        }
        let line = shape(text, font: font)
        if lines.count >= Self.lineCacheLimit { lines.removeAll(keepingCapacity: true) }
        lines[key] = line
        return line
    }

    /// Ảnh SF Symbol (độ phủ, tô màu khi vẽ) trong atlas; nil nếu không có tên đó.
    func icon(_ name: String) -> Entry? {
        if let cached = icons[name] { return cached }
        let made = rasterizeIcon(name)
        icons[name] = made
        return made
    }

    private func rasterizeIcon(_ name: String) -> Entry? {
        let side = Self.iconRaster
        // Tầng UI cung cấp ảnh SF Symbol (Engine không dùng AppKit/UIKit).
        guard let image = SymbolRaster.provider?(name, Double(side) * 0.7) else { return nil }
        guard let region = allocate(side + 2 * padding, side + 2 * padding),
              let rgba = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let src = rgba.data
        else { return nil }
        // Giữ tỉ lệ, căn giữa ô vuông.
        let scale = min(Double(side) / Double(image.width), Double(side) / Double(image.height))
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        rgba.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        let full = side + 2 * padding
        var alpha = [UInt8](repeating: 0, count: full * full)
        let bytes = src.bindMemory(to: UInt8.self, capacity: side * side * 4)
        for y in 0 ..< side { for x in 0 ..< side { alpha[(y + padding) * full + x + padding] = bytes[(y * side + x) * 4 + 3] } }
        texture.replace(region: MTLRegionMake2D(region.x, region.y, full, full), mipmapLevel: 0,
                        withBytes: alpha, bytesPerRow: full)
        let dim = Float(dimension)
        return Entry(uvMin: SIMD2(Float(region.x), Float(region.y)) / dim,
                     uvMax: SIMD2(Float(region.x + full), Float(region.y + full)) / dim,
                     size: SIMD2(Float(full), Float(full)), bearing: .zero)
    }

    /// Chỗ trống w×h trên kệ hiện tại của atlas.
    private func allocate(_ w: Int, _ h: Int) -> (x: Int, y: Int)? {
        if shelfX + w > dimension { shelfX = 0; shelfY += shelfHeight; shelfHeight = 0 }
        guard shelfY + h <= dimension else { isFull = true; return nil }
        defer { shelfX += w; shelfHeight = max(shelfHeight, h) }
        return (shelfX, shelfY)
    }

    private func shape(_ text: String, font baseFont: CTFont) -> Line {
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
        guard let region = allocate(w, h) else { return nil }
        let (shelfX, shelfY) = region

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
        return entry
    }
}
