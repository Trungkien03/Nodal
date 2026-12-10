import DocumentStore
import Foundation
import Geometry
import ImageIO
import Metal
import NodalCore
import NodalCRDT
import RenderEngine
import Testing
@testable import CanvasUI

@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct TemplateTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-ui-\(UUID().uuidString)")

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 2000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    @Test(arguments: CanvasTemplate.all)
    func templateContentIsWellFormed(_ template: CanvasTemplate) {
        let state = template.previewState()
        let live = state.liveObjects
        #expect(live.isEmpty == (template.kind == .blank))
        for id in live {
            if state.kind(of: id) == .edge {
                // Mỗi đầu gắn vào khối còn sống hoặc là điểm tự do.
                for (object, point) in [(Field.source, Field.sourcePoint), (.target, .targetPoint)] {
                    if case let .object(o?)? = state.value(object, of: id) {
                        #expect(state.isLive(o))
                    } else {
                        #expect(state.value(point, of: id) != nil)
                    }
                }
            } else {
                #expect(state.frame(of: id) != nil)
                // Khối dạng ký hiệu (cổng, kích hoạt, trạng thái đầu/cuối) không cần chữ.
                let symbolic = Stencil(state.kind(of: id))?.defaultTitle.isEmpty ?? false
                #expect(symbolic || !(state.title(of: id) ?? "").isEmpty)
            }
        }
        if template.kind != .blank { #expect(TemplateThumbnails.image(for: template) != nil) }
    }

    @Test func applyTemplateIsOneUndoStepAndContainerDragsItsContents() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: CanvasID(), replica: ReplicaID())
        let editor = try #require(await CanvasEditor(document: doc))
        editor.session.camera.viewportSize = Size(width: 1400, height: 900)
        editor.apply(CanvasTemplate(kind: .kanban))
        try await waitUntil { editor.state.liveObjects.count == 9 }

        // Kéo cột "Cần làm" (vùng chứa): ba thẻ trong cột đi theo, cột khác đứng yên.
        let column = try #require(editor.state.liveObjects.first { editor.state.title(of: $0) == "Cần làm" })
        let card = try #require(editor.state.liveObjects.first { editor.state.title(of: $0) == "Viết đặc tả" })
        let other = try #require(editor.state.liveObjects.first { editor.state.title(of: $0) == "Họp khởi động" })
        let cardX = try #require(editor.state.frame(of: card)).x, otherX = try #require(editor.state.frame(of: other)).x
        let f = try #require(editor.state.frame(of: column))
        let grip = Point(f.x + 40, f.y + f.w - 20) // chỗ trống trong cột
        #expect(editor.pointerDown(at: grip, clickCount: 1, extend: false))
        editor.pointerUp(at: grip + Point(0, 120))
        try await waitUntil { editor.state.frame(of: card)?.y == -130 - 45 + 40 + 120 - 40 }
        #expect(editor.state.frame(of: card)?.x == cardX)
        #expect(editor.state.frame(of: other)?.x == otherX)

        editor.undo() // hoàn tác kéo
        editor.undo() // hoàn tác cả mẫu
        try await waitUntil { editor.state.liveObjects.isEmpty }
    }

    /// Ảnh mọi mẫu (Metal) để xem bằng mắt: `NODAL_SNAPSHOT=/thư/mục`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NODAL_SNAPSHOT"] != nil))
    func templateSnapshots() throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NODAL_SNAPSHOT"]!)
        let renderer = try #require(CanvasRenderer())
        renderer.grid = .init()
        renderer.clearColor = MTLClearColor(red: 0.973, green: 0.976, blue: 0.988, alpha: 1)
        for t in CanvasTemplate.all where t.kind != .blank {
            var scene = SceneBuilder()
            scene.rebuild(t.previewState(), selection: [])
            renderer.setDisplayList(scene.list)
            let bounds = try #require(scene.list.bounds)
            var camera = Camera.fitting(bounds, in: Size(width: 1200, height: 800), padding: 60)
            camera.zoom = min(camera.zoom, 1)
            let image = try #require(RenderBenchmark.snapshot(renderer: renderer, camera: camera, scale: 1))
            let dest = try #require(CGImageDestinationCreateWithURL(dir.appending(path: "\(t.id).png") as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(dest, image, nil)
            #expect(CGImageDestinationFinalize(dest))
            // Bản xuất PNG (Core Graphics) để so với ảnh Metal.
            SymbolImages.install()
            let png = try #require(DisplayListExport.png(scene.list, scale: 1))
            try png.write(to: dir.appending(path: "\(t.id)-export.png"))
        }
    }
}
