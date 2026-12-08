/// Khoá thứ tự dạng chuỗi (fractional indexing): luôn sinh được khoá nằm giữa hai khoá bất kỳ,
/// nên chèn/di chuyển chỉ là một phép ghi `orderKey`, không phải đánh số lại anh em.
public enum FractionalIndex {
    /// Chữ số base 62, tăng dần theo thứ tự byte ASCII.
    static let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")

    /// Khoá nằm giữa `a` và `b` (nil = đầu/cuối danh sách).
    ///
    /// `jitter` (thường lấy từ ReplicaID) được nối thêm để hai máy chèn cùng chỗ cùng lúc không ra
    /// khoá trùng nhau (TDD §3.2). Nếu khoá trùng vẫn xảy ra, z-order phá hòa bằng ObjectID.
    public static func between(_ a: String?, _ b: String?, jitter: UInt64 = 0) -> String {
        let lower = a ?? ""
        // Khoá đầu vào không hợp lệ (bằng nhau hoặc ngược thứ tự): đặt ngay sau `a`.
        guard b.map({ lower < $0 }) ?? true else { return midpoint(lower, nil) }
        let key = b == nil ? increment(lower) : midpoint(lower, b)
        guard jitter != 0 else { return key }
        let tail = String([digits[Int(jitter % 61) + 1], digits[Int((jitter / 61) % 61) + 1]])
        let jittered = key + tail // tail không bao giờ kết thúc bằng "0"
        if jittered > lower, b.map({ jittered < $0 }) ?? true { return jittered }
        return key
    }

    /// Khoá ngay sau `a` khi thêm vào cuối: tăng chữ số đầu thay vì lấy điểm giữa tới vô cực,
    /// nên khoá dài thêm 1 ký tự sau ~60 lần thêm thay vì ~6 lần.
    /// TODO: thêm phần số nguyên độ dài thay đổi (như rocicorp) để độ dài tăng theo log.
    static func increment(_ a: String) -> String {
        guard let first = a.first, let d = digits.firstIndex(of: first) else { return midpoint("", nil) }
        if d < digits.count - 1 { return String(digits[d + 1]) }
        return String(first) + increment(String(a.dropFirst()))
    }

    /// Thuật toán của David Greenspan (dùng trong Figma, rocicorp/fractional-indexing), không có phần số nguyên.
    static func midpoint(_ a: String, _ b: String?) -> String {
        let a = Array(a), bArr = b.map(Array.init)
        if let b = bArr {
            var n = 0
            while n < b.count, (n < a.count ? a[n] : "0") == b[n] { n += 1 }
            if n > 0 {
                return String(b[0 ..< n]) + midpoint(String(a.dropFirst(n)), String(b.dropFirst(n)))
            }
        }
        let digitA = a.first.flatMap { digits.firstIndex(of: $0) } ?? 0
        let digitB = bArr.flatMap { $0.first }.flatMap { digits.firstIndex(of: $0) } ?? digits.count
        if digitB - digitA > 1 {
            return String(digits[(digitA + digitB + 1) / 2])
        }
        if let b = bArr, b.count > 1 { return String(b[0]) }
        return String(digits[digitA]) + midpoint(String(a.dropFirst()), nil)
    }
}
