import DocumentStore
import Foundation
import NodalCore

/// Vị trí thư viện và danh tính replica của thiết bị này.
///
/// TODO: chuyển sang container App Group (TDD §3.3) khi có Development Team; thêm SwiftData
/// cho danh sách canvas (CanvasMeta). Tạm thời: một canvas mặc định trong Application Support.
@MainActor
enum Library {
    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Nodal", directoryHint: .isDirectory)
    }

    /// Mỗi bản cài đặt là một replica; ID giữ cố định giữa các lần mở app.
    static var replica: ReplicaID { storedID(key: "nodal.replicaID") }
    static var defaultCanvas: CanvasID { storedID(key: "nodal.defaultCanvasID") }

    private static func storedID<Tag>(key: String) -> Identifier<Tag> {
        let defaults = UserDefaults.standard
        if let s = defaults.string(forKey: key), let uuid = UUID(uuidString: s) { return Identifier(uuid) }
        let id = Identifier<Tag>()
        defaults.set(id.rawValue.uuidString, forKey: key)
        return id
    }

    static func openDefaultCanvas() throws -> CanvasDocument {
        try CanvasDocument(libraryRoot: root, canvas: defaultCanvas, replica: replica)
    }
}
