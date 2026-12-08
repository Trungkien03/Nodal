import Foundation
import NodalCore
import Testing
@testable import NodalCRDT

/// Spike S3: CRDT văn bản Fugue phải hội tụ, không xen kẽ, và dựng lại đúng từ op/snapshot.
struct TextCRDTTests {
    typealias Rng = ConvergenceTests.Rng

    /// Một người soạn: giữ CRDT và seq kế tiếp.
    struct Editor {
        let replica = ReplicaID()
        var text = TextCRDT()
        var nextSeq: UInt32 = 0

        mutating func insert(_ s: String, at offset: Int) -> TextOp? {
            let op = text.insert(s, at: offset, replica: replica, nextSeq: nextSeq)
            nextSeq += UInt32(s.count)
            return op
        }
    }

    @Test func localEditing() {
        var e = Editor()
        _ = e.insert("Xin chào", at: 0)
        _ = e.insert(" thế giới", at: 8)
        _ = e.insert("Ồ, ", at: 0)
        #expect(e.text.string == "Ồ, Xin chào thế giới")
        _ = e.text.delete(3 ..< 12)
        #expect(e.text.string == "Ồ, thế giới")
        #expect(e.text.count == 11)
    }

    @Test func vietnameseGraphemesStayWhole() {
        var e = Editor()
        // "ệ" tổ hợp (e + dấu) vẫn là một ký tự.
        let decomposed = "Vie\u{0302}\u{0323}t Nam"
        _ = e.insert(decomposed, at: 0)
        #expect(e.text.count == 8)
        _ = e.text.delete(2 ..< 3)
        #expect(e.text.string == "Vit Nam")
    }

    @Test func concurrentInsertsDoNotInterleave() {
        var a = Editor(), b = Editor()
        let base = a.insert("[]", at: 0)!
        b.text.apply(base)
        // Gõ từng ký tự (op riêng lẻ) để thử đúng trường hợp dễ xen kẽ nhất.
        var opsA: [TextOp] = [], opsB: [TextOp] = []
        for (k, ch) in "abc".enumerated() { opsA.append(a.insert(String(ch), at: 1 + k)!) }
        for (k, ch) in "xyz".enumerated() { opsB.append(b.insert(String(ch), at: 1 + k)!) }
        for op in opsB { a.text.apply(op) }
        for op in opsA { b.text.apply(op) }
        #expect(a.text.string == b.text.string)
        #expect(["[abcxyz]", "[xyzabc]"].contains(a.text.string))
    }

    @Test func backwardTypingDoesNotInterleave() {
        // Fugue (khác RGA) cũng giữ liền khi hai người cùng gõ lùi (chèn liên tục tại một vị trí).
        var a = Editor(), b = Editor()
        var opsA: [TextOp] = [], opsB: [TextOp] = []
        for ch in "cba" { opsA.append(a.insert(String(ch), at: 0)!) }
        for ch in "zyx" { opsB.append(b.insert(String(ch), at: 0)!) }
        for op in opsB { a.text.apply(op) }
        for op in opsA { b.text.apply(op) }
        #expect(a.text.string == b.text.string)
        #expect(["abcxyz", "xyzabc"].contains(a.text.string))
    }

