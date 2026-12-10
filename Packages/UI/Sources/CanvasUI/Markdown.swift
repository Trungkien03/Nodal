import DesignSystem
import SwiftUI

// MARK: - Theme

/// Giao diện hiển thị Markdown. Đổi theme bằng cách chọn preset hoặc tạo `MarkdownTheme` mới:
/// mọi cỡ chữ, khoảng cách, màu đều là thuộc tính, không có giá trị cứng trong view.
public struct MarkdownTheme: Equatable, Sendable, Identifiable {
    public var name: String
    public var bodySize: CGFloat = 14
    public var design: Font.Design = .default
    public var lineSpacing: CGFloat = 3
    public var blockSpacing: CGFloat = 10
    /// Tỉ lệ cỡ chữ của tiêu đề H1…H6 so với `bodySize`.
    public var headingScale: [CGFloat] = [1.7, 1.4, 1.2, 1.05, 1, 0.95]
    public var text = Color.primary
    public var secondary = Color.secondary
    public var accent = Color(hex: Palette.accent)
    public var codeBackground = Color.primary.opacity(0.06)
    public var quoteBar = Color(hex: Palette.accent).opacity(0.55)
    public var tableHeader = Color(hex: Palette.accent).opacity(0.10)
    public var border = Color.primary.opacity(0.12)

    public var id: String { name }

    public init(name: String) { self.name = name }

    public static let standard = MarkdownTheme(name: "Mặc định")

    public static let compact: MarkdownTheme = {
        var t = MarkdownTheme(name: "Gọn")
        t.bodySize = 12.5
        t.blockSpacing = 6
        t.lineSpacing = 1.5
        t.headingScale = [1.45, 1.25, 1.1, 1, 1, 0.95]
        return t
    }()

    public static let document: MarkdownTheme = {
        var t = MarkdownTheme(name: "Tài liệu")
        t.bodySize = 15
        t.design = .serif
        t.lineSpacing = 5
        t.blockSpacing = 13
        t.accent = Color(hex: 0x7A4BD1)
        t.quoteBar = Color(hex: 0x7A4BD1).opacity(0.5)
        t.tableHeader = Color(hex: 0x7A4BD1).opacity(0.10)
        return t
    }()

    public static let technical: MarkdownTheme = {
        var t = MarkdownTheme(name: "Kỹ thuật")
        t.bodySize = 13
        t.design = .monospaced
        t.lineSpacing = 2
        t.accent = Color(hex: 0x0E8A6A)
        t.quoteBar = Color(hex: 0x0E8A6A).opacity(0.5)
        t.tableHeader = Color(hex: 0x0E8A6A).opacity(0.10)
        return t
    }()

    public static let presets = [standard, compact, document, technical]

    public static func named(_ name: String) -> MarkdownTheme { presets.first { $0.name == name } ?? standard }

    func font(size: CGFloat, weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: design) }
}

// MARK: - Parser

/// Khối Markdown (CommonMark rút gọn + GFM: bảng, checklist, gạch ngang, callout `> [!NOTE]`).
struct MarkdownBlock: Identifiable, Equatable {
    enum ListMarker: Equatable {
        case bullet
        case number(Int)
        case task(Bool)
    }

    enum Callout: String, Equatable {
        case note = "NOTE", tip = "TIP", important = "IMPORTANT", warning = "WARNING", caution = "CAUTION"
    }

    enum Kind: Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case listItem(indent: Int, marker: ListMarker, text: String)
        case quote(String, callout: Callout?)
        case code(String, language: String)
        case rule
        case table(header: [String], alignments: [HorizontalAlignmentValue], rows: [[String]])
    }

    /// Dòng đầu của khối trong nguồn (để bấm checklist sửa đúng dòng).
    var line: Int
    var kind: Kind
    var id: Int { line }
}

/// Căn cột bảng (Equatable được, khác `HorizontalAlignment`).
enum HorizontalAlignmentValue: Equatable {
    case leading, center, trailing
}

