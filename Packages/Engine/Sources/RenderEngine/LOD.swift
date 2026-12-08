/// Mức chi tiết theo zoom (TDD §4.4).
public enum LODTier: String, Sendable, CaseIterable, Comparable {
    /// < 15%: chỉ khối màu và đường nối, không text, không mũi tên, không viền.
    case minimal
    /// 15–30%: shape + tiêu đề; ẩn nhãn connector, icon nhỏ.
    case reduced
    /// ≥ 30%: đầy đủ.
    case full

    public init(zoom: Double) {
        self = zoom >= 0.30 ? .full : zoom >= 0.15 ? .reduced : .minimal
    }

    var showsText: Bool { self != .minimal }
    var showsArrows: Bool { self != .minimal }
    var showsStrokes: Bool { self != .minimal }

    public static func < (a: LODTier, b: LODTier) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}
