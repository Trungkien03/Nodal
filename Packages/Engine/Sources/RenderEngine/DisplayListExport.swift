import CoreGraphics
import CoreText
import Foundation
import Geometry
import ImageIO
import UniformTypeIdentifiers

/// Backend xuất file của display list: cùng dữ liệu với màn hình Metal nên file xuất khớp
/// với cái người dùng thấy (TDD §4). SVG viết tay; PDF và PNG vẽ bằng Core Graphics.
public enum DisplayListExport {
    public static let padding = 40.0

    // MARK: SVG

    public static func svg(_ list: DisplayList, background: RGBA? = RGBA(hex: 0xF7F7F7)) -> String {
        let box = (list.bounds ?? Rect(x: 0, y: 0, width: 1, height: 1)).insetBy(dx: -padding, dy: -padding)
        var out = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="\(n(box.minX)) \(n(box.minY)) \(n(box.size.width)) \(n(box.size.height))" \
        width="\(n(box.size.width))" height="\(n(box.size.height))">

        """
        if let background {
            out += "<rect x=\"\(n(box.minX))\" y=\"\(n(box.minY))\" width=\"\(n(box.size.width))\" height=\"\(n(box.size.height))\" \(paint("fill", background))/>\n"
        }
        for c in list.connectors where c.points.count >= 2 {
            let points = c.points.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " ")
            out += "<polyline points=\"\(points)\" fill=\"none\" \(paint("stroke", c.color)) stroke-width=\"\(n(c.width))\" stroke-linejoin=\"round\" stroke-linecap=\"round\"/>\n"
            if c.endArrow, let tri = arrowTriangle(c) {
                out += "<polygon points=\"\(tri.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " "))\" \(paint("fill", c.color))/>\n"
            }
        }
        for s in list.shapes {
            let style = "\(paint("fill", s.fill)) \(paint("stroke", s.stroke)) stroke-width=\"\(n(s.strokeWidth))\""
            let f = s.frame
            switch s.kind {
            case .ellipse:
                out += "<ellipse cx=\"\(n(f.midX))\" cy=\"\(n(f.midY))\" rx=\"\(n(f.size.width / 2))\" ry=\"\(n(f.size.height / 2))\" \(style)/>\n"
            case .diamond, .arrow:
                let pts = [Point(f.midX, f.minY), Point(f.maxX, f.midY), Point(f.midX, f.maxY), Point(f.minX, f.midY)]
                out += "<polygon points=\"\(pts.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " "))\" \(style)/>\n"
            case .roundedRect:
                let r = min(s.cornerRadius, f.size.width / 2, f.size.height / 2)
                out += "<rect x=\"\(n(f.minX))\" y=\"\(n(f.minY))\" width=\"\(n(f.size.width))\" height=\"\(n(f.size.height))\" rx=\"\(n(r))\" \(style)/>\n"
            }
            if let label = s.label, !label.isEmpty {
                out += "<text x=\"\(n(f.midX))\" y=\"\(n(f.midY))\" text-anchor=\"middle\" dominant-baseline=\"central\" "
                    + "font-family=\"-apple-system, 'SF Pro Text', 'Helvetica Neue', sans-serif\" font-size=\"\(n(s.fontSize))\" "
                    + "\(paint("fill", s.textColor))>\(escape(label))</text>\n"
            }
        }
        return out + "</svg>\n"
    }

    // MARK: PDF / PNG (Core Graphics)

    public static func pdf(_ list: DisplayList) -> Data {
        let box = (list.bounds ?? Rect(x: 0, y: 0, width: 1, height: 1)).insetBy(dx: -padding, dy: -padding)
        let data = NSMutableData()
        var media = CGRect(x: 0, y: 0, width: box.size.width, height: box.size.height)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &media, nil) else { return Data() }
        ctx.beginPDFPage(nil)
        draw(list, in: ctx, box: box, height: box.size.height, background: RGBA(1, 1, 1))
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    /// PNG ở `scale` (2 = Retina); cạnh dài nhất bị giới hạn `maxPixels` để không tràn bộ nhớ.
    public static func png(_ list: DisplayList, scale: Double = 2, maxPixels: Double = 8192) -> Data? {
        let box = (list.bounds ?? Rect(x: 0, y: 0, width: 1, height: 1)).insetBy(dx: -padding, dy: -padding)
        let s = min(scale, maxPixels / max(box.size.width, box.size.height))
        let w = Int((box.size.width * s).rounded(.up)), h = Int((box.size.height * s).rounded(.up))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: s, y: s)
        draw(list, in: ctx, box: box, height: box.size.height, background: RGBA(hex: 0xF7F7F7))
        guard let image = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Vẽ display list vào context Core Graphics (gốc dưới-trái), lật về toạ độ thế giới y hướng xuống.
    static func draw(_ list: DisplayList, in ctx: CGContext, box: Rect, height: Double, background: RGBA?) {
        if let background {
            ctx.setFillColor(cg(background))
            ctx.fill(CGRect(x: 0, y: 0, width: box.size.width, height: height))
        }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -box.minX, y: -box.minY)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)

        for c in list.connectors where c.points.count >= 2 {
            ctx.setStrokeColor(cg(c.color))
            ctx.setLineWidth(c.width)
            ctx.addLines(between: c.points.map { CGPoint(x: $0.x, y: $0.y) })
            ctx.strokePath()
            if c.endArrow, let tri = arrowTriangle(c) {
                ctx.setFillColor(cg(c.color))
                ctx.addLines(between: tri.map { CGPoint(x: $0.x, y: $0.y) })
                ctx.closePath()
                ctx.fillPath()
            }
        }
        for s in list.shapes {
            let f = CGRect(x: s.frame.minX, y: s.frame.minY, width: s.frame.size.width, height: s.frame.size.height)
            let path: CGPath = switch s.kind {
            case .ellipse: CGPath(ellipseIn: f, transform: nil)
            case .diamond, .arrow: {
                let p = CGMutablePath()
                p.addLines(between: [CGPoint(x: f.midX, y: f.minY), CGPoint(x: f.maxX, y: f.midY),
                                     CGPoint(x: f.midX, y: f.maxY), CGPoint(x: f.minX, y: f.midY)])
                p.closeSubpath()
                return p
            }()
            case .roundedRect:
                CGPath(roundedRect: f, cornerWidth: min(s.cornerRadius, f.width / 2), cornerHeight: min(s.cornerRadius, f.height / 2), transform: nil)
            }
            ctx.addPath(path)
            ctx.setFillColor(cg(s.fill))
            ctx.fillPath()
            if s.strokeWidth > 0 {
                ctx.addPath(path)
                ctx.setStrokeColor(cg(s.stroke))
                ctx.setLineWidth(s.strokeWidth)
                ctx.strokePath()
            }
            if let label = s.label, !label.isEmpty { drawLabel(label, in: f, size: s.fontSize, color: s.textColor, ctx: ctx) }
        }
        ctx.restoreGState()
    }

    private static func drawLabel(_ text: String, in frame: CGRect, size: Double, color: RGBA, ctx: CGContext) {
        let font = CTFontCreateUIFontForLanguage(.system, size, "vi" as CFString) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cg(color),
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1) // context đang lật y
        ctx.textPosition = CGPoint(x: frame.midX - width / 2, y: frame.midY + (ascent - descent) / 2)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: Tiện ích

    static func arrowTriangle(_ c: ConnectorItem) -> [Point]? {
        guard c.points.count >= 2 else { return nil }
        let end = c.points[c.points.count - 1], prev = c.points[c.points.count - 2]
        let d = end - prev, len = (d * d).sum().squareRoot()
        guard len > 0 else { return nil }
        let dir = d / len, normal = Point(-dir.y, dir.x)
        let length = 8 + c.width * 4, half = length * 0.8
        let base = end - dir * length
        return [end, base + normal * half, base - normal * half]
    }

    private static func cg(_ c: RGBA) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a)])!
    }

    private static func paint(_ attribute: String, _ c: RGBA) -> String {
        let hex = String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
        return c.a < 1 ? "\(attribute)=\"\(hex)\" \(attribute)-opacity=\"\(n(Double(c.a)))\"" : "\(attribute)=\"\(hex)\""
    }

    private static func n(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
