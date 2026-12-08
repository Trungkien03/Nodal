import Foundation
import NodalCore
import NodalCRDT
import Testing
@testable import DocumentStore

@MainActor
struct LibraryStoreTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal library \(UUID().uuidString)")

    @Test func createRenamePinAndOrder() throws {
        let library = try LibraryStore(root: root, inMemory: true)
        let a = try library.createCanvas(title: "A")
        let b = try library.createCanvas(title: "B")
        #expect(try library.canvases().map(\.title) == ["B", "A"]) // mới sửa nhất lên đầu
        try library.togglePin(a)
        try library.rename(a, to: "  Kế hoạch quý  ")
        #expect(try library.canvases().map(\.title) == ["Kế hoạch quý", "B"]) // ghim lên đầu
        try library.rename(b, to: "   ")
        #expect(b.title == "B") // tên rỗng bị bỏ qua
    }

    @Test func deleteRemovesFolder() async throws {
        let library = try LibraryStore(root: root, inMemory: true)
        let meta = try library.createCanvas()
        let doc = try library.open(meta, replica: ReplicaID())
        try await doc.perform(CreateNode(frame: [0, 0, 1, 1], title: "x"))
        try await doc.close()
        let folder = CanvasFolder(libraryRoot: root, canvas: meta.canvasID).root
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))

        try library.delete(meta)
        #expect(try library.canvases().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }

    @Test func adoptsCanvasFoldersWithoutMetadata() async throws {
        let id = CanvasID()
        let doc = try CanvasDocument(libraryRoot: root, canvas: id, replica: ReplicaID())
        try await doc.close()

        let library = try LibraryStore(root: root, inMemory: true)
        #expect(try library.canvases().map(\.canvasID) == [id])
    }

    @Test func persistsAcrossLaunches() throws {
        do {
            let library = try LibraryStore(root: root)
            try library.createCanvas(title: "Lưu lại")
        }
        let reopened = try LibraryStore(root: root)
        #expect(try reopened.canvases().map(\.title) == ["Lưu lại"])
    }
}
