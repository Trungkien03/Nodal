import SwiftUI

/// Token thiết kế dùng chung. Mọi màu/khoảng cách trong app lấy từ đây.
public enum Spacing {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 16
    public static let l: CGFloat = 24
}

public extension Color {
    static let canvasBackground = Color(white: 0.97)
    static let canvasGrid = Color.secondary.opacity(0.15)
}
