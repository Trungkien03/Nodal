import DocumentStore
import Foundation
import NodalCore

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
