import Foundation
import Geometry
import NodalCore
import NodalCRDT
import RenderEngine

/// Ảnh chụp ngữ nghĩa của một trang: nút (kèm loại stencil, tiêu đề, thân) và connector (kèm ký hiệu hai đầu).
/// Dùng để xuất ra các định dạng văn bản: PlantUML, Mermaid, draw.io, JSON.
struct DiagramModel: Encodable {
    struct Node: Encodable {
        var id: String
        var kind: String
        var title: String
        var body: String
        var x: Double, y: Double, width: Double, height: Double
        var fill: String?
        var stencil: Stencil? { Stencil(rawValue: kind) }
        var frame: Rect { Rect(x: x, y: y, width: width, height: height) }
        var center: Point { frame.center }
    }

    struct End: Encodable {
        var node: String?
        var x: Double?, y: Double?
    }

    struct Edge: Encodable {
        var id: String
        var source: End
        var target: End
        var label: String
        var line: String
        var dash: String
        var startMarker: String
        var endMarker: String
        var relation: String?
        var umlRelation: UMLRelation? { relation.flatMap(UMLRelation.init(rawValue:)) }
    }

    var format = "nodal.diagram"
    var version = 1
    var title: String
    var nodes: [Node]
    var edges: [Edge]

    enum CodingKeys: String, CodingKey { case format, version, title, nodes, edges }

    init(state: CanvasState, objects: [ObjectID], title: String) {
        self.title = title
        var nodes: [Node] = []
        var edgeIDs: [ObjectID] = []
        var index: [ObjectID: Int] = [:]
        for id in objects {
            guard let kind = state.kind(of: id) else { continue }
            let name: String
            switch kind {
            case let .shape(stencil): name = stencil
            case .mindmapNode: name = "mindmap"
            case .sticky: name = "sticky"
            case .text: name = "text"
            case .frame: name = "frame"
            case .edge: edgeIDs.append(id); continue
            default: continue
            }
            guard let f = state.frame(of: id) else { continue }
            index[id] = nodes.count
            nodes.append(Node(id: "n\(nodes.count + 1)", kind: name, title: state.title(of: id) ?? "",
                              body: state.text(.body, of: id), x: f.x, y: f.y, width: f.z, height: f.w,
                              fill: SceneBuilder.color(.fill, of: id, in: state).map { String(format: "#%06X", $0 & 0xFFFFFF) }))
        }
        var edges: [Edge] = []
        for id in edgeIDs {
            guard let from = SceneBuilder.end(.source, .sourcePoint, of: id, in: state, nodes: index),
                  let to = SceneBuilder.end(.target, .targetPoint, of: id, in: state, nodes: index) else { continue }
            func end(_ e: SceneBuilder.End) -> End {
                switch e {
                case let .node(o): End(node: index[o].map { nodes[$0].id })
                case let .point(p): End(x: p.x, y: p.y)
                }
            }
            let look = SceneBuilder.look(of: id, in: state, selected: false)
            let dash = look.dash.rawValue
            edges.append(Edge(id: "e\(edges.count + 1)", source: end(from), target: end(to),
                              label: state.title(of: id) ?? "", line: look.line.rawValue, dash: dash,
                              startMarker: look.startMarker.rawValue, endMarker: look.endMarker.rawValue,
                              relation: UMLRelation.matching(dash: dash, start: look.startMarker.rawValue,
                                                             end: look.endMarker.rawValue)?.rawValue))
        }
        self.nodes = nodes
        self.edges = edges
    }

    func node(_ id: String?) -> Node? { id.flatMap { id in nodes.first { $0.id == id } } }

    /// Loại sơ đồ đoán từ các stencil có mặt.
    enum Family { case sequence, state, useCase, classes, generic }

    var family: Family {
        let kinds = Set(nodes.compactMap(\.stencil))
        if kinds.contains(.lifeline) { return .sequence }
        if !kinds.isDisjoint(with: [.umlState, .initialState, .finalState, .choice]) { return .state }
        if !kinds.isDisjoint(with: [.useCase]) && !kinds.isDisjoint(with: [.umlActor]) { return .useCase }
        if !kinds.isDisjoint(with: [.umlClass, .umlInterface, .umlAbstract, .umlEnum]) { return .classes }
        return .generic
    }

