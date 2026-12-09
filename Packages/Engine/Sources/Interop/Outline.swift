import Foundation
import NodalCore
import NodalCRDT

/// Xuất cây (mindmap) ra dạng dàn ý: Markdown và OPML. Nút không có cha là gốc; con xếp theo
/// vị trí dọc trên canvas (giống thứ tự người dùng thấy), rồi theo orderKey.
public enum Outline {
    public struct Item: Equatable, Sendable {
        public var title: String
        /// Nội dung ghi chú của nút (trường `.body`).
        public var note: String
        public var children: [Item]

        public init(_ title: String, note: String = "", children: [Item] = []) {
            self.title = title
            self.note = note
            self.children = children
        }
    }

    public static func items(from state: CanvasState) -> [Item] {
        var children: [ObjectID?: [ObjectID]] = [:]
        let parents = state.effectiveParents()
        for id in state.liveObjects where state.kind(of: id) != .edge { children[parents[id], default: []].append(id) }
        func ordered(_ ids: [ObjectID]) -> [ObjectID] {
            ids.sorted {
                let a = state.frame(of: $0) ?? .zero, b = state.frame(of: $1) ?? .zero
                return a.y != b.y ? a.y < b.y : (a.x != b.x ? a.x < b.x : state.orderKey(of: $0) < state.orderKey(of: $1))
            }
        }
        func build(_ id: ObjectID, depth: Int) -> Item {
            Item(state.title(of: id) ?? "", note: state.text(.body, of: id),
                 children: depth > 64 ? [] : ordered(children[id] ?? []).map { build($0, depth: depth + 1) })
        }
        return ordered(children[nil] ?? []).map { build($0, depth: 0) }
    }

    public static func markdown(_ state: CanvasState, title: String) -> String {
        var out = "# \(title)\n\n"
        func write(_ item: Item, depth: Int) {
            let text = item.title.isEmpty ? "(không tên)" : item.title.replacingOccurrences(of: "\n", with: " ")
            out += String(repeating: "  ", count: depth) + "- " + text + "\n"
            // Ghi chú: các dòng thụt vào dưới mục (đoạn tiếp nối của mục danh sách).
            if !item.note.isEmpty {
                let indent = String(repeating: "  ", count: depth + 1)
                for line in item.note.split(separator: "\n", omittingEmptySubsequences: false) {
                    out += line.isEmpty ? "\n" : indent + line + "\n"
                }
            }
            for child in item.children { write(child, depth: depth + 1) }
        }
        for item in items(from: state) { write(item, depth: 0) }
        return out
    }

    public static func opml(_ state: CanvasState, title: String) -> String {
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>\(escape(title))</title></head>
          <body>

        """
        func write(_ item: Item, depth: Int) {
            let indent = String(repeating: "  ", count: depth + 2)
            let note = item.note.isEmpty ? "" : " _note=\"\(escape(item.note))\""
            if item.children.isEmpty {
                out += "\(indent)<outline text=\"\(escape(item.title))\"\(note)/>\n"
            } else {
                out += "\(indent)<outline text=\"\(escape(item.title))\"\(note)>\n"
                for child in item.children { write(child, depth: depth + 1) }
                out += "\(indent)</outline>\n"
            }
        }
        for item in items(from: state) { write(item, depth: 0) }
        return out + "  </body>\n</opml>\n"
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\n", with: "&#10;")
    }
}

// TODO: Mermaid (Sugiyama trong LayoutEngine), draw.io.
