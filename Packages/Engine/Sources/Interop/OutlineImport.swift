import Foundation
import Geometry
import LayoutEngine
import NodalCore
import NodalCRDT

extension Outline {
    /// Dàn ý đọc từ file: tiêu đề tài liệu (nếu có) và các cây.
    public struct Document: Equatable, Sendable {
        public var title: String?
        public var items: [Item]

        public init(title: String? = nil, items: [Item]) {
            self.title = title
            self.items = items
        }

        public var nodeCount: Int {
            func count(_ i: Item) -> Int { 1 + i.children.reduce(0) { $0 + count($1) } }
            return items.reduce(0) { $0 + count($1) }
        }
    }

    public enum ImportError: Error, Equatable {
        case invalidOPML(String)
        case empty
    }

    // MARK: OPML

    /// OPML 1.0/2.0: `<outline text=… _note=…>` lồng nhau; `<head><title>`.
    public static func parseOPML(_ data: Data) throws -> Document {
        let reader = OPMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            throw ImportError.invalidOPML(parser.parserError?.localizedDescription ?? "không đọc được XML")
        }
        guard reader.sawOPML else { throw ImportError.invalidOPML("không phải OPML") }
        let title = reader.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return Document(title: title.isEmpty ? nil : title, items: reader.roots)
    }

    private final class OPMLReader: NSObject, XMLParserDelegate {
        var roots: [Item] = []
        var stack: [Item] = []
        var title = ""
        var inTitle = false
        var sawOPML = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            switch name.lowercased() {
            case "opml": sawOPML = true
            case "title": inTitle = stack.isEmpty
            case "outline":
                let text = attributes["text"] ?? attributes["title"] ?? ""
                stack.append(Item(text, note: attributes["_note"] ?? ""))
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inTitle { title += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name.lowercased() {
            case "title": inTitle = false
            case "outline":
                guard let item = stack.popLast() else { return }
                if stack.isEmpty { roots.append(item) } else { stack[stack.count - 1].children.append(item) }
            default: break
            }
        }
    }

    // MARK: Markdown

    /// Markdown thành cây:
    /// - Tiêu đề `#`…`######` là nút, lồng theo cấp. Một `#` duy nhất ở đầu file là tên tài liệu.
    /// - Mục danh sách (`-`, `*`, `+`, `1.`, `1)`, kể cả `[ ]`/`[x]`) lồng theo thụt lề, dưới tiêu đề gần nhất.
    /// - Đoạn văn và dòng tiếp nối là ghi chú của nút ngay trước nó. Khối mã giữ nguyên trong ghi chú.
    public static func parseMarkdown(_ text: String) -> Document {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        // Tên tài liệu: dòng đầu tiên có nội dung là `# …` và không có `# ` nào khác.
        var docTitle: String?
        var skip = -1
        let h1 = lines.indices.filter { heading(lines[$0])?.level == 1 }
        if let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           h1 == [first], lines.count > first + 1, let h = heading(lines[first]) {
            docTitle = h.text
            skip = first
        }

        // Cây dựng trên mảng phẳng (chỉ số cha) rồi mới chuyển sang Item.
        var titles: [String] = [], notes: [[String]] = [], parents: [Int?] = []
        var headingStack: [(level: Int, node: Int)] = []
        var listStack: [(indent: Int, node: Int)] = []
        var last: Int?               // nút nhận ghi chú
        var blankPending = false
        var fence: String?           // trong khối mã ``` / ~~~

        func add(_ title: String, parent: Int?) -> Int {
            titles.append(title); notes.append([]); parents.append(parent)
            return titles.count - 1
        }
        func appendNote(_ line: String) {
            guard let n = last else { return }
            if blankPending, !notes[n].isEmpty { notes[n].append("") }
            blankPending = false
            notes[n].append(line)
        }

        for (index, raw) in lines.enumerated() where index != skip {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if let f = fence {
                if trimmed.hasPrefix(f) { fence = nil }
                appendNote(raw)
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                appendNote(raw)
                continue
            }
            if trimmed.isEmpty { blankPending = true; continue }
            if trimmed.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" || $0 == " " }), trimmed.count >= 3 { continue } // đường kẻ

            if let h = heading(raw) {
                while let top = headingStack.last, top.level >= h.level { headingStack.removeLast() }
                let node = add(h.text, parent: headingStack.last?.node)
                headingStack.append((h.level, node))
                listStack.removeAll()
                last = node; blankPending = false
                continue
            }
            if let item = listItem(raw) {
                while let top = listStack.last, top.indent >= item.indent { listStack.removeLast() }
                let node = add(item.text, parent: listStack.last?.node ?? headingStack.last?.node)
                listStack.append((item.indent, node))
                last = node; blankPending = false
                continue
            }
            // Dòng chữ thường: ghi chú của nút gần nhất; chưa có nút nào thì thành nút gốc.
            if last == nil {
                last = add(trimmed, parent: nil)
                listStack.removeAll()
                continue
            }
            appendNote(trimmed)
        }

        var children: [Int?: [Int]] = [:]
        for i in titles.indices { children[parents[i], default: []].append(i) }
        func build(_ i: Int) -> Item {
            Item(titles[i], note: notes[i].joined(separator: "\n"), children: (children[i] ?? []).map(build))
        }
        return Document(title: docTitle, items: (children[nil] ?? []).map(build))
    }

    private static func heading(_ line: String) -> (level: Int, text: String)? {
        guard line.hasPrefix("#") else { return nil }
        let level = line.prefix { $0 == "#" }.count
        guard level <= 6 else { return nil }
        let rest = line.dropFirst(level)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() } // "## Tiêu đề ##"
        return (level, text.trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ line: String) -> (indent: Int, text: String)? {
        var indent = 0
        var rest = Substring(line)
        while let c = rest.first, c == " " || c == "\t" {
            indent += c == "\t" ? 4 : 1
            rest = rest.dropFirst()
        }
        if let c = rest.first, "-*+".contains(c), rest.dropFirst().first == " " {
            rest = rest.dropFirst(2)
        } else {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            let after = rest.dropFirst(digits.count)
            guard !digits.isEmpty, digits.count <= 9, let m = after.first, m == "." || m == ")",
                  after.dropFirst().first == " " else { return nil }
            rest = after.dropFirst(2)
        }
        var text = rest.trimmingCharacters(in: .whitespaces)
        for box in ["[ ] ", "[x] ", "[X] "] where text.hasPrefix(box) { text.removeFirst(box.count) }
        return (indent, text)
    }

    // MARK: Đưa vào canvas

    /// Tạo các nút từ dàn ý (kèm ghi chú), xếp bằng `TreeLayout` bắt đầu từ `origin`; các cây
    /// xếp chồng theo chiều dọc. Một bước undo.
    public struct ImportOutline: Command {
        public var document: Document
        public var origin: Point
        public var nodeSize: Size
        public var layout = TreeLayout()
        public var name: String { "Nhập dàn ý" }
        /// ID của nút gốc từng cây, theo thứ tự (biết trước để chọn sau khi nhập).
        public let rootIDs: [ObjectID]
        private let ids: [[Int]: ObjectID]

        public init(_ document: Document, origin: Point, nodeSize: Size = Size(width: 180, height: 56)) {
            self.document = document
            self.origin = origin
            self.nodeSize = nodeSize
            var ids: [[Int]: ObjectID] = [:]
            func assign(_ item: Item, path: [Int]) {
                ids[path] = ObjectID()
                for (k, child) in item.children.enumerated() { assign(child, path: path + [k]) }
            }
            for (k, item) in document.items.enumerated() { assign(item, path: [k]) }
            self.ids = ids
            self.rootIDs = document.items.indices.map { ids[[$0]]! }
        }

        public func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
            guard !document.items.isEmpty else { throw ImportError.empty }
            var orderKey = state.liveObjects.last.map(state.orderKey(of:))
            var top = origin.y
            for (k, root) in document.items.enumerated() {
                var nodes: [ObjectID: TreeLayout.Node] = [:]
                var flat: [(ObjectID, Item, ObjectID?)] = []
                var stack: [(Item, [Int], ObjectID?)] = [(root, [k], nil)]
                while let (item, path, parent) = stack.popLast() {
                    let id = ids[path]!
                    flat.append((id, item, parent))
                    let kids = item.children.indices.map { ids[path + [$0]]! }
                    nodes[id] = TreeLayout.Node(size: nodeSize, children: kids)
                    for (c, child) in item.children.enumerated().reversed() { stack.append((child, path + [c], id)) }
                }
                let frames = layout.layout(root: ids[[k]]!, nodes: nodes, rootOrigin: Point(origin.x, top))
                // Gốc nằm giữa dải của cây: dời cả cây để mép trên của dải là `top`.
                let minY = frames.values.map(\.minY).min() ?? top
                let shift = top - minY
                for (id, item, parent) in flat {
                    let f = frames[id]!
                    orderKey = FractionalIndex.between(orderKey, nil, jitter: b.replica.jitter)
                    b.create(id, .mindmapNode)
                    b.set(id, .frame, .doubles([f.minX, f.minY + shift, f.size.width, f.size.height]))
                    b.set(id, .title, .string(item.title))
                    b.set(id, .orderKey, .string(orderKey!))
                    if let parent { b.set(id, .parent, .object(parent)) }
                    if let op = TextCRDT().makeInsert(item.note, at: 0, replica: b.replica, nextSeq: 0) {
                        b.text(id, .body, op)
                    }
                }
                top += (frames.values.map(\.maxY).max() ?? top) - minY + 60
            }
        }
    }
}
