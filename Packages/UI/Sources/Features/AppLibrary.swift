import DocumentStore
import Foundation
import NodalCore
import SyncEngine

/// Vị trí thư viện và danh tính replica của bản cài đặt này.
///
/// TODO: chuyển sang container App Group (TDD §3.3) khi có Development Team, để widget,
/// Share Extension và App Intents đọc được.
@MainActor
enum AppLibrary {
    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Nodal", directoryHint: .isDirectory)
    }

    /// Mỗi bản cài đặt là một replica; ID giữ cố định giữa các lần mở app.
    static var replica: ReplicaID {
        let key = "nodal.replicaID", defaults = UserDefaults.standard
        if let s = defaults.string(forKey: key), let uuid = UUID(uuidString: s) { return ReplicaID(uuid) }
        let id = ReplicaID()
        defaults.set(id.rawValue.uuidString, forKey: key)
        return id
    }
}

/// Dịch vụ dùng chung của app: thư viện, pool document (màn hình sửa và đồng bộ dùng chung một
/// document mỗi canvas), đồng bộ iCloud.
@MainActor
final class AppServices {
    let library: LibraryStore
    let replica: ReplicaID
    let documents: DocumentPool
    let cloud: CloudSync?
    private var uploadTasks: [CanvasID: Task<Void, Never>] = [:]

    static let remoteCanvasTitle = "Canvas từ iCloud"

    init(library: LibraryStore, replica: ReplicaID) {
        self.library = library
        self.replica = replica
        let title = Self.remoteCanvasTitle
        let documents = DocumentPool { [library] id in
            try await MainActor.run {
                let meta = try library.ensureCanvas(id, title: title)
                return try library.open(meta, replica: replica)
            }
        }
        self.documents = documents
        cloud = Self.cloudContainerID.map { container in
            CloudSync(containerIdentifier: container, stateURL: library.root.appending(path: "cloudkit-state.json"),
                      replica: replica, documents: documents) { [library] id in
                try await MainActor.run { _ = try library.ensureCanvas(id, title: title) }
            }
        }
    }

    /// `iCloud.<bundle ID>`; nil khi chạy không có bundle (preview, test) hoặc đã tắt bằng
    /// `defaults write <bundle ID> nodal.disableCloudSync -bool YES`.
    static var cloudContainerID: String? {
        guard let bundle = Bundle.main.bundleIdentifier, !bundle.isEmpty,
              Bundle.main.bundleURL.pathExtension == "app",
              !UserDefaults.standard.bool(forKey: "nodal.disableCloudSync") else { return nil }
        return "iCloud.\(bundle)"
    }

    /// Khởi động đồng bộ và xếp hàng outbox của mọi canvas (op làm offline từ lần trước).
    func startSync() {
        guard let cloud else { return }
        let ids = ((try? library.canvases()) ?? []).map(\.canvasID)
        Task {
            await cloud.start()
            for id in ids { await cloud.scheduleUpload(id) }
        }
    }

    /// Canvas vừa đổi: gửi sau 1 giây yên lặng (gộp nhiều thay đổi liên tiếp).
    func canvasDidChange(_ id: CanvasID) {
        guard let cloud else { return }
        uploadTasks[id]?.cancel()
        uploadTasks[id] = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await cloud.scheduleUpload(id)
        }
    }
}
