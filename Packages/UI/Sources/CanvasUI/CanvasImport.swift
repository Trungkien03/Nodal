import Foundation
import Interop
import NodalCRDT
import UniformTypeIdentifiers

/// Nhập dàn ý OPML/Markdown vào canvas đang mở.
public enum CanvasImportFormat {
    public static var contentTypes: [UTType] {
        [UTType(filenameExtension: "opml"), UTType(filenameExtension: "md"), .plainText].compactMap { $0 }
    }

    /// Đọc file theo đuôi (hoặc nội dung nếu đuôi lạ): `.opml`/XML là OPML, còn lại là Markdown.
    public static func parse(_ data: Data, filename: String) throws -> Outline.Document {
        let ext = (filename as NSString).pathExtension.lowercased()
        let head = String(decoding: data.prefix(256), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if ext == "opml" || ext == "xml" || head.hasPrefix("<?xml") || head.hasPrefix("<opml") {
            return try Outline.parseOPML(data)
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw Outline.ImportError.invalidOPML("không đọc được văn bản UTF-8")
        }
        return Outline.parseMarkdown(text)
    }
}

extension CanvasEditor {
    /// Nhập file dàn ý vào giữa màn hình; chọn các nút gốc vừa tạo. Một bước undo.
    public func importOutline(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let document = try CanvasImportFormat.parse(Data(contentsOf: url), filename: url.lastPathComponent)
            importOutline(document)
        } catch {
            lastError = "Không nhập được \(url.lastPathComponent): \(error)"
        }
    }

    public func importOutline(_ document: Outline.Document) {
        guard !document.items.isEmpty else {
            lastError = "File không có mục nào để nhập"
            return
        }
        let center = session.camera.center
        let command = Outline.ImportOutline(document, origin: center, nodeSize: Self.nodeSize)
        select(command.rootIDs)
        run(command)
    }
}