    /// Ba replica sửa ngẫu nhiên, gửi op xáo trộn và trùng lặp, nhiều vòng: phải hội tụ, và dựng lại
    /// từ op (một lượt) hoặc snapshot phải ra đúng như áp từng op.
    @Test(arguments: 0 ..< 200)
    func randomConvergence(seed: UInt64) throws {
        var rng = Rng(state: seed &* 7919 &+ 1)
        var editors = (0 ..< 3).map { _ in Editor() }
        var all: [TextOp] = []
        let alphabet = Array("aăâbcdđeêghiklmnoôơpqrstuưvxyàáảãạ ")

        for _ in 0 ..< 6 {
            var produced: [[TextOp]] = Array(repeating: [], count: editors.count)
            for i in editors.indices {
                for _ in 0 ..< Int.random(in: 1 ... 8, using: &rng) {
                    let n = editors[i].text.count
                    if n > 0, Int.random(in: 0 ..< 4, using: &rng) == 0 {
                        let lo = Int.random(in: 0 ..< n, using: &rng)
                        let hi = min(n, lo + Int.random(in: 1 ... 4, using: &rng))
                        produced[i] += editors[i].text.delete(lo ..< hi)
                    } else {
                        let len = Int.random(in: 1 ... 5, using: &rng)
                        let s = String((0 ..< len).map { _ in alphabet.randomElement(using: &rng)! })
                        if let op = editors[i].insert(s, at: Int.random(in: 0 ... n, using: &rng)) { produced[i].append(op) }
                    }
                }
            }
            all += produced.flatMap { $0 }
            // Mỗi replica nhận op của replica khác, xáo trộn và có trùng lặp.
            for i in editors.indices {
                var incoming = produced.enumerated().filter { $0.offset != i }.flatMap(\.element)
                incoming += incoming.prefix(Int.random(in: 0 ... incoming.count, using: &rng))
                incoming.shuffle(using: &rng)
                for op in incoming { editors[i].text.apply(op) }
            }
        }

        let expected = editors[0].text.string
        for e in editors { #expect(e.text.string == expected) }

        var shuffled = all
        shuffled.shuffle(using: &rng)
        #expect(TextCRDT(replaying: shuffled).string == expected)

        let restored = try TextCRDT(snapshot: editors[1].text.snapshot())
        #expect(restored.string == expected)
        // Bản khôi phục phải sửa tiếp được như bản gốc.
        var original = editors[1].text, copy = restored
        let replica = ReplicaID()
        let op = original.insert("ZZ", at: min(3, original.count), replica: replica, nextSeq: 0)!
        copy.apply(op)
        #expect(copy.string == original.string)
    }

    @Test func outOfOrderDeliveryWaitsForParent() {
        var a = Editor()
        let op1 = a.insert("hello", at: 0)!
        let op2 = a.insert(" world", at: 5)!
        let del = a.text.delete(0 ..< 1)
        var b = TextCRDT()
        for op in del { b.apply(op) }
        b.apply(op2)
        #expect(b.string.isEmpty)
        b.apply(op1)
        #expect(b.string == "ello world")

        // Dựng một lượt cũng xử lý được op thiếu cha: phần thiếu chờ tới khi cha đến.
        var c = TextCRDT(replaying: [op2] + del)
        #expect(c.string.isEmpty)
        c.apply(op1)
        #expect(c.string == "ello world")
    }

    @Test func applyIsIdempotent() {
        var a = Editor()
        let op = a.insert("abc", at: 0)!
        #expect(a.text.apply(op) == false)
        #expect(a.text.string == "abc")
    }

    /// Văn bản dài (nhiều khối, có tách khối): so với mô hình String, rồi đồng bộ sang replica khác
    /// và dựng lại từ op/snapshot.
    @Test(arguments: 0 ..< 4)
    func largeDocumentMatchesModel(seed: UInt64) throws {
        var rng = Rng(state: seed &+ 99)
        var a = Editor(), b = Editor()
        var model: [Character] = []
        var ops: [TextOp] = []
        for _ in 0 ..< 3000 {
            if !model.isEmpty, Int.random(in: 0 ..< 5, using: &rng) == 0 {
                let lo = Int.random(in: 0 ..< model.count, using: &rng)
                let hi = min(model.count, lo + Int.random(in: 1 ... 20, using: &rng))
                ops += a.text.delete(lo ..< hi)
                model.removeSubrange(lo ..< hi)
            } else {
                let at = Int.random(in: 0 ... model.count, using: &rng)
                let s = String(repeating: "ơi ", count: Int.random(in: 1 ... 4, using: &rng))
                ops.append(a.insert(s, at: at)!)
                model.insert(contentsOf: s, at: at)
            }
        }
        #expect(a.text.string == String(model))
        #expect(a.text.elementsCount > 4 * TextCRDT.maxBlock)
        var shuffled = ops
        shuffled.shuffle(using: &rng)
        for op in shuffled { b.text.apply(op) }
        #expect(b.text.string == String(model))
        #expect(TextCRDT(replaying: shuffled).string == String(model))
        #expect(try TextCRDT(snapshot: a.text.snapshot()).string == String(model))
    }
}
