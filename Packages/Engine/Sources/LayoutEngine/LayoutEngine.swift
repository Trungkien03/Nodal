import Geometry
import NodalCore

/// Thuật toán bố cục. Kết quả là dữ liệu dẫn xuất, không ghi vào log (TDD §7).
public protocol LayoutAlgorithm: Sendable {
    associatedtype Input: Sendable
    func layout(_ input: Input) -> [ObjectID: Rect]
}

// TODO: TidyTree (Walker/van der Ploeg), Radial, Fishbone, Sugiyama (Mermaid),
// định tuyến connector trực giao (A* trên visibility graph thưa).
