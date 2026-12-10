import Foundation
import Geometry
import NodalCore
import NodalCRDT
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Bản sao của các đối tượng (sao chép / dán / nhân bản), độc lập với state nguồn.
struct ClipboardPayload: Codable, Sendable {
    struct Object: Codable, Sendable {
        var id: ObjectID
        var kind: ObjectKind
        var fields: [String: FieldValue]
        var body: String?
    }

    var objects: [Object]

    static let pasteboardType = "com.trungkien.nodal.objects"

    /// Gom `ids` (nút, nét, connector). Connector có đầu gắn vào nút ngoài vùng chép thì đầu đó thành điểm tự do.
    init(_ ids: Set<ObjectID>, state: CanvasState, paths: (ObjectID) -> [Point]?) {
        let skip: Set<Field> = [.isDeleted, .orderKey, .page, .layer]
        let ordered = state.liveObjects.filter(ids.contains)
        objects = ordered.compactMap { id in
            guard let kind = state.kind(of: id), let record = state.objects[id] else { return nil }
            var fields: [String: FieldValue] = [:]
            for (field, register) in record.fields where !skip.contains(field) { fields[field.rawValue] = register.value }
            if kind == .edge, let path = paths(id), let first = path.first, let last = path.last {
                for (objectField, pointField, p) in [(Field.source, Field.sourcePoint, first), (.target, .targetPoint, last)] {
                    if case let .object(o?)? = fields[objectField.rawValue], ids.contains(o) { continue }
                    fields[objectField.rawValue] = .object(nil)
                    fields[pointField.rawValue] = .doubles([p.x, p.y])
                }
            }
            if case let .object(parent?)? = fields[Field.parent.rawValue], !ids.contains(parent) {
                fields[Field.parent.rawValue] = nil
            }
            let body = state.text(.body, of: id)
            return Object(id: id, kind: kind, fields: fields, body: body.isEmpty ? nil : body)
        }
    }

    var isEmpty: Bool { objects.isEmpty }

    /// Văn bản thuần (tiêu đề từng dòng) cho app khác.
    var plainText: String {
        objects.compactMap { o -> String? in
            if case let .string(t)? = o.fields[Field.title.rawValue], !t.isEmpty { return t }
            return nil
        }.joined(separator: "\n")
    }

    // MARK: Bảng tạm hệ thống

    func write() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        #if canImport(AppKit)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(data, forType: NSPasteboard.PasteboardType(Self.pasteboardType))
        pb.setString(plainText, forType: .string)
        #else
        UIPasteboard.general.items = [[Self.pasteboardType: data, "public.utf8-plain-text": plainText]]
        #endif
    }

    static func read() -> ClipboardPayload? {
        #if canImport(AppKit)
        let data = NSPasteboard.general.data(forType: NSPasteboard.PasteboardType(pasteboardType))
        #else
        let data = UIPasteboard.general.data(forPasteboardType: pasteboardType)
        #endif
        return data.flatMap { try? JSONDecoder().decode(ClipboardPayload.self, from: $0) }
    }
}

/// Dán: ID mới, dời `offset`, nối lại cha / hai đầu / nhóm trong phạm vi bản dán.
struct PasteObjects: Command {
    var payload: ClipboardPayload
    var offset: Point
    var name: String
    /// ID cũ → mới (biết trước để chọn bản dán).
    let mapping: [ObjectID: ObjectID]

    init(_ payload: ClipboardPayload, offset: Point, name: String = "Dán") {
        self.payload = payload
        self.offset = offset
        self.name = name
        mapping = Dictionary(uniqueKeysWithValues: payload.objects.map { ($0.id, ObjectID()) })
    }

    func makeOperations(on state: CanvasState, into b: inout OperationBuilder) throws {
        var key = state.liveObjects.last.map(state.orderKey(of:))
        var groups: [ObjectID: ObjectID] = [:]
        for o in payload.objects {
            let id = mapping[o.id]!
            b.create(id, o.kind)
            for (name, value) in o.fields.sorted(by: { $0.key < $1.key }) {
                let field = Field(rawValue: name)
                var v = value
                switch (field, value) {
                case (.frame, let .doubles(f)) where f.count == 4:
                    v = .doubles([f[0] + offset.x, f[1] + offset.y, f[2], f[3]])
                case (.sourcePoint, let .doubles(p)), (.targetPoint, let .doubles(p)):
                    v = .doubles([p[0] + offset.x, p[1] + offset.y])
                case (.source, let .object(x?)), (.target, let .object(x?)), (.parent, let .object(x?)):
                    v = .object(mapping[x])
                case (.group, let .object(g?)):
                    if groups[g] == nil { groups[g] = ObjectID() }
                    v = .object(groups[g])
                default: break
                }
                b.set(id, field, v)
            }
            key = FractionalIndex.between(key, nil, jitter: b.replica.jitter)
            b.set(id, .orderKey, .string(key!))
            if let body = o.body, let op = TextCRDT().makeInsert(body, at: 0, replica: b.replica, nextSeq: 0) {
                b.text(id, .body, op)
            }
        }
    }
}
