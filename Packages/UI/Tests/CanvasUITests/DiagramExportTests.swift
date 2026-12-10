import DocumentStore
import Foundation
import Geometry
import NodalCore
import NodalCRDT
import RenderEngine
import Testing
@testable import CanvasUI

@MainActor
struct DiagramExportTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "nodal-ui-\(UUID().uuidString)")

    func model(_ kind: CanvasTemplate.Kind) -> DiagramModel {
        let state = CanvasTemplate(kind: kind).previewState()
        return DiagramModel(state: state, objects: state.liveObjects, title: "Mẫu")
    }

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 2000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    @Test func classDiagramKeepsUMLRelationsInPlantUMLMermaidAndDrawIO() {
        let m = model(.umlClass)
        #expect(m.family == .classes)
        let puml = PlantUML.make(m)
        #expect(puml.hasPrefix("@startuml"))
        #expect(puml.contains("abstract class \"TaiKhoan\""))
        #expect(puml.contains("interface \"IThanhToan\""))
        #expect(puml.contains("--|>"))   // kế thừa
        #expect(puml.contains("..|>"))   // hiện thực hoá
        #expect(puml.contains("*--"))    // cấu thành
        let mermaid = Mermaid.make(m)
        #expect(mermaid.hasPrefix("classDiagram"))
        #expect(mermaid.contains("<<interface>>"))
        #expect(mermaid.contains("..|>"))
        let drawio = DrawIO.make(m)
        #expect(drawio.contains("<mxfile"))
        #expect(drawio.contains("endArrow=block;endFill=0;"))
        #expect(drawio.contains("startArrow=diamondThin;startFill=1;"))
        #expect((try? XMLDocument(xmlString: drawio)) != nil)
    }

    @Test func sequenceDiagramOrdersMessagesAndKeepsAltElse() throws {
        let m = model(.sequence)
        #expect(m.family == .sequence)
        let (participants, messages, fragments) = m.sequence
        #expect(participants.map(\.title) == [":GiaoDien", ":BoDieuKhien", ":DonHang", ":CSDL"])
        #expect(messages.first?.label == "datHang(gioHang)")
        #expect(messages.contains { $0.label == "ok" && $0.dashed })
        let alt = try #require(fragments.first)
        #expect(alt.elses.count == 1)
        #expect(alt.elses.first?.guardText == "[thất bại]")
        let puml = PlantUML.make(m)
        let lines = puml.split(separator: "\n").map(String.init)
        let altLine = try #require(lines.firstIndex { $0.hasPrefix("alt") })
        let elseLine = try #require(lines.firstIndex { $0.hasPrefix("else") })
        let end = try #require(lines.firstIndex { $0 == "end" })
        #expect(altLine < elseLine && elseLine < end)
        #expect(Mermaid.make(m).hasPrefix("sequenceDiagram"))
    }

    @Test func stateAndUseCaseDiagrams() {
        let state = PlantUML.make(model(.stateMachine))
        #expect(state.contains("[*] --> "))
        #expect(state.contains(" --> [*]"))
        #expect(state.contains(": entry / guiEmail()"))
        #expect(Mermaid.make(model(.stateMachine)).hasPrefix("stateDiagram-v2"))
        let useCase = PlantUML.make(model(.useCase))
        #expect(useCase.contains("actor \"Khách hàng\""))
        #expect(useCase.contains("usecase \"Đặt hàng\""))
        #expect(useCase.contains("..> ") && useCase.contains(": «include»"))
    }

    @Test(arguments: CanvasExportFormat.allCases)
    func everyFormatExports(_ format: CanvasExportFormat) async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: CanvasID(), replica: ReplicaID())
        let editor = try #require(await CanvasEditor(document: doc))
        editor.apply(CanvasTemplate(kind: .flowchart))
        try await waitUntil { !editor.state.liveObjects.isEmpty }
        let data = try #require(editor.export(format, title: "Lưu đồ"))
        #expect(!data.isEmpty)
        switch format {
        case .png, .pngTransparent: #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        case .jpeg: #expect(data.starts(with: [0xFF, 0xD8]))
        case .json:
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            #expect(object?["format"] as? String == "nodal.diagram")
            #expect((object?["nodes"] as? [Any])?.isEmpty == false)
        case .mermaid: #expect(String(decoding: data, as: UTF8.self).hasPrefix("flowchart LR"))
        default: break
        }
    }

    @Test func tableBodyFitsAndEmptySectionsAreAllowed() {
        #expect(Decorations.sections("--\n+ doA()") == ["", "+ doA()"])
        #expect(Decorations.sections("- a\n--\n+ b()") == ["- a", "+ b()"])
        let tall = Decorations.fittedHeight(.umlClass, title: "A", body: "- a\n- b\n- c\n--\n+ x()\n+ y()\n+ z()") ?? 0
        let short = Decorations.fittedHeight(.umlClass, title: "A", body: "+ x()") ?? 0
        #expect(tall > short)
        #expect(Decorations.fittedHeight(.rectangle, title: "A", body: "x") == nil)
    }

    @Test func relationsRoundTripThroughMarkers() {
        for relation in UMLRelation.allCases where relation != .include && relation != .extend && relation != .asyncMessage
            && relation != .transition && relation != .returnMessage {
            let look = relation.look
            #expect(UMLRelation.matching(dash: look.dash, start: look.start.rawValue, end: look.end.rawValue) == relation)
        }
    }

    @Test func relationAndFormatBrushApplyToSelection() async throws {
        let doc = try CanvasDocument(libraryRoot: root, canvas: CanvasID(), replica: ReplicaID())
        let editor = try #require(await CanvasEditor(document: doc))
        editor.apply(CanvasTemplate(kind: .flowchart))
        try await waitUntil { !editor.state.liveObjects.isEmpty }
        let edges = editor.state.liveObjects.filter { editor.state.kind(of: $0) == .edge }
        let edge = try #require(edges.first)
        editor.select([edge])
        editor.applyRelation(.composition)
        try await waitUntil { editor.state.value(.startMarker, of: edge) == .string("filledDiamond") }
        #expect(editor.state.value(.endMarker, of: edge) == .string("none"))

        // Cọ định dạng: chép kiểu của connector vừa đổi sang connector khác.
        let other = try #require(edges.dropFirst().first)
        editor.copyFormat()
        let brush = try #require(editor.formatBrush)
        editor.applyFormat(brush, to: [other])
        try await waitUntil { editor.state.value(.startMarker, of: other) == .string("filledDiamond") }
    }
}