    /// Dòng tiêu đề không có xuống dòng.
    static func oneLine(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: Biểu đồ tuần tự

    struct Message {
        var from: Node, to: Node, label: String, dashed: Bool, async: Bool, y: Double
    }

    struct Fragment {
        var title: String, guardText: String, top: Double, bottom: Double, elses: [(y: Double, guardText: String)]
    }

    /// Thông điệp nối giữa các đường đời (theo hoành độ), thứ tự từ trên xuống.
    var sequence: (participants: [Node], messages: [Message], fragments: [Fragment]) {
        let lifelines = nodes.filter { $0.stencil == .lifeline }.sorted { $0.center.x < $1.center.x }
        let fragmentsNodes = nodes.filter { $0.stencil == .fragment }
        func point(_ e: End) -> Point? {
            if let x = e.x, let y = e.y { return Point(x, y) }
            return node(e.node)?.center
        }
        func lifeline(at x: Double) -> Node? {
            lifelines.min { abs($0.center.x - x) < abs($1.center.x - x) }
        }
        var messages: [Message] = []
        var fragments = fragmentsNodes.map {
            Fragment(title: $0.title.isEmpty ? "alt" : $0.title, guardText: Self.oneLine($0.body),
                     top: $0.frame.minY, bottom: $0.frame.maxY, elses: [])
        }
        for e in edges {
            guard let p = point(e.source), let q = point(e.target) else { continue }
            if e.startMarker == "none", e.endMarker == "none", e.dash != "solid",
               let k = fragmentsNodes.firstIndex(where: { $0.frame.minY < p.y && p.y < $0.frame.maxY && abs(q.y - p.y) < 1 }) {
                // Đường chia "else" trong khung alt: điều kiện là ô văn bản ngay dưới nó.
                let guardText = nodes.filter { $0.stencil == .text || $0.kind == "text" }
                    .filter { $0.frame.minY >= p.y - 4 && $0.frame.minY - p.y < 40 }
                    .min { $0.frame.minY < $1.frame.minY }.map { Self.oneLine($0.title) } ?? ""
                fragments[k].elses.append((p.y, guardText))
                continue
            }
            guard let a = lifeline(at: p.x), let b = lifeline(at: q.x) else { continue }
            messages.append(Message(from: a, to: b, label: Self.oneLine(e.label), dashed: e.dash != "solid",
                                    async: e.endMarker == "openArrow" && e.dash == "solid", y: (p.y + q.y) / 2))
        }
        return (lifelines, messages.sorted { $0.y < $1.y }, fragments)
    }

    /// Dòng thân của lớp: ngăn thuộc tính và ngăn phương thức.
    func classSections(_ n: Node) -> [[String]] {
        Decorations.sections(n.body).map { $0.split(whereSeparator: \.isNewline).map(String.init) }
    }
}

// MARK: - PlantUML

enum PlantUML {
    static func make(_ m: DiagramModel) -> String {
        var out = ["@startuml", "' \(m.title) — xuất từ Nodal"]
        let alias = Dictionary(uniqueKeysWithValues: m.nodes.map { ($0.id, $0.id) })
        func quote(_ s: String) -> String { "\"" + DiagramModel.oneLine(s).replacingOccurrences(of: "\"", with: "'") + "\"" }

        switch m.family {
        case .sequence:
            let (participants, messages, fragments) = m.sequence
            for p in participants { out.append("participant \(quote(p.title)) as \(p.id)") }
            var events: [(y: Double, line: String)] = messages.map { msg in
                let arrow = msg.dashed ? "-->" : msg.async ? "->>" : "->"
                return (msg.y, "\(msg.from.id) \(arrow) \(msg.to.id)" + (msg.label.isEmpty ? "" : " : \(msg.label)"))
            }
            for f in fragments {
                events.append((f.top, "\(f.title) \(f.guardText)".trimmingCharacters(in: .whitespaces)))
                for e in f.elses { events.append((e.y, "else \(e.guardText)".trimmingCharacters(in: .whitespaces))) }
                events.append((f.bottom, "end"))
            }
            out += events.sorted { $0.y < $1.y }.map(\.line)
        case .state:
            for n in m.nodes where n.stencil == .umlState {
                out.append("state \(quote(n.title)) as \(n.id)")
                for line in n.body.split(whereSeparator: \.isNewline) { out.append("\(n.id) : \(line)") }
            }
            for n in m.nodes where n.stencil == .choice { out.append("state \(n.id) <<choice>>") }
            for e in m.edges {
                guard let a = m.node(e.source.node), let b = m.node(e.target.node) else { continue }
                func name(_ n: DiagramModel.Node) -> String {
                    n.stencil == .initialState || n.stencil == .finalState ? "[*]" : n.id
                }
                out.append("\(name(a)) --> \(name(b))" + (e.label.isEmpty ? "" : " : \(DiagramModel.oneLine(e.label))"))
            }
        default:
            for n in m.nodes { if let line = declaration(n, m, quote) { out.append(contentsOf: line) } }
            for e in m.edges {
                guard let a = m.node(e.source.node), let b = m.node(e.target.node),
                      alias[a.id] != nil, alias[b.id] != nil else { continue }
                out.append("\(a.id) \(arrow(e)) \(b.id)" + (e.label.isEmpty ? "" : " : \(DiagramModel.oneLine(e.label))"))
            }
        }
        out.append("@enduml")
        return out.joined(separator: "\n") + "\n"
    }

