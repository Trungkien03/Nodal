import Foundation
import NodalCRDT

/// Phần không phụ thuộc UIKit/AppKit của ô soạn ghi chú: quyết định khi nào gửi lần sửa của người
/// dùng và vá văn bản từ document vào ô soạn thảo thế nào để giữ con trỏ.
struct NoteTextSync {
    /// Văn bản ứng với lần sửa đã gửi gần nhất (gốc của lần sửa kế tiếp).
    private(set) var base = ""

    /// Một lần vá trên ô soạn thảo, theo đơn vị UTF-16 (`NSRange`) như TextKit.
    struct Patch: Equatable {
        var range: NSRange
        var replacement: String

        /// Dời vị trí con trỏ/vùng chọn qua lần vá: trước vùng vá giữ nguyên, sau vùng vá dịch theo,
        /// trong vùng vá về cuối phần mới.
        func map(_ selection: NSRange) -> NSRange {
            let inserted = (replacement as NSString).length
            func map(_ p: Int) -> Int {
                if p <= range.location { return p }
                if p >= NSMaxRange(range) { return p + inserted - range.length }
                return range.location + inserted
            }
            let lo = map(selection.location), hi = max(lo, map(NSMaxRange(selection)))
            return NSRange(location: lo, length: hi - lo)
        }
    }

    /// Nạp lại toàn bộ (đổi sang nút khác).
    mutating func reset(_ text: String) { base = text }

    /// Người dùng vừa sửa ô soạn thảo. Trả về cặp (gốc, mới) cần gửi, hoặc nil khi chưa nên gửi:
    /// không đổi gì, hoặc bộ gõ đang giữ chữ tạm (Telex/marked text) — gửi khi chữ đã chốt.
    mutating func userEdited(_ text: String, composing: Bool) -> (from: String, to: String)? {
        guard !composing, text != base else { return nil }
        defer { base = text }
        return (base, text)
    }

    /// Văn bản trong document đổi (op từ máy khác). Trả về lần vá cho ô soạn thảo, hoặc nil khi chưa
    /// nên vá: còn lần sửa đang gửi, bộ gõ đang giữ chữ tạm, hoặc ô có chữ chưa gửi. Các lần sau sẽ vá.
    mutating func remoteChanged(view: String, stored: String, pendingEdits: Int, composing: Bool) -> Patch? {
        guard pendingEdits == 0, !composing, view == base, stored != view,
              let change = TextChange.between(view, stored) else { return nil }
        base = stored
        let lo = view.index(view.startIndex, offsetBy: change.range.lowerBound)
        let hi = view.index(lo, offsetBy: change.range.count)
        return Patch(range: NSRange(lo ..< hi, in: view), replacement: change.replacement)
    }
}
