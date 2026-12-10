import Foundation
import NodalCore
import SwiftData

/// Thông tin nhẹ của một canvas để duyệt thư viện mà không phải mở canvas (TDD §3.4).
@Model
public final class CanvasMeta {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var nodeCount: Int
    public var isPinned: Bool
    public var formatVersion: Int

    public var canvasID: CanvasID { CanvasID(id) }

    init(id: CanvasID, title: String, date: Date = .now) {
        self.id = id.rawValue
        self.title = title
        self.createdAt = date
        self.modifiedAt = date
        self.nodeCount = 0
        self.isPinned = false
        self.formatVersion = CanvasFolder.currentFormatVersion
    }
}

/// Thư viện canvas: metadata trong SwiftData (chỉ lưu cục bộ), nội dung trong `canvases/<id>/`.
///
/// SwiftData không bật đồng bộ CloudKit tự động; SyncEngine sẽ tự ánh xạ sang record để toàn app
/// chỉ có một cơ chế đồng bộ (TDD §3.4).
@MainActor
public final class LibraryStore {
    public let root: URL
    public let container: ModelContainer
    public var context: ModelContext { container.mainContext }

    public init(root: URL, inMemory: Bool = false) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let configuration = inMemory
            ? ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration(url: root.appending(path: "library.store"), cloudKitDatabase: .none)
        container = try ModelContainer(for: CanvasMeta.self, configurations: configuration)
        try adoptOrphanCanvases()
    }

    /// Ghim trước, rồi mới sửa gần nhất.
    public func canvases() throws -> [CanvasMeta] {
        // Bool không sắp xếp được trong SortDescriptor: ghim lên đầu sau khi lấy về.
        let byDate = try context.fetch(FetchDescriptor<CanvasMeta>(sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]))
        return byDate.filter(\.isPinned) + byDate.filter { !$0.isPinned }
    }

    public func meta(_ id: CanvasID) throws -> CanvasMeta? {
        let raw = id.rawValue
        return try context.fetch(FetchDescriptor<CanvasMeta>(predicate: #Predicate { $0.id == raw })).first
    }

    @discardableResult
    public func createCanvas(title: String = "Canvas mới") throws -> CanvasMeta {
        let meta = CanvasMeta(id: CanvasID(), title: title)
        context.insert(meta)
        try context.save()
        return meta
    }

    /// Bảo đảm có metadata cho canvas `id` (canvas tạo trên thiết bị khác, tới qua đồng bộ).
    @discardableResult
    public func ensureCanvas(_ id: CanvasID, title: String) throws -> CanvasMeta {
        if let existing = try meta(id) { return existing }
        let meta = CanvasMeta(id: id, title: title)
        context.insert(meta)
        try context.save()
        return meta
    }

    public func rename(_ meta: CanvasMeta, to title: String) throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != meta.title else { return }
        meta.title = trimmed
        try context.save()
    }

    public func togglePin(_ meta: CanvasMeta) throws {
        meta.isPinned.toggle()
        try context.save()
    }

    /// Xoá metadata và thư mục canvas. Canvas phải đã đóng.
    /// TODO: đưa vào "Đã xoá gần đây" 30 ngày thay vì xoá hẳn.
    public func delete(_ meta: CanvasMeta) throws {
        let folder = CanvasFolder(libraryRoot: root, canvas: meta.canvasID)
        context.delete(meta)
        try context.save()
        if FileManager.default.fileExists(atPath: folder.root.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: folder.root)
        }
    }

    /// Cập nhật thông tin hiển thị sau khi canvas đổi. Chỉ lưu khi giá trị thực sự khác.
    public func noteChange(_ id: CanvasID, nodeCount: Int, at date: Date = .now) throws {
        guard let meta = try meta(id), meta.nodeCount != nodeCount || date.timeIntervalSince(meta.modifiedAt) > 5 else { return }
        meta.nodeCount = nodeCount
        meta.modifiedAt = date
        try context.save()
    }

    public func open(_ meta: CanvasMeta, replica: ReplicaID) throws -> CanvasDocument {
        try CanvasDocument(libraryRoot: root, canvas: meta.canvasID, replica: replica)
    }

    /// Thư mục canvas có trên đĩa nhưng chưa có metadata (dữ liệu từ bản cũ, khôi phục…): thêm vào thư viện.
    private func adoptOrphanCanvases() throws {
        let canvases = root.appending(path: "canvases", directoryHint: .isDirectory)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: canvases.path(percentEncoded: false)) else { return }
        var adopted = false
        for name in names {
            guard let uuid = UUID(uuidString: name), try meta(CanvasID(uuid)) == nil else { continue }
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: canvases.appending(path: name).path(percentEncoded: false))
            context.insert(CanvasMeta(id: CanvasID(uuid), title: "Canvas không tên",
                                      date: attributes?[.creationDate] as? Date ?? .now))
            adopted = true
        }
        if adopted { try context.save() }
    }
}
