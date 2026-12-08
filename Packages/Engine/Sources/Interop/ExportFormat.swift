import LayoutEngine
import NodalCore

public enum ExportFormat: String, Sendable, CaseIterable {
    case svg, pdf, png, markdown, opml, mermaid, drawio

    public var fileExtension: String {
        switch self {
        case .markdown: "md"
        case .drawio: "drawio"
        default: rawValue
        }
    }
}

// TODO: importer/exporter cho từng định dạng; Mermaid dùng LayoutEngine (Sugiyama).