enum MarkdownParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var paragraphStart = 0
        var i = 0

        func flush() {
            guard !paragraph.isEmpty else { return }
            blocks.append(MarkdownBlock(line: paragraphStart, kind: .paragraph(joinParagraph(paragraph))))
            paragraph = []
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Khối code có rào ```.
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flush()
                let fence = String(trimmed.prefix(3))
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                let start = i
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[i])
                    i += 1
                }
                blocks.append(MarkdownBlock(line: start, kind: .code(code.joined(separator: "\n"), language: language)))
                i += 1
                continue
            }

            if trimmed.isEmpty {
                flush()
                i += 1
                continue
            }

            // Tiêu đề #…######.
            if let heading = heading(trimmed) {
                flush()
                blocks.append(MarkdownBlock(line: i, kind: .heading(level: heading.level, text: heading.text)))
                i += 1
                continue
            }

            // Đường kẻ ngang.
            if isRule(trimmed) {
                flush()
                blocks.append(MarkdownBlock(line: i, kind: .rule))
                i += 1
                continue
            }

            // Bảng: dòng có "|" và dòng sau là dòng căn cột.
            if line.contains("|"), i + 1 < lines.count, let alignments = separator(lines[i + 1]) {
                flush()
                let header = cells(line)
                var rows: [[String]] = []
                let start = i
                i += 2
                while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    var row = cells(lines[i])
                    while row.count < header.count { row.append("") }
                    rows.append(Array(row.prefix(header.count)))
                    i += 1
                }
                var aligns = alignments
                while aligns.count < header.count { aligns.append(.leading) }
                blocks.append(MarkdownBlock(line: start, kind: .table(header: header, alignments: aligns, rows: rows)))
                continue
            }

            // Trích dẫn (gộp các dòng ">"), callout GitHub `> [!TIP]`.
            if trimmed.hasPrefix(">") {
                flush()
                var quote: [String] = []
                let start = i
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    var l = lines[i].trimmingCharacters(in: .whitespaces).dropFirst()
                    if l.first == " " { l = l.dropFirst() }
                    quote.append(String(l))
                    i += 1
                }
                var callout: MarkdownBlock.Callout?
                if let first = quote.first?.trimmingCharacters(in: .whitespaces), first.hasPrefix("[!"), first.hasSuffix("]") {
                    callout = MarkdownBlock.Callout(rawValue: String(first.dropFirst(2).dropLast()).uppercased())
                    if callout != nil { quote.removeFirst() }
                }
                blocks.append(MarkdownBlock(line: start, kind: .quote(joinParagraph(quote), callout: callout)))
                continue
            }

            // Mục danh sách: -, *, +, 1. 1) và checklist [ ] [x].
            if let item = listItem(line) {
                flush()
                blocks.append(MarkdownBlock(line: i, kind: .listItem(indent: item.indent, marker: item.marker, text: item.text)))
                i += 1
                continue
            }

            if paragraph.isEmpty { paragraphStart = i }
            paragraph.append(line)
            i += 1
        }
        flush()
        return blocks
    }

    /// Xuống dòng mềm thành khoảng trắng; dòng kết thúc bằng 2 dấu cách hoặc "\" giữ xuống dòng.
    private static func joinParagraph(_ lines: [String]) -> String {
        var out = ""
        for (k, line) in lines.enumerated() {
            var l = line
            var hard = false
            if l.hasSuffix("  ") { hard = true }
            if l.hasSuffix("\\") { hard = true; l.removeLast() }
            out += l.trimmingCharacters(in: .whitespaces)
            if k < lines.count - 1 { out += hard ? "\n" : " " }
        }
        return out
    }

    static func heading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1 ... 6).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " else { return nil }
        return (hashes, rest.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .trimmingCharacters(in: .whitespaces))
    }

    static func isRule(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let c = compact.first, "-*_".contains(c) else { return false }
        return compact.allSatisfy { $0 == c }
    }

    static func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|"), !t.hasSuffix("\\|") { t.removeLast() }
        // "\|" là ký tự | trong ô.
        let parts = t.replacingOccurrences(of: "\\|", with: "\u{1}").components(separatedBy: "|")
        return parts.map { $0.replacingOccurrences(of: "\u{1}", with: "|").trimmingCharacters(in: .whitespaces) }
    }

    static func separator(_ line: String) -> [HorizontalAlignmentValue]? {
        let parts = cells(line)
        guard !parts.isEmpty else { return nil }
        var out: [HorizontalAlignmentValue] = []
        for p in parts {
            let core = p.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else { return nil }
            switch (p.hasPrefix(":"), p.hasSuffix(":")) {
            case (true, true): out.append(.center)
            case (false, true): out.append(.trailing)
            default: out.append(.leading)
            }
        }
        return out
    }

    static func listItem(_ line: String) -> (indent: Int, marker: MarkdownBlock.ListMarker, text: String)? {
        let spaces = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let rest = line.drop { $0 == " " || $0 == "\t" }
        var marker: MarkdownBlock.ListMarker
        var body: Substring
        if let c = rest.first, "-*+".contains(c), rest.dropFirst().first == " " {
            marker = .bullet
            body = rest.dropFirst(2)
        } else {
            let digits = rest.prefix { $0.isNumber }
            guard !digits.isEmpty, digits.count <= 9 else { return nil }
            let after = rest.dropFirst(digits.count)
            guard let d = after.first, d == "." || d == ")", after.dropFirst().first == " " else { return nil }
            marker = .number(Int(digits) ?? 1)
            body = after.dropFirst(2)
        }
        if marker == .bullet, body.count >= 3, body.hasPrefix("[") {
            let box = body.prefix(3)
            if box == "[ ]" { marker = .task(false) } else if box == "[x]" || box == "[X]" { marker = .task(true) }
            if case .task = marker { body = body.dropFirst(3).drop { $0 == " " } }
        }
        return (spaces / 2, marker, String(body))
    }

    /// Đánh dấu/bỏ đánh dấu checklist ở dòng `line` của nguồn.
    static func toggleTask(in source: String, line: Int) -> String {
        var lines = source.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return source }
        let l = lines[line]
        if let r = l.range(of: "[ ]") {
            lines[line] = l.replacingCharacters(in: r, with: "[x]")
        } else if let r = l.range(of: "[x]") ?? l.range(of: "[X]") {
            lines[line] = l.replacingCharacters(in: r, with: "[ ]")
        }
        return lines.joined(separator: "\n")
    }

    /// Tiến độ checklist (đã xong, tổng).
    static func taskProgress(_ source: String) -> (done: Int, total: Int) {
        var done = 0, total = 0
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let item = listItem(String(line)), case let .task(checked) = item.marker else { continue }
            total += 1
            if checked { done += 1 }
        }
        return (done, total)
    }
}

// MARK: - View

/// Hiển thị Markdown theo `theme`. Bấm checklist gọi `onToggleTask(dòng)`.
struct MarkdownView: View {
    let source: String
    var theme: MarkdownTheme = .standard
    var onToggleTask: ((Int) -> Void)?

    var body: some View {
        let blocks = MarkdownParser.parse(source)
        VStack(alignment: .leading, spacing: theme.blockSpacing) {
            ForEach(blocks) { block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .textSelection(.enabled)
    }

    /// Chữ có định dạng trong dòng: **đậm**, *nghiêng*, ~~gạch~~, `code`, [liên kết](url).
    func inline(_ s: String, size: CGFloat? = nil, weight: Font.Weight = .regular) -> Text {
        let attributed = (try? AttributedString(
            markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)))
            ?? AttributedString(s)
        return Text(attributed).font(theme.font(size: size ?? theme.bodySize, weight: weight))
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block.kind {
        case let .heading(level, text):
            let size = theme.bodySize * theme.headingScale[min(level, 6) - 1]
            VStack(alignment: .leading, spacing: 4) {
                inline(text, size: size, weight: level <= 2 ? .bold : .semibold)
                    .foregroundStyle(level == 1 ? theme.accent : theme.text)
                if level <= 2 { Rectangle().fill(theme.border).frame(height: 1) }
            }
            .padding(.top, level <= 2 ? theme.blockSpacing * 0.6 : 2)

        case let .paragraph(text):
            inline(text).lineSpacing(theme.lineSpacing).fixedSize(horizontal: false, vertical: true)

        case let .listItem(indent, marker, text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                switch marker {
                case .bullet:
                    Text(indent == 0 ? "•" : "◦").font(theme.font(size: theme.bodySize, weight: .bold)).foregroundStyle(theme.accent)
                case let .number(n):
                    Text("\(n).").font(theme.font(size: theme.bodySize, weight: .semibold)).foregroundStyle(theme.accent)
                        .monospacedDigit()
                case let .task(done):
                    Button {
                        onToggleTask?(block.line)
                    } label: {
                        Image(systemName: done ? "checkmark.square.fill" : "square")
                            .foregroundStyle(done ? theme.accent : theme.secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(onToggleTask == nil)
                }
                inline(text)
                    .lineSpacing(theme.lineSpacing)
                    .strikethrough(marker == .task(true), color: theme.secondary)
                    .foregroundStyle(marker == .task(true) ? theme.secondary : theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 18)
            .padding(.vertical, -theme.blockSpacing * 0.35)

        case let .quote(text, callout):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(color(callout)).frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    if let callout {
                        Label(title(callout), systemImage: symbol(callout))
                            .font(theme.font(size: theme.bodySize * 0.92, weight: .semibold))
                            .foregroundStyle(color(callout))
                    }
                    inline(text).lineSpacing(theme.lineSpacing).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(callout == nil ? theme.secondary : theme.text)
                }
            }
            .padding(.vertical, 6).padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(callout.map { color($0).opacity(0.08) } ?? .clear, in: .rect(cornerRadius: 6))

        case let .code(code, language):
            VStack(alignment: .leading, spacing: 4) {
                if !language.isEmpty {
                    Text(language.uppercased()).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.secondary)
                }
                let text = Text(code).font(.system(size: theme.bodySize * 0.88, design: .monospaced)).lineSpacing(2)
                    .fixedSize()
                // Chỉ cuộn ngang khi dòng code dài hơn ngăn kéo.
                ViewThatFits(in: .horizontal) {
                    text
                    ScrollView(.horizontal, showsIndicators: false) { text }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.codeBackground, in: .rect(cornerRadius: 8))

        case .rule:
            Rectangle().fill(theme.border).frame(height: 1).padding(.vertical, 4)

        case let .table(header, alignments, rows):
            let grid = Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(header.indices, id: \.self) { c in
                            cell(header[c], alignment: alignments[c], bold: true).background(theme.tableHeader)
                        }
                    }
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(rows[r].indices, id: \.self) { c in
                                cell(rows[r][c], alignment: alignments[c], bold: false)
                                    .background(r % 2 == 1 ? theme.codeBackground.opacity(0.5) : .clear)
                            }
                        }
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.border))
                .clipShape(.rect(cornerRadius: 6))
            // Cột chia theo độ rộng ngăn kéo, chữ trong ô tự xuống dòng.
            grid
        }
    }

    private func cell(_ text: String, alignment: HorizontalAlignmentValue, bold: Bool) -> some View {
        let a: Alignment = switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
        return inline(text, size: theme.bodySize * 0.93, weight: bold ? .semibold : .regular)
            .multilineTextAlignment(alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(minWidth: 44, maxWidth: .infinity, maxHeight: .infinity, alignment: a)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.border).frame(height: 0.5) }
            .overlay(alignment: .trailing) { Rectangle().fill(theme.border).frame(width: 0.5) }
    }

    private func color(_ c: MarkdownBlock.Callout?) -> Color {
        switch c {
        case nil: theme.quoteBar
        case .note?: Color(hex: Palette.accent)
        case .tip?: Color(hex: 0x1F9D55)
        case .important?: Color(hex: 0x7A4BD1)
        case .warning?: Color(hex: 0xC27C0E)
        case .caution?: Color(hex: 0xD1453B)
        }
    }

    private func title(_ c: MarkdownBlock.Callout) -> String {
        switch c {
        case .note: "Ghi chú"
        case .tip: "Mẹo"
        case .important: "Quan trọng"
        case .warning: "Lưu ý"
        case .caution: "Cẩn thận"
        }
    }

    private func symbol(_ c: MarkdownBlock.Callout) -> String {
        switch c {
        case .note: "info.circle"
        case .tip: "lightbulb"
        case .important: "exclamationmark.bubble"
        case .warning: "exclamationmark.triangle"
        case .caution: "xmark.octagon"
        }
    }
}

// MARK: - Edit controller

/// Thao tác định dạng trên ô soạn Markdown (bọc vùng chọn, thêm tiền tố dòng, chèn khối).
/// Mọi thay đổi đi qua ô soạn: có undo của ô soạn và được đồng bộ như khi gõ.
@MainActor
final class MarkdownEditController {
    #if os(macOS)
    weak var textView: NSTextView?
    #else
    weak var textView: UITextView?
    #endif

    private var text: String {
        #if os(macOS)
        textView?.string ?? ""
        #else
        textView?.text ?? ""
        #endif
    }

    private var selection: NSRange {
        #if os(macOS)
        textView?.selectedRange() ?? NSRange(location: 0, length: 0)
        #else
        textView?.selectedRange ?? NSRange(location: 0, length: 0)
        #endif
    }

    private func replace(_ range: NSRange, with string: String, select: NSRange) {
        guard let tv = textView else { return }
        #if os(macOS)
        tv.window?.makeFirstResponder(tv)
        if tv.shouldChangeText(in: range, replacementString: string) {
            tv.textStorage?.replaceCharacters(in: range, with: string)
            tv.didChangeText()
        }
        tv.setSelectedRange(select)
        tv.scrollRangeToVisible(select)
        #else
        tv.becomeFirstResponder()
        if let start = tv.position(from: tv.beginningOfDocument, offset: range.location),
           let end = tv.position(from: start, offset: range.length),
           let r = tv.textRange(from: start, to: end) {
            tv.replace(r, withText: string)
        }
        tv.selectedRange = select
        #endif
    }

    /// Bọc vùng chọn bằng `prefix`/`suffix` (vd **đậm**); không chọn gì thì chèn `placeholder` và chọn nó.
    func wrap(_ prefix: String, _ suffix: String, placeholder: String) {
        let r = selection
        let ns = text as NSString
        let selected = r.length > 0 ? ns.substring(with: r) : placeholder
        let new = prefix + selected + suffix
        replace(r, with: new, select: NSRange(location: r.location + (prefix as NSString).length,
                                              length: (selected as NSString).length))
    }

    /// Thêm (hoặc bỏ, nếu mọi dòng đã có) tiền tố cho các dòng của vùng chọn. `numbered`: 1. 2. 3.
    func prefixLines(_ prefix: String, numbered: Bool = false) {
        let ns = text as NSString
        let range = ns.lineRange(for: selection)
        var block = ns.substring(with: range)
        let trailingNewline = block.hasSuffix("\n")
        if trailingNewline { block.removeLast() }
        var lines = block.components(separatedBy: "\n")
        func current(_ k: Int) -> String { numbered ? "\(k + 1). " : prefix }
        let all = lines.enumerated().allSatisfy { k, l in l.hasPrefix(current(k)) }
        lines = lines.enumerated().map { k, l in
            all ? String(l.dropFirst(current(k).count)) : current(k) + l
        }
        let new = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        replace(range, with: new, select: NSRange(location: range.location, length: (new as NSString).length - (trailingNewline ? 1 : 0)))
    }

    /// Chèn một khối (bảng, khối code…) thành đoạn riêng tại con trỏ.
    func insertBlock(_ block: String, selectFirst placeholder: String? = nil) {
        let r = selection
        let ns = text as NSString
        let before = r.location > 0 ? ns.substring(with: NSRange(location: r.location - 1, length: 1)) : "\n"
        let lead = before == "\n" ? "" : "\n\n"
        let new = lead + block + "\n"
        var select = NSRange(location: r.location + (new as NSString).length, length: 0)
        if let placeholder, let p = (new as NSString).range(of: placeholder) as NSRange?, p.location != NSNotFound {
            select = NSRange(location: r.location + p.location, length: p.length)
        }
        replace(r, with: new, select: select)
    }
}