    private static func declaration(_ n: DiagramModel.Node, _ m: DiagramModel, _ quote: (String) -> String) -> [String]? {
        switch n.stencil {
        case .umlClass?, .umlInterface?, .umlAbstract?, .umlEnum?:
            let keyword = switch n.stencil {
            case .umlInterface?: "interface"
            case .umlAbstract?: "abstract class"
            case .umlEnum?: "enum"
            default: "class"
            }
            var lines = ["\(keyword) \(quote(n.title)) as \(n.id) {"]
            for (k, section) in m.classSections(n).enumerated() {
                if k > 0 { lines.append("  --") }
                lines += section.map { "  " + $0 }
            }
            return lines + ["}"]
        case .umlActor?, .user?, .users?: return ["actor \(quote(n.title)) as \(n.id)"]
        case .useCase?: return ["usecase \(quote(n.title)) as \(n.id)"]
        case .umlComponent?: return ["component \(quote(n.title)) as \(n.id)"]
        case .umlPackage?: return ["package \(quote(n.title)) as \(n.id) {", "}"]
        case .deploymentNode?: return ["node \(quote(n.title)) as \(n.id)"]
        case .artifact?: return ["artifact \(quote(n.title)) as \(n.id)"]
        case .database?: return ["database \(quote(n.title)) as \(n.id)"]
        case .umlNote?, .note?: return ["note as \(n.id)"] + n.title.split(whereSeparator: \.isNewline).map { "  \($0)" } + ["end note"]
        case .umlEntityObject?: return ["entity \(quote(n.title)) as \(n.id)"]
        case .umlBoundary?: return ["boundary \(quote(n.title)) as \(n.id)"]
        case .umlControl?: return ["control \(quote(n.title)) as \(n.id)"]
        case .text?, .container?, .fragment?, .lifeline?, .activation?: return nil
        default:
            guard !n.title.isEmpty || n.kind != "text" else { return nil }
            return ["rectangle \(quote(n.title.isEmpty ? n.kind : n.title)) as \(n.id)"]
        }
    }

