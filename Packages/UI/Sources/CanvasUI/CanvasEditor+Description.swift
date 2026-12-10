import Foundation
import Geometry
import NodalCore
import NodalCRDT

/// Mô tả Markdown của khối: đọc, sửa, đánh dấu checklist, mở ngăn kéo bên phải.
extension CanvasEditor {
    /// Trường chứa mô tả. Khối thường: `body` (cũng là ghi chú, xuất OPML và tìm kiếm được).
    /// Khối có phần thân riêng (lớp UML, CRC, bảng ERD, trạng thái…): `description`.
    public func descriptionField(of id: ObjectID) -> Field {
        hasBody(id) ? .description : .body
    }

    public func descriptionText(of id: ObjectID) -> String {
        state.text(descriptionField(of: id), of: id)
    }

    /// Mở ngăn kéo mô tả của `id` (chọn luôn khối đó).
    public func openDescription(_ id: ObjectID) {
        commitEditing()
        optionsMenu = nil
        if !selection.contains(id) { selection = [id] }
        descriptionPanel = id
        rebuild()
    }

    public func closeDescription() {
        descriptionPanel = nil
        updateOverlay()
    }

    /// Bấm checklist trong mô tả: đổi `[ ]` ↔ `[x]` ở dòng đó.
    public func toggleTask(atLine line: Int, of id: ObjectID) {
        let field = descriptionField(of: id)
        let old = state.text(field, of: id)
        let new = MarkdownParser.toggleTask(in: old, line: line)
        guard new != old else { return }
        run(EditText(id, field: field, from: old, to: new))
    }

    /// Tiến độ checklist trong mô tả (đã xong, tổng).
    public func taskProgress(of id: ObjectID) -> (done: Int, total: Int) {
        MarkdownParser.taskProgress(descriptionText(of: id))
    }

    /// Tâm huy hiệu mô tả: trong khối, sát góc dưới phải (tránh tay nắm đổi kích thước ở đúng góc).
    func descriptionBadgeCenter(_ f: Rect) -> Point {
        let px = 1 / session.camera.zoom
        return Point(f.maxX - 16 * px, f.maxY - 16 * px)
    }
}
