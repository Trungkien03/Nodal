import Interop
import NodalCRDT
import RenderEngine
import SwiftUI
import UniformTypeIdentifiers

/// Các định dạng xuất canvas. Hình (SVG/PDF/PNG) lấy từ display list đang hiển thị;
/// dàn ý (Markdown/OPML) lấy từ cây.
public enum CanvasExportFormat: String, CaseIterable, Identifiable, Sendable {
    case png, pdf, svg, markdown, opml

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .png: "Ảnh PNG"
        case .pdf: "PDF"
        case .svg: "SVG"
        case .markdown: "Dàn ý Markdown"
        case .opml: "Dàn ý OPML"
        }
    }

    public var contentType: UTType {
        switch self {
        case .png: .png
        case .pdf: .pdf
        case .svg: .svg
        case .markdown: UTType(filenameExtension: "md") ?? .plainText
        case .opml: UTType(filenameExtension: "opml") ?? .xml
        }
    }

    @MainActor
    func data(list: DisplayList, state: CanvasState, title: String) -> Data? {
        switch self {
        case .png: DisplayListExport.png(list)
        case .pdf: DisplayListExport.pdf(list)
        case .svg: Data(DisplayListExport.svg(list).utf8)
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
        return format.data(list: clean.list, state: state, title: title)
    }
}
