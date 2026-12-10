#if os(macOS)
import AppKit
import DocumentStore
import Foundation
import Geometry
import Metal
import NodalCore
import NodalCRDT
import SwiftUI
import Testing
@testable import CanvasUI

/// Mô tả Markdown của khối: bộ đọc, ngăn kéo, checklist, mẫu lộ trình.
@MainActor
struct DescriptionTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-ui-\(UUID().uuidString)")

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 2000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    @Test func parserReadsBlocksTablesTasksAndCallouts() throws {
        let source = """
        # Tiêu đề
        Đoạn **đậm** và *nghiêng*
        nối dòng.

        - [ ] việc 1
        - [x] việc 2
          - con
        1. một
        2) hai

        | A | B |
        | :-: | --: |
        | 1 | 2 \\| 3 |

        > [!TIP]
        > mẹo

        ```swift
        let x = 1
        ```
        ---
        """
        let blocks = MarkdownParser.parse(source).map(\.kind)
        #expect(blocks[0] == .heading(level: 1, text: "Tiêu đề"))
        #expect(blocks[1] == .paragraph("Đoạn **đậm** và *nghiêng* nối dòng."))
        #expect(blocks[2] == .listItem(indent: 0, marker: .task(false), text: "việc 1"))
        #expect(blocks[3] == .listItem(indent: 0, marker: .task(true), text: "việc 2"))
        #expect(blocks[4] == .listItem(indent: 1, marker: .bullet, text: "con"))
        #expect(blocks[5] == .listItem(indent: 0, marker: .number(1), text: "một"))
        #expect(blocks[6] == .listItem(indent: 0, marker: .number(2), text: "hai"))
        #expect(blocks[7] == .table(header: ["A", "B"], alignments: [.center, .trailing], rows: [["1", "2 | 3"]]))
        #expect(blocks[8] == .quote("mẹo", callout: .tip))
        #expect(blocks[9] == .code("let x = 1", language: "swift"))
        #expect(blocks[10] == .rule)
    }

    @Test func togglingTasksAndProgress() {
        let source = "- [ ] a\n- [x] b\n- c"
        #expect(MarkdownParser.taskProgress(source) == (1, 2))
        let toggled = MarkdownParser.toggleTask(in: source, line: 0)
        #expect(toggled == "- [x] a\n- [x] b\n- c")
        #expect(MarkdownParser.toggleTask(in: toggled, line: 1) == "- [x] a\n- [ ] b\n- c")
    }

    @Test func roadmapTemplateHasDescribedNodesForEveryMonth() {
        let state = CanvasTemplate(kind: .iosStaffRoadmap).previewState()
        let titles = state.liveObjects.compactMap { state.title(of: $0) }
        for month in 1 ... 12 { #expect(titles.contains { $0.hasPrefix("Tháng \(month) ·") }) }
        let described = state.liveObjects.filter { !state.text(.body, of: $0).isEmpty }
        #expect(described.count >= 25)
        // Mọi mô tả đều đọc được thành khối, và có checklist để theo dõi tiến độ.
        let total = described.map { MarkdownParser.taskProgress(state.text(.body, of: $0)).total }.reduce(0, +)
        #expect(total > 60)
        for id in described { #expect(!MarkdownParser.parse(state.text(.body, of: id)).isEmpty) }
    }

    @Test func flutterRoadmapTemplateCoversEveryPhaseAndChecklist() {
        let state = CanvasTemplate(kind: .flutterRoadmap).previewState()
        let titles = state.liveObjects.compactMap { state.title(of: $0) }
        for phase in 1 ... 6 { #expect(titles.contains { $0.hasPrefix("Phase \(phase) ·") }) }
        let checklist = try? #require(state.liveObjects.first { state.title(of: $0)?.hasPrefix("Flutter competency") == true })
        #expect(checklist.map { MarkdownParser.taskProgress(state.text(.body, of: $0)) } ?? (0, 0) == (0, 17))
        let described = state.liveObjects.filter { !state.text(.body, of: $0).isEmpty }
        #expect(described.count >= 20)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func badgeOpensDrawerAndTaskToggleEditsDescription() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: CanvasID(), replica: ReplicaID())
        let editor = try #require(await CanvasEditor(document: doc))
        editor.session.camera.viewportSize = Size(width: 1200, height: 800)
        editor.session.camera.center = .zero
        editor.add(.process, at: Point(0, 0))
        try await waitUntil { editor.state.liveObjects.count == 1 }
        let id = editor.state.liveObjects[0]
        #expect(editor.descriptionField(of: id) == .body)
        editor.editText(id, field: .body, from: "", to: "# Việc\n- [ ] học Actor\n- [ ] viết ADR")
        try await waitUntil { editor.pendingTextEdits == 0 && !editor.descriptionText(of: id).isEmpty }
        editor.select([])

        // Huy hiệu ở góc dưới phải: bấm vào mở ngăn kéo mô tả.
        let f = try #require(editor.scene.frame(of: id))
        let badge = editor.descriptionBadgeCenter(f)
        #expect(editor.pointerMoved(to: badge) == .pointingHand)
        _ = editor.pointerDown(at: badge, clickCount: 1, extend: false)
        #expect(editor.descriptionPanel == id)
        #expect(editor.selection == [id])

        editor.toggleTask(atLine: 2, of: id)
        try await waitUntil { editor.taskProgress(of: id) == (1, 2) }
        #expect(editor.descriptionText(of: id).contains("- [x] viết ADR"))

        // Mở bình luận thì đóng mô tả (cùng chỗ bên phải).
        editor.showsComments = true
        #expect(editor.descriptionPanel == nil)

        // Lớp UML: thân là thuộc tính/phương thức, nên mô tả nằm ở trường riêng.
        editor.add(.umlClass, at: Point(400, 0))
        try await waitUntil { editor.state.liveObjects.count == 2 }
        let cls = try #require(editor.state.liveObjects.first { $0 != id })
        #expect(editor.descriptionField(of: cls) == .description)
    }

    /// Ảnh xem thử phần hiển thị Markdown (chạy với NODAL_SNAPSHOT=<thư mục>).
    @Test(arguments: [("markdown", RoadmapText.goal + "\n\n" + RoadmapText.phases[0].months[0].text, MarkdownTheme.standard),
                      ("markdown-code", RoadmapText.starter, MarkdownTheme.document)])
    func markdownRendersToImage(_ name: String, _ source: String, _ theme: MarkdownTheme) throws {
        let view = MarkdownView(source: source, theme: theme)
            .padding(16).frame(width: 460).background(Color.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.nsImage)
        #expect(image.size.height > 300)
        if let dir = ProcessInfo.processInfo.environment["NODAL_SNAPSHOT"], let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: dir).appending(path: "\(name).png"))
        }
    }
}
#endif
