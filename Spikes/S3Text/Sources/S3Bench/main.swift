import Automerge
import Foundation
import NodalCore
import NodalCRDT

// Spike S3: mở ghi chú 5.000 từ — Fugue (snapshot / log op) so với Automerge.
// Chạy: swift run -c release S3Bench

struct Rng: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

let words = """
không gian làm việc trực quan sơ đồ quy trình nghiệp vụ ghi chú kiến thức liên kết ý tưởng \
đồng bộ thiết bị người dùng tài liệu bản vẽ hệ thống kiến trúc thành phần dữ liệu cộng tác \
thời gian thực bảng trắng vô hạn ôn tập ghi nhớ nhanh chóng chính xác ổn định đẹp mắt \
chúng tôi bạn họ muốn cần nên phải đã đang sẽ của cho với trong ngoài trên dưới và hoặc nhưng
""".split(separator: " ").map(String.init)

/// Mô phỏng soạn ghi chú tới `targetWords` từ. `perKeystroke`: mỗi ký tự là một op (trường hợp xấu
/// nhất); ngược lại một op cho mỗi từ (giống gom op theo lượt gõ). Có di chuyển con trỏ và xoá.
struct Session {
    var fugue = TextCRDT()
    var ops: [TextOp] = []
    let replica = ReplicaID()
    var seq: UInt32 = 0
    let doc = Document(textEncoding: .unicodeScalar)
    let note: ObjId
    var edits = 0

    init() { note = try! doc.putObject(obj: .ROOT, key: "note", ty: .Text) }

    mutating func insert(_ s: String, at offset: Int) {
        if let op = fugue.insert(s, at: offset, replica: replica, nextSeq: seq) { ops.append(op) }
        seq += UInt32(s.count)
        try! doc.spliceText(obj: note, start: UInt64(offset), delete: 0, value: s)
        edits += 1
    }

    mutating func delete(_ range: Range<Int>) {
        ops += fugue.delete(range)
        try! doc.spliceText(obj: note, start: UInt64(range.lowerBound), delete: Int64(range.count))
        edits += 1
    }

    static func generate(targetWords: Int, perKeystroke: Bool, seed: UInt64) -> Session {
        var rng = Rng(state: seed)
        var s = Session()
        var cursor = 0, typedWords = 0
        while typedWords < Int(Double(targetWords) * 1.25) {   // xoá và chèn giữa từ nên gõ dư
            let roll = Int.random(in: 0 ..< 100, using: &rng)
            let n = s.fugue.count
            if roll < 10, n > 0 {
                cursor = Int.random(in: 0 ... n, using: &rng)
            } else if roll < 18, cursor > 0 {
                let len = min(cursor, Int.random(in: 1 ... 12, using: &rng))
                s.delete(cursor - len ..< cursor)
                cursor -= len
            } else {
                var w = words.randomElement(using: &rng)!
                if Int.random(in: 0 ..< 12, using: &rng) == 0 { w += "." }
                w += Int.random(in: 0 ..< 40, using: &rng) == 0 ? "\n" : " "
                if perKeystroke {
                    for ch in w { s.insert(String(ch), at: cursor); cursor += 1 }
                } else {
                    s.insert(w, at: cursor); cursor += w.count
                }
                typedWords += 1
            }
        }
        return s
    }
}

func median(_ runs: Int = 21, _ body: () throws -> Void) rethrows -> Double {
    var samples: [Double] = []
    for _ in 0 ..< runs {
        let t = ContinuousClock.now
        try body()
        let d = ContinuousClock.now - t
        samples.append(Double(d.components.attoseconds) / 1e15 + Double(d.components.seconds) * 1000)
    }
    return samples.sorted()[runs / 2]
}

func kb(_ n: Int) -> String { String(format: "%.0f KB", Double(n) / 1024) }
func ms(_ v: Double) -> String { String(format: v < 0.1 ? "%.3f ms" : "%.2f ms", v) }

