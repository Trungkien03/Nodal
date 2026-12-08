import Foundation
import NodalCore

/// Bố cục thư mục của một canvas trong App Group (TDD §3.3).
///
///     canvases/<CanvasID>/
///     ├── manifest.json   ├── state.sqlite   ├── oplog/
///     ├── assets/         ├── versions/      └── preview.png
public struct CanvasFolder: Sendable, Hashable {
    public static let currentFormatVersion = 1

    public let root: URL

    public init(libraryRoot: URL, canvas: CanvasID) {
        root = libraryRoot
            .appending(path: "canvases", directoryHint: .isDirectory)
            .appending(path: canvas.description, directoryHint: .isDirectory)
    }

    public var manifest: URL { root.appending(path: "manifest.json") }
    public var snapshot: URL { root.appending(path: "state.sqlite") }
    public var opLog: URL { root.appending(path: "oplog", directoryHint: .isDirectory) }
    public var assets: URL { root.appending(path: "assets", directoryHint: .isDirectory) }
    public var versions: URL { root.appending(path: "versions", directoryHint: .isDirectory) }
    public var preview: URL { root.appending(path: "preview.png") }
}

// TODO: DocumentActor (một actor cho mỗi canvas đang mở), OpLogWriter (segment + CRC32,
// fsync ≤ 1 s), SnapshotStore, migration Snapshot(vN) → Snapshot(vN+1).
