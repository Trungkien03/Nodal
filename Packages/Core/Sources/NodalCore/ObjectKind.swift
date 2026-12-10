/// Loại đối tượng trên canvas. Thuộc tính cụ thể nằm trong các trường LWW (TDD §3.2).
public enum ObjectKind: Sendable, Codable, Hashable {
    case shape(stencil: String)
    case mindmapNode
    case edge
    case frame
    case sticky
    case text
    case ink
    case image
    /// Trang của tài liệu nhiều trang.
    case page
    /// Lớp trong một trang.
    case layer
    /// Bình luận gắn vào đối tượng (`target`), trả lời là bình luận có `parent`.
    case comment
}
