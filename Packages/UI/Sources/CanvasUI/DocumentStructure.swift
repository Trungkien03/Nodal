import Foundation
import Geometry
import NodalCore
import NodalCRDT

/// Trang và lớp của tài liệu, suy từ state.
///
/// Quy ước: đối tượng không có trường `page` thuộc trang đầu; không có `layer` thuộc lớp mặc định
/// (lớp dưới cùng) của trang. Tài liệu chưa có đối tượng `.page` nào có một trang ngầm định.
struct DocumentStructure {
    let state: CanvasState
    /// Trang theo thứ tự (rỗng = một trang ngầm định).
    let pages: [ObjectID]

    init(_ state: CanvasState) {
        self.state = state
        pages = state.liveObjects.filter { state.kind(of: $0) == .page }
    }

    var firstPage: ObjectID? { pages.first }

    /// Trang thật của đối tượng (nil = trang đầu).
    func page(of id: ObjectID) -> ObjectID? {
        if case let .object(p?)? = state.value(.page, of: id), pages.contains(p) { return p }
        return firstPage
    }

    func layer(of id: ObjectID) -> ObjectID? {
        if case let .object(l?)? = state.value(.layer, of: id), state.isLive(l) { return l }
        return nil
    }

    func belongs(_ id: ObjectID, to page: ObjectID?) -> Bool {
        self.page(of: id) == (page ?? firstPage)
    }

    /// Lớp của trang theo thứ tự vẽ (không gồm lớp mặc định).
    func layers(on page: ObjectID?) -> [ObjectID] {
        state.liveObjects.filter { state.kind(of: $0) == .layer && belongs($0, to: page) }
    }

    func isHidden(layer: ObjectID?) -> Bool {
        guard let layer else { return false }
        if case .bool(true)? = state.value(.hidden, of: layer) { return true }
        return false
    }

    func isLocked(_ id: ObjectID) -> Bool {
        if case .bool(true)? = state.value(.locked, of: id) { return true }
        if let l = layer(of: id), case .bool(true)? = state.value(.locked, of: l) { return true }
        return false
    }

    /// Đối tượng vẽ được của trang, theo z-order: lớp mặc định trước, rồi các lớp theo thứ tự.
    func drawable(on page: ObjectID?) -> [ObjectID] {
        let order = [nil] + layers(on: page).map(Optional.some)
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        var out: [(rank: Int, seq: Int, id: ObjectID)] = []
        for (seq, id) in state.liveObjects.enumerated() {
            switch state.kind(of: id) {
            case .page?, .layer?, .comment?: continue
            default: break
            }
            guard belongs(id, to: page) else { continue }
            let l = layer(of: id)
            guard !isHidden(layer: l), let r = rank[l] else { continue }
            out.append((r, seq, id))
        }
        return out.sorted { ($0.rank, $0.seq) < ($1.rank, $1.seq) }.map(\.id)
    }

    /// Bình luận gốc (không phải trả lời) của trang.
    func comments(on page: ObjectID?) -> [ObjectID] {
        state.liveObjects.filter {
            state.kind(of: $0) == .comment && belongs($0, to: page) && state.value(.parent, of: $0).flatMap(objectValue) == nil
        }
    }

    func replies(to comment: ObjectID) -> [ObjectID] {
        state.liveObjects.filter { state.kind(of: $0) == .comment && state.value(.parent, of: $0).flatMap(objectValue) == comment }
    }

    func commentTarget(_ comment: ObjectID) -> ObjectID? {
        state.value(.target, of: comment).flatMap(objectValue)
    }

    private func objectValue(_ v: FieldValue) -> ObjectID? {
        if case let .object(o) = v { return o }
        return nil
    }
}
