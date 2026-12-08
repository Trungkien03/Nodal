import Foundation

/// Trạng thái FSRS của một thẻ ôn tập. Dữ liệu cá nhân, không nằm trong CRDT canvas.
public struct FSRSState: Sendable, Codable, Hashable {
    public var stability: Double
    public var difficulty: Double
    public var due: Date
    public var reps: Int
    public var lapses: Int

    public init(stability: Double = 0, difficulty: Double = 0, due: Date = .now, reps: Int = 0, lapses: Int = 0) {
        self.stability = stability
        self.difficulty = difficulty
        self.due = due
        self.reps = reps
        self.lapses = lapses
    }
}

public enum ReviewRating: Int, Sendable, Codable, CaseIterable {
    case again = 1, hard, good, easy
}

// TODO: bộ lập lịch FSRS, Markdown, highlight code, backlink.
