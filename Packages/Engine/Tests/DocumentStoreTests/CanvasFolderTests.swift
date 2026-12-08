import Foundation
import NodalCore
import Testing
@testable import DocumentStore

@Test func canvasFolderLayout() {
    let id = CanvasID()
    let folder = CanvasFolder(libraryRoot: URL(filePath: "/lib"), canvas: id)
    #expect(folder.manifest.path() == "/lib/canvases/\(id)/manifest.json")
    #expect(folder.opLog.lastPathComponent == "oplog")
}