for perKeystroke in [false, true] {
    let s = Session.generate(targetWords: 5000, perKeystroke: perKeystroke, seed: 42)
    let text = s.fugue.string
    let amText = try s.doc.text(obj: s.note)
    precondition(text == amText, "Fugue và Automerge phải ra cùng văn bản")
    let wordCount = text.split(whereSeparator: \.isWhitespace).count

    let snapshot = try s.fugue.snapshot()
    let log = try JSONEncoder().encode(s.ops)
    let automerge = s.doc.save()

    let tSnapshot = try median { _ = try TextCRDT(snapshot: snapshot).string }
    let tLog = try median { _ = TextCRDT(replaying: try JSONDecoder().decode([TextOp].self, from: log)).string }
    let tReplay = median { _ = TextCRDT(replaying: s.ops).string }
    // Thực tế: snapshot lúc lưu gần nhất + 200 op cuối còn trong log.
    let tail = 200
    let older = try TextCRDT(replaying: s.ops.dropLast(tail)).snapshot()
    let tailLog = try JSONEncoder().encode(Array(s.ops.suffix(tail)))
    let tSnapshotTail = try median {
        var t = try TextCRDT(snapshot: older)
        for op in try JSONDecoder().decode([TextOp].self, from: tailLog) { t.apply(op) }
        precondition(t.string == text)
    }
    let tAutomerge = try median {
        let d = try Document(automerge)
        _ = try d.text(obj: d.get(obj: .ROOT, key: "note").flatMap { if case let .Object(id, _) = $0 { id } else { nil } }!)
    }

    // Gõ một từ vào giữa ghi chú đã mở (độ trễ sửa cục bộ).
    var opened = try TextCRDT(snapshot: snapshot)
    var seq: UInt32 = 0
    let tLocal = median { _ = opened.insert("mới ", at: opened.count / 2, replica: s.replica, nextSeq: 1_000_000 + seq); seq += 4 }
    let tAutomergeLocal = try median { try s.doc.spliceText(obj: s.note, start: UInt64(text.unicodeScalars.count / 2), delete: 0, value: "mới ") }

    // Hợp nhất: hai thiết bị cùng sửa offline 500 lần (mỗi lần một từ) rồi đồng bộ.
    var rng = Rng(state: 7)
    var fa = try TextCRDT(snapshot: snapshot), fb = fa
    let ra = ReplicaID(), rb = ReplicaID()
    var opsB: [TextOp] = []
    let da = try Document(automerge), db = da.fork()
    let noteID = s.note
    for k in 0 ..< 500 {
        let pa = Int.random(in: 0 ... fa.count, using: &rng), pb = Int.random(in: 0 ... fb.count, using: &rng)
        _ = fa.insert("một ", at: pa, replica: ra, nextSeq: UInt32(k * 4))
        opsB.append(fb.insert("hai ", at: pb, replica: rb, nextSeq: UInt32(k * 4))!)
        try da.spliceText(obj: noteID, start: UInt64(pa), delete: 0, value: "một ")
        try db.spliceText(obj: noteID, start: UInt64(pb), delete: 0, value: "hai ")
    }
    let tMergeFugue = median(5) { var t = fa; for op in opsB { t.apply(op) } }
    let tMergeAutomerge = try median(5) { let t = da.fork(); try t.merge(other: db) }

    print("""
    == \(perKeystroke ? "Mỗi phím một op" : "Mỗi từ một op") ==
    Văn bản: \(wordCount) từ, \(text.count) ký tự; \(s.fugue.count + 0) hiển thị / \(try TextCRDT(snapshot: snapshot).elementsCount) phần tử (kể cả bia mộ); \(s.ops.count) op Fugue, \(s.edits) lần sửa
    Kích thước: Fugue snapshot \(kb(snapshot.count)), Fugue log JSON \(kb(log.count)), Automerge save \(kb(automerge.count))
    Mở (trung vị 21 lần):
      Fugue từ snapshot        \(ms(tSnapshot))
      Fugue snapshot + 200 op đuôi \(ms(tSnapshotTail))
      Fugue từ log (giải mã+dựng) \(ms(tLog))
      Fugue dựng từ op (đã giải mã) \(ms(tReplay))
      Automerge load + text    \(ms(tAutomerge))
    Chèn một từ giữa văn bản: Fugue \(ms(tLocal)), Automerge \(ms(tAutomergeLocal))
    Hợp nhất 500 sửa đổi đồng thời: Fugue \(ms(tMergeFugue)), Automerge \(ms(tMergeAutomerge))

    """)
}
