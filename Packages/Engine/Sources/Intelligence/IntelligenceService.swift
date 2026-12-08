import NodalCore

/// Các tính năng AI nằm sau protocol để UI và test không phụ thuộc Foundation Models.
public protocol IntelligenceService: Sendable {
    var isAvailable: Bool { get }
    func summarize(_ text: String) async throws -> String
}

// TODO: bản cài đặt dùng Foundation Models (@Generable), Vision (OCR), Speech.
