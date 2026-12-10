import Interop
import NodalCore
import NodalCRDT
import RenderEngine
import SwiftUI
import UniformTypeIdentifiers

/// Các định dạng xuất canvas. Hình (PNG/JPEG/TIFF/SVG/PDF) lấy từ display list đang hiển thị;
/// sơ đồ dạng văn bản (PlantUML, Mermaid, draw.io, JSON) lấy từ ngữ nghĩa của nút và connector;
/// dàn ý (Markdown/OPML) lấy từ cây.
public enum CanvasExportFormat: String, CaseIterable, Identifiable, Sendable {
    case png, pngTransparent, jpeg, tiff, pdf, svg, plantUML, mermaid, drawio, json, markdown, opml

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .png: "Ảnh PNG"
        case .pngTransparent: "PNG nền trong suốt"
        case .jpeg: "Ảnh JPEG"
        case .tiff: "Ảnh TIFF (in ấn)"
        case .pdf: "PDF"
        case .svg: "SVG (vector)"
        case .plantUML: "PlantUML (.puml)"
        case .mermaid: "Mermaid (.mmd)"
        case .drawio: "draw.io (.drawio)"
        case .json: "Nodal JSON"
        case .markdown: "Dàn ý Markdown"
        case .opml: "Dàn ý OPML"
        }
    }

    /// Nhóm trong menu Xuất.
    public var section: String {
        switch self {
        case .png, .pngTransparent, .jpeg, .tiff: "Ảnh"
        case .pdf, .svg: "Tài liệu & vector"
        case .plantUML, .mermaid, .drawio, .json: "Sơ đồ dạng văn bản"
        case .markdown, .opml: "Dàn ý"
        }
    }

    public static var sections: [(title: String, formats: [CanvasExportFormat])] {
        var out: [(String, [CanvasExportFormat])] = []
        for f in allCases {
            if let i = out.firstIndex(where: { $0.0 == f.section }) { out[i].1.append(f) } else { out.append((f.section, [f])) }
        }
        return out
    }

    /// Định dạng xuất được cho riêng vùng chọn.
    public var supportsSelection: Bool { ![.markdown, .opml].contains(self) }

    public var fileExtension: String {
        switch self {
        case .png, .pngTransparent: "png"
        case .jpeg: "jpg"
        case .tiff: "tiff"
        case .pdf: "pdf"
        case .svg: "svg"
        case .plantUML: "puml"
        case .mermaid: "mmd"
        case .drawio: "drawio"
        case .json: "json"
        case .markdown: "md"
        case .opml: "opml"
        }
    }

    public var contentType: UTType {
        switch self {
        case .png, .pngTransparent: .png
        case .jpeg: .jpeg
        case .tiff: .tiff
        case .pdf: .pdf
        case .svg: .svg
        case .json: .json
        case .drawio: UTType(filenameExtension: fileExtension, conformingTo: .xml) ?? .xml
        default: UTType(filenameExtension: fileExtension, conformingTo: .plainText) ?? .plainText
        }
    }

    @MainActor
    func data(list: DisplayList, state: CanvasState, objects: [ObjectID], title: String) -> Data? {
        switch self {
        case .png: DisplayListExport.png(list)
        case .pngTransparent: DisplayListExport.png(list, background: nil)
        case .jpeg: DisplayListExport.jpeg(list)
        case .tiff: DisplayListExport.tiff(list)
        case .pdf: DisplayListExport.pdf(list)
        case .svg: Data(DisplayListExport.svg(list).utf8)
        case .plantUML: Data(PlantUML.make(DiagramModel(state: state, objects: objects, title: title)).utf8)
        case .mermaid: Data(Mermaid.make(DiagramModel(state: state, objects: objects, title: title)).utf8)
        case .drawio: Data(DrawIO.make(DiagramModel(state: state, objects: objects, title: title)).utf8)
        case .json: DiagramModel(state: state, objects: objects, title: title).json
        case .markdown: Data(Outline.markdown(state, title: title).utf8)
        case .opml: Data(Outline.opml(state, title: title).utf8)
        }
    }
}

/// Bọc dữ liệu đã xuất cho `fileExporter`.
struct ExportedFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension CanvasEditor {
    /// Xuất trang đang xem (hoặc chỉ vùng chọn), không có tô vùng chọn.
    public func export(_ format: CanvasExportFormat, title: String, selectionOnly: Bool = false) -> Data? {
        var objects = structure.drawable(on: visiblePage)
        if selectionOnly, !selection.isEmpty {
            let keep = copySet(for: selection)
            objects = objects.filter(keep.contains)
        }
        var clean = SceneBuilder()
        clean.rebuild(state, objects: objects, selection: [])
        return format.data(list: clean.list, state: state, objects: objects, title: title)
    }
}
