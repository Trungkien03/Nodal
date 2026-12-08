import Foundation
import NodalCore
import NodalCRDT

/// Xuất cây (mindmap) ra dạng dàn ý: Markdown và OPML. Nút không có cha là gốc; con xếp theo
/// vị trí dọc trên canvas (giống thứ tự người dùng thấy), rồi theo orderKey.
public enum Outline {
    public struct Item: Equatable, Sendable {
        public var title: String
        public var children: [Item]
    }

    public static func items(from state: CanvasState) -> [Item] {
        var children: [ObjectID?: [ObjectID]] = [:]
        let parents = state.effectiveParents()
        for id in state.liveObjects { children[parents[id], default: []].append(id) }
        func ordered(_ ids: [ObjectID]) -> [ObjectID] {
            ids.sorted {
                let a = state.frame(of: $0) ?? .zero, b = state.frame(of: $1) ?? .zero
                return a.y != b.y ? a.y < b.y : (a.x != b.x ? a.x < b.x : state.orderKey(of: $0) < state.orderKey(of: $1))
            }
        }
        func build(_ id: ObjectID, depth: Int) -> Item {
            Item(title: state.title(of: id) ?? "",
                 children: depth > 64 ? [] : ordered(children[id] ?? []).map { build($0, depth: depth + 1) })
        }
        return ordered(children[nil] ?? []).map { build($0, depth: 0) }
    }

    public static func markdown(_ state: CanvasState, title: String) -> String {
        var out = "# \(title)\n\n"
        func write(_ item: Item, depth: Int) {
            let text = item.title.isEmpty ? "(không tên)" : item.title.replacingOccurrences(of: "\n", with: " ")
            out += String(repeating: "  ", count: depth) + "- " + text + "\n"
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
            if item.children.isEmpty {
                out += "\(indent)<outline text=\"\(escape(item.title))\"/>\n"
            } else {
                out += "\(indent)<outline text=\"\(escape(item.title))\">\n"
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
    }
}

// TODO: nhập OPML/Markdown → nút; Mermaid (Sugiyama trong LayoutEngine), draw.io.
