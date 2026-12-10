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
        func connectors(top: Bool) {
            for c in list.connectors where c.points.count >= 2 && c.onTop == top {
                let (path, parts) = MarkerGeometry.resolve(c, path: PreparedScene.rounded(c))
                func list(_ pts: [Point]) -> String { pts.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " ") }
                let dash = c.dash > 0 ? " stroke-dasharray=\"\(n(c.dash)) \(n(c.gap))\"" : ""
                let line = "\(paint("stroke", c.color)) stroke-width=\"\(n(c.width))\" stroke-linejoin=\"round\" stroke-linecap=\"round\""
                out += "<polyline points=\"\(list(path))\" fill=\"none\" \(line)\(dash)/>\n"
                for part in parts {
                    switch part {
                    case let .shape(kind, center, half, rotation, filled):
                        let fill = paint("fill", filled ? c.color : MarkerGeometry.paper)
                        let stroke = filled ? "" : " \(line)"
                        if let poly = MarkerGeometry.polygon(kind: kind, center: center, halfSize: half, rotation: rotation) {
                            out += "<polygon points=\"\(list(poly))\" \(fill)\(stroke)/>\n"
                        } else {
                            out += "<circle cx=\"\(n(center.x))\" cy=\"\(n(center.y))\" r=\"\(n(half.x))\" \(fill)\(stroke)/>\n"
                        }
                    case let .polyline(pts):
                        out += "<polyline points=\"\(list(pts))\" fill=\"none\" \(line)/>\n"
                    }
                }
            }
        }
        func shapes(background: Bool) {
        for s in list.shapes where s.behindConnectors == background {
            let style = "\(paint("fill", s.fill)) \(paint("stroke", s.stroke)) stroke-width=\"\(n(s.strokeWidth))\""
            let f = s.frame
            switch s.kind {
            case .ellipse:
                out += "<ellipse cx=\"\(n(f.midX))\" cy=\"\(n(f.midY))\" rx=\"\(n(f.size.width / 2))\" ry=\"\(n(f.size.height / 2))\" \(style)/>\n"
            case .diamond, .arrow, .parallelogram:
                let pts = polygon(s)
                out += "<polygon points=\"\(pts.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " "))\" \(style)/>\n"
            case .roundedRect:
                let r = min(s.cornerRadius, f.size.width / 2, f.size.height / 2)
                out += "<rect x=\"\(n(f.minX))\" y=\"\(n(f.minY))\" width=\"\(n(f.size.width))\" height=\"\(n(f.size.height))\" rx=\"\(n(r))\" \(style)/>\n"
            }
            if let icon = s.icon, let png = iconPNG(icon, item: s) {
                let r = iconRect(s)
                out += "<image x=\"\(n(r.minX))\" y=\"\(n(r.minY))\" width=\"\(n(r.width))\" height=\"\(n(r.height))\" "
                    + "href=\"data:image/png;base64,\(png.base64EncodedString())\"/>\n"
            }
            if let label = s.label, !label.isEmpty {
                for line in labelLines(label, item: s) {
                    out += "<text x=\"\(n(line.x))\" y=\"\(n(line.baseline))\" "
                        + "font-family=\"-apple-system, 'SF Pro Text', 'Helvetica Neue', sans-serif\" font-size=\"\(n(s.fontSize))\" "
                        + (s.bold ? "font-weight=\"600\" " : "") + (s.italic ? "font-style=\"italic\" " : "")
                        + (s.underline ? "text-decoration=\"underline\" " : "")
                        + "\(paint("fill", s.textColor))>\(escape(line.text))</text>\n"
                }
            }
        }
        }
        shapes(background: true)
        connectors(top: false)
        shapes(background: false)
        connectors(top: true)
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

    /// Ảnh raster ở `scale` (2 = Retina); cạnh dài nhất bị giới hạn `maxPixels`. `background` nil = trong suốt.
    public static func image(_ list: DisplayList, scale: Double = 2, maxPixels: Double = 8192,
                             background: RGBA? = RGBA(hex: 0xF7F7F7), margin: Double = padding) -> CGImage? {
        let box = (list.bounds ?? Rect(x: 0, y: 0, width: 1, height: 1)).insetBy(dx: -margin, dy: -margin)
        let s = min(scale, maxPixels / max(box.size.width, box.size.height))
        let w = Int((box.size.width * s).rounded(.up)), h = Int((box.size.height * s).rounded(.up))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: s, y: s)
        draw(list, in: ctx, box: box, height: box.size.height, background: background)
        return ctx.makeImage()
    }

    /// PNG ở `scale` (2 = Retina); cạnh dài nhất bị giới hạn `maxPixels` để không tràn bộ nhớ.
    public static func png(_ list: DisplayList, scale: Double = 2, maxPixels: Double = 8192,
                           background: RGBA? = RGBA(hex: 0xF7F7F7)) -> Data? {
        image(list, scale: scale, maxPixels: maxPixels, background: background).flatMap { encode($0, as: .png) }
    }

    /// JPEG (nền trắng, không trong suốt).
    public static func jpeg(_ list: DisplayList, scale: Double = 2, quality: Double = 0.9) -> Data? {
        image(list, scale: scale, background: RGBA(1, 1, 1)).flatMap { encode($0, as: .jpeg, quality: quality) }
    }

    /// TIFF (in ấn, giữ chất lượng).
    public static func tiff(_ list: DisplayList, scale: Double = 2) -> Data? {
        image(list, scale: scale, background: RGBA(1, 1, 1)).flatMap { encode($0, as: .tiff) }
    }

    static func encode(_ image: CGImage, as type: UTType, quality: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil) else { return nil }
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(dest, image, options)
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

        func connectors(top: Bool) {
            for c in list.connectors where c.points.count >= 2 && c.onTop == top {
                ctx.setStrokeColor(cg(c.color))
                ctx.setLineWidth(c.width)
                ctx.setLineDash(phase: 0, lengths: c.dash > 0 ? [c.dash, c.gap] : [])
                let (path, parts) = MarkerGeometry.resolve(c, path: PreparedScene.rounded(c))
                ctx.addLines(between: path.map { CGPoint(x: $0.x, y: $0.y) })
                ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
                for part in parts {
                    switch part {
                    case let .shape(kind, center, half, rotation, filled):
                        if let poly = MarkerGeometry.polygon(kind: kind, center: center, halfSize: half, rotation: rotation) {
                            ctx.addLines(between: poly.map { CGPoint(x: $0.x, y: $0.y) })
                            ctx.closePath()
                        } else {
                            ctx.addEllipse(in: CGRect(x: center.x - half.x, y: center.y - half.y, width: half.x * 2, height: half.y * 2))
                        }
                        ctx.setFillColor(cg(filled ? c.color : MarkerGeometry.paper))
                        ctx.drawPath(using: filled ? .fill : .fillStroke)
                    case let .polyline(pts):
                        ctx.addLines(between: pts.map { CGPoint(x: $0.x, y: $0.y) })
                        ctx.strokePath()
                    }
                }
            }
        }
        func shapes(background: Bool) {
        for s in list.shapes where s.behindConnectors == background {
            let f = CGRect(x: s.frame.minX, y: s.frame.minY, width: s.frame.size.width, height: s.frame.size.height)
            let path: CGPath = switch s.kind {
            case .ellipse: CGPath(ellipseIn: f, transform: nil)
            case .diamond, .arrow, .parallelogram: {
                let p = CGMutablePath()
                p.addLines(between: polygon(s).map { CGPoint(x: $0.x, y: $0.y) })
                p.closeSubpath()
                return p
            }()
            case .roundedRect:
                CGPath(roundedRect: f, cornerWidth: min(s.cornerRadius, f.width / 2), cornerHeight: min(s.cornerRadius, f.height / 2), transform: nil)
            }
            ctx.addPath(path)
            ctx.setFillColor(cg(s.fill))
            if s.shadow {
                ctx.saveGState()
                // CG lật trục y khi xuất nên offset dương theo hệ đã lật = đi xuống.
                ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: CGColor(srgbRed: 0.05, green: 0.08, blue: 0.2, alpha: 0.18))
                ctx.fillPath()
                ctx.restoreGState()
            } else {
                ctx.fillPath()
            }
            if s.strokeWidth > 0 {
                ctx.addPath(path)
                ctx.setStrokeColor(cg(s.stroke))
                ctx.setLineWidth(s.strokeWidth)
                ctx.strokePath()
            }
            if let icon = s.icon { drawIcon(icon, item: s, ctx: ctx) }
            if let label = s.label, !label.isEmpty { drawLabel(label, item: s, ctx: ctx) }
        }
        }
        shapes(background: true)
        connectors(top: false)
        shapes(background: false)
        connectors(top: true)
        ctx.restoreGState()
    }

    private static func drawLabel(_ text: String, item: ShapeItem, ctx: CGContext) {
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1) // context đang lật y
        for line in labelLines(text, item: item) {
            ctx.textPosition = CGPoint(x: line.x, y: line.baseline)
            CTLineDraw(line.ctLine, ctx)
            if item.underline {
                let t = max(item.fontSize / 15, 0.8)
                ctx.setFillColor(cg(item.textColor))
                ctx.fill(CGRect(x: line.x, y: line.baseline + t * 1.6, width: line.width, height: t))
            }
        }
        ctx.restoreGState()
    }

    private static func drawIcon(_ name: String, item: ShapeItem, ctx: CGContext) {
        guard let image = SymbolRaster.provider?(name, 64) else { return }
        let r = iconRect(item)
        ctx.saveGState()
        // Context đang lật y: lật lại để ảnh không bị ngược.
        ctx.translateBy(x: 0, y: r.maxY + r.minY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: aspectFit(image, in: r), mask: image)
        ctx.setFillColor(cg(item.iconColor))
        ctx.fill(r)
        ctx.restoreGState()
    }

    /// Ô biểu tượng giữa shape (khớp `PreparedScene.appendIcon`), giữ tỉ lệ ảnh.
    static func iconRect(_ s: ShapeItem) -> CGRect {
        let side = min(s.frame.size.width, s.frame.size.height) * 0.62 * 0.8
        let c = s.frame.center
        return CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side)
    }

    private static func iconPNG(_ name: String, item: ShapeItem) -> Data? {
        let side = 96
        guard let image = SymbolRaster.provider?(name, 64),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let r = CGRect(x: 0, y: 0, width: side, height: side)
        ctx.clip(to: aspectFit(image, in: r), mask: image)
        ctx.setFillColor(cg(item.iconColor))
        ctx.fill(r)
        guard let out = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, out, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    private static func aspectFit(_ image: CGImage, in r: CGRect) -> CGRect {
        let scale = min(r.width / CGFloat(image.width), r.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    struct LabelLine {
        var text: String
        var ctLine: CTLine
        /// Lề trái và đường chân chữ, toạ độ thế giới (y hướng xuống).
        var x: Double
        var baseline: Double
        var width: Double
    }

    /// Ngắt dòng và căn lề như `PreparedScene.appendLabel` (giữa / trái / dưới khối / tiêu đề vùng chứa).
    static func labelLines(_ text: String, item: ShapeItem) -> [LabelLine] {
        let base = CTFontCreateUIFontForLanguage(.system, item.fontSize, "vi" as CFString)
            ?? CTFontCreateWithName("Helvetica" as CFString, item.fontSize, nil)
        var traits: CTFontSymbolicTraits = []
        if item.bold { traits.insert(.traitBold) }
        if item.italic { traits.insert(.traitItalic) }
        let font = traits.isEmpty ? base : (CTFontCreateCopyWithSymbolicTraits(base, item.fontSize, nil, traits, traits) ?? base)
        func make(_ s: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): cg(item.textColor),
            ]))
        }
        func width(_ l: CTLine) -> Double { CTLineGetTypographicBounds(l, nil, nil, nil) }

        let f = item.frame
        let inset = item.textAlign == .left ? 10.0 : 8.0
        let maxWidth: Double = switch item.textAlign {
        case .below: max(f.size.width * 1.8, 120)
        default: max(f.size.width - 2 * inset, 10)
        }
        let wraps = item.textAlign == .center || item.textAlign == .below
        var lines: [(String, CTLine)] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var current = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false).map(String.init) {
                let candidate = current.isEmpty ? word : current + " " + word
                if !current.isEmpty, wraps, width(make(candidate)) > maxWidth {
                    lines.append((current, make(current)))
                    current = word
                } else {
                    current = candidate
                }
            }
            lines.append((current, make(current)))
        }
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let lineHeight = (ascent + descent) * 1.25
        let total = lineHeight * Double(lines.count)
        var top: Double = switch item.textAlign {
        case _ where item.labelAtTop: f.minY + 12
        case .below: f.maxY + 6
        case .left, .right: f.minY + 8
        case .center, .centerLines: f.midY - total / 2
        }
        var out: [LabelLine] = []
        for (s, line) in lines {
            let x: Double = if item.labelAtTop || item.textAlign == .left { f.minX + (item.labelAtTop ? 16 : inset) }
                            else if item.textAlign == .right { f.maxX - inset - width(line) }
                            else { f.midX - width(line) / 2 }
            out.append(LabelLine(text: s, ctLine: line, x: x, baseline: top + (lineHeight - ascent - descent) / 2 + ascent,
                                 width: width(line)))
            top += lineHeight
        }
        return out
    }

    // MARK: Tiện ích

    /// Đỉnh đa giác của hình thoi / bình hành (khớp SDF trong shader).
    static func polygon(_ s: ShapeItem) -> [Point] {
        let f = s.frame
        if s.rotation != 0, s.kind == .arrow || s.kind == .diamond,
           let poly = MarkerGeometry.polygon(kind: s.kind, center: f.center,
                                             halfSize: SIMD2(f.size.width / 2, f.size.height / 2), rotation: s.rotation) {
            return poly
        }
        if s.kind == .arrow {
            return [Point(f.midX, f.minY), Point(f.maxX, f.maxY), Point(f.minX, f.maxY)]
        }
        if s.kind == .parallelogram {
            let sk = min(f.size.height / 2 * 0.5, f.size.width / 2 * 0.3) * 2
            return [Point(f.minX + sk, f.minY), Point(f.maxX, f.minY), Point(f.maxX - sk, f.maxY), Point(f.minX, f.maxY)]
        }
        return [Point(f.midX, f.minY), Point(f.maxX, f.midY), Point(f.midX, f.maxY), Point(f.minX, f.midY)]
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