    /// Mũi tên PlantUML theo ký hiệu hai đầu và nét.
    static func arrow(_ e: DiagramModel.Edge) -> String {
        func head(_ marker: String, left: Bool) -> String {
            switch marker {
            case "arrow", "openArrow": left ? "<" : ">"
            case "triangle": left ? "<|" : "|>"
            case "diamond": "o"
            case "filledDiamond": "*"
            case "circle", "filledCircle": left ? "0" : "0"
            case "crowsFoot": left ? "}" : "{"
            default: ""
            }
        }
        let body = e.dash == "solid" ? "--" : ".."
        return head(e.startMarker, left: true) + body + head(e.endMarker, left: false)
    }
}

// MARK: - Mermaid

enum Mermaid {
    static func make(_ m: DiagramModel) -> String {
        var out: [String] = []
        func text(_ s: String) -> String {
            DiagramModel.oneLine(s).replacingOccurrences(of: "\"", with: "'")
        }
        switch m.family {
        case .sequence:
            out.append("sequenceDiagram")
            let (participants, messages, fragments) = m.sequence
            for p in participants { out.append("    participant \(p.id) as \(text(p.title))") }
            var events: [(y: Double, line: String)] = messages.map { msg in
                let arrow = msg.dashed ? "-->>" : msg.async ? "-)" : "->>"
                return (msg.y, "    \(msg.from.id)\(arrow)\(msg.to.id): \(text(msg.label))")
            }
            for f in fragments {
                let kind = ["alt", "opt", "loop", "par", "critical", "break"].contains(f.title.lowercased()) ? f.title.lowercased() : "rect"
                events.append((f.top, kind == "rect" ? "    rect rgba(0,0,0,0.04)" : "    \(kind) \(text(f.guardText))"))
                for e in f.elses { events.append((e.y, "    else \(text(e.guardText))")) }
                events.append((f.bottom, "    end"))
            }
            out += events.sorted { $0.y < $1.y }.map(\.line)
        case .state:
            out.append("stateDiagram-v2")
            for n in m.nodes where n.stencil == .umlState {
                out.append("    state \"\(text(n.title))\" as \(n.id)")
                for line in n.body.split(whereSeparator: \.isNewline) { out.append("    \(n.id) : \(text(String(line)))") }
            }
            for n in m.nodes where n.stencil == .choice { out.append("    state \(n.id) <<choice>>") }
            for e in m.edges {
                guard let a = m.node(e.source.node), let b = m.node(e.target.node) else { continue }
                func name(_ n: DiagramModel.Node) -> String {
                    n.stencil == .initialState || n.stencil == .finalState ? "[*]" : n.id
                }
                out.append("    \(name(a)) --> \(name(b))" + (e.label.isEmpty ? "" : " : \(text(e.label))"))
            }
        case .classes:
            out.append("classDiagram")
            for n in m.nodes {
                switch n.stencil {
                case .umlClass?, .umlInterface?, .umlAbstract?, .umlEnum?:
                    out.append("    class \(n.id)[\"\(text(n.title))\"] {")
                    switch n.stencil {
                    case .umlInterface?: out.append("        <<interface>>")
                    case .umlAbstract?: out.append("        <<abstract>>")
                    case .umlEnum?: out.append("        <<enumeration>>")
                    default: break
                    }
                    for line in m.classSections(n).joined() { out.append("        \(line)") }
                    out.append("    }")
                case .umlNote?, .note?: out.append("    note \"\(text(n.title))\"")
                default: break
                }
            }
            for e in m.edges {
                guard let a = m.node(e.source.node), let b = m.node(e.target.node) else { continue }
                out.append("    \(a.id) \(classArrow(e)) \(b.id)" + (e.label.isEmpty ? "" : " : \(text(e.label))"))
            }
        case .useCase, .generic:
            out.append("flowchart LR")
            for n in m.nodes {
                let t = text(n.title.isEmpty ? " " : n.title)
                let shape: String? = switch n.stencil {
                case .decision?, .choice?, .bpmnExclusive?, .bpmnParallel?: "{\"\(t)\"}"
                case .ellipse?, .useCase?, .terminator?: "([\"\(t)\"])"
                case .bpmnStart?, .bpmnEnd?, .bpmnIntermediate?, .initialState?, .finalState?: "((\"\(t)\"))"
                case .data?, .bpmnData?: "[/\"\(t)\"/]"
                case .database?: "[(\"\(t)\")]"
                case .umlActor?, .user?, .users?: "[\"👤 \(t)\"]"
                case .container?, .umlPackage?, .fragment?, .text?: nil
                default: n.kind == "text" ? nil : "[\"\(t)\"]"
                }
                if let shape { out.append("    \(n.id)\(shape)") }
            }
            for e in m.edges {
                guard let a = m.node(e.source.node), let b = m.node(e.target.node) else { continue }
                let dotted = e.dash != "solid"
                let both = e.startMarker != "none" && e.endMarker != "none"
                var arrow = dotted ? "-.-" : "---"
                if e.endMarker != "none" { arrow = dotted ? "-.->" : "-->" }
                if both { arrow = dotted ? "<-.->" : "<-->" }
                let label = e.label.isEmpty ? "" : "|\"\(text(e.label))\"|"
                out.append("    \(a.id) \(arrow)\(label) \(b.id)")
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// Quan hệ classDiagram của Mermaid.
    static func classArrow(_ e: DiagramModel.Edge) -> String {
        func head(_ marker: String, left: Bool) -> String {
            switch marker {
            case "arrow", "openArrow": left ? "<" : ">"
            case "triangle": left ? "<|" : "|>"
            case "diamond": "o"
            case "filledDiamond": "*"
            default: ""
            }
        }
        return head(e.startMarker, left: true) + (e.dash == "solid" ? "--" : "..") + head(e.endMarker, left: false)
    }
}

// MARK: - draw.io

enum DrawIO {
    static func make(_ m: DiagramModel) -> String {
        var cells: [String] = []
        for n in m.nodes {
            var style = vertexStyle(n)
            if let fill = n.fill, !style.contains("fillColor") { style += "fillColor=\(fill);" }
            let value: String
            if let s = n.stencil, [.umlClass, .umlInterface, .umlAbstract, .umlEnum, .entity, .crc, .umlState].contains(s) {
                let stereo = switch s {
                case .umlInterface: "«interface»<br>"
                case .umlAbstract: "«abstract»<br>"
                case .umlEnum: "«enumeration»<br>"
                default: ""
                }
                let title = s == .umlAbstract ? "<i>\(html(n.title))</i>" : html(n.title)
                let sections = m.classSections(n).map { $0.map(html).joined(separator: "<br>") }
                value = "<p style=\"margin:4px;text-align:center\">\(stereo)<b>\(title)</b></p>"
                    + sections.map { "<hr size=\"1\"><p style=\"margin:4px;text-align:left\">\($0)</p>" }.joined()
            } else {
                value = n.title.split(whereSeparator: \.isNewline).map { html(String($0)) }.joined(separator: "<br>")
            }
            cells.append("""
                    <mxCell id="\(n.id)" value="\(xml(value))" style="\(xml(style))html=1;whiteSpace=wrap;" vertex="1" parent="1">
                      <mxGeometry x="\(num(n.x))" y="\(num(n.y))" width="\(num(n.width))" height="\(num(n.height))" as="geometry"/>
                    </mxCell>
            """)
        }
        for e in m.edges {
            var style = "html=1;rounded=0;"
            if e.line == "orthogonal" { style += "edgeStyle=orthogonalEdgeStyle;" }
            if e.line == "curved" { style += "curved=1;" }
            if e.dash != "solid" { style += e.dash == "dotted" ? "dashed=1;dashPattern=1 3;" : "dashed=1;" }
            style += marker(e.startMarker, prefix: "start") + marker(e.endMarker, prefix: "end")
            var geometry = "      <mxGeometry relative=\"1\" as=\"geometry\">\n"
            var attrs = ""
            if let s = e.source.node { attrs += " source=\"\(s)\"" }
            if let t = e.target.node { attrs += " target=\"\(t)\"" }
            if let x = e.source.x, let y = e.source.y { geometry += "        <mxPoint x=\"\(num(x))\" y=\"\(num(y))\" as=\"sourcePoint\"/>\n" }
            if let x = e.target.x, let y = e.target.y { geometry += "        <mxPoint x=\"\(num(x))\" y=\"\(num(y))\" as=\"targetPoint\"/>\n" }
            geometry += "      </mxGeometry>"
            cells.append("""
                    <mxCell id="\(e.id)" value="\(xml(html(e.label)))" style="\(xml(style))" edge="1" parent="1"\(attrs)>
                \(geometry)
                    </mxCell>
            """)
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <mxfile host="Nodal" type="device">
          <diagram id="nodal" name="\(xml(m.title))">
            <mxGraphModel grid="1" gridSize="10" page="0">
              <root>
                <mxCell id="0"/>
                <mxCell id="1" parent="0"/>
        \(cells.joined(separator: "\n"))
              </root>
            </mxGraphModel>
          </diagram>
        </mxfile>

        """
    }

    private static func vertexStyle(_ n: DiagramModel.Node) -> String {
        switch n.stencil {
        case .umlClass?, .umlInterface?, .umlAbstract?, .umlEnum?, .entity?, .crc?:
            "verticalAlign=top;align=left;overflow=fill;rounded=0;"
        case .umlState?: "rounded=1;arcSize=20;verticalAlign=top;align=left;overflow=fill;"
        case .ellipse?, .useCase?: "ellipse;"
        case .decision?, .choice?, .bpmnExclusive?, .bpmnParallel?: "rhombus;"
        case .terminator?: "rounded=1;arcSize=50;"
        case .data?, .bpmnData?: "shape=parallelogram;perimeter=parallelogramPerimeter;"
        case .umlActor?, .user?, .users?: "shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;"
        case .initialState?: "ellipse;fillColor=#000000;"
        case .finalState?: "ellipse;shape=endState;fillColor=#000000;"
        case .bpmnStart?, .bpmnEnd?, .bpmnIntermediate?: "ellipse;"
        case .umlNote?, .note?: "shape=note;size=14;fillColor=#FFFBEA;"
        case .umlComponent?: "shape=component;align=left;spacingLeft=36;"
        case .umlPackage?: "shape=folder;tabWidth=80;tabHeight=20;tabPosition=left;verticalAlign=top;align=left;spacingLeft=6;"
        case .deploymentNode?: "shape=cube;size=10;flipH=1;verticalAlign=top;align=left;spacingLeft=8;"
        case .artifact?: "shape=note;size=12;"
        case .lifeline?: "shape=umlLifeline;perimeter=lifelinePerimeter;container=1;collapsible=0;size=40;"
        case .activation?: "html=1;points=[];"
        case .fragment?: "shape=umlFrame;width=60;height=24;fillColor=none;"
        case .umlBoundary?: "shape=umlBoundary;verticalLabelPosition=bottom;verticalAlign=top;"
        case .umlControl?: "ellipse;shape=umlControl;verticalLabelPosition=bottom;verticalAlign=top;"
        case .umlEntityObject?: "ellipse;shape=umlEntity;verticalLabelPosition=bottom;verticalAlign=top;"
        case .database?: "shape=cylinder3;size=10;"
        case .container?: "rounded=1;fillColor=none;verticalAlign=top;align=left;spacingLeft=8;dashed=0;"
        case .text?: "text;strokeColor=none;fillColor=none;"
        case .rectangle?, .process?: "rounded=1;"
        default: n.kind == "text" ? "text;strokeColor=none;fillColor=none;" : "rounded=1;"
        }
    }

    /// Ký hiệu đầu mút draw.io: `startArrow`/`endArrow` và `startFill`/`endFill`.
    static func marker(_ m: String, prefix: String) -> String {
        let (arrow, fill): (String, Int?) = switch m {
        case "arrow": ("block", 1)
        case "openArrow": ("open", nil)
        case "triangle": ("block", 0)
        case "diamond": ("diamondThin", 0)
        case "filledDiamond": ("diamondThin", 1)
        case "circle": ("oval", 0)
        case "filledCircle": ("oval", 1)
        case "socket": ("halfCircle", nil)
        case "crowsFoot": ("ERmany", nil)
        case "one": ("ERone", nil)
        default: ("none", nil)
        }
        return "\(prefix)Arrow=\(arrow);" + (fill.map { "\(prefix)Fill=\($0);" } ?? "") + (arrow == "none" ? "" : "\(prefix)Size=10;")
    }

    static func html(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\n", with: "&#10;")
    }

    private static func num(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v)
    }
}

extension DiagramModel {
    var json: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(self)
    }
}
