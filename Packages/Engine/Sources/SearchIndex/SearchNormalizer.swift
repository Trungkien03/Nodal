import Foundation

/// Chuẩn hoá chuỗi để tìm không dấu: "Đường đi" → "duong di".
/// Khớp với tokenizer FTS5 `unicode61 remove_diacritics 2` cộng thêm gập đ → d (TDD §7).
public enum SearchNormalizer {
    public static func fold(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
    }
}

// TODO: SQLite FTS5 index, Core Spotlight (CSSearchableIndex), deep link nodal://canvas/<id>/node/<id>.
