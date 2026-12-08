import Testing
@testable import NodalCRDT

@Test func betweenStaysStrictlyOrdered() {
    var keys = [FractionalIndex.between(nil, nil)]
    var rng = SystemRandomNumberGenerator()
    for _ in 0 ..< 2_000 {
        let i = Int.random(in: 0 ... keys.count, using: &rng)
        let a = i > 0 ? keys[i - 1] : nil, b = i < keys.count ? keys[i] : nil
        let k = FractionalIndex.between(a, b, jitter: Bool.random() ? rng.next() : 0)
        if let a { #expect(a < k) }
        if let b { #expect(k < b) }
        #expect(!k.hasSuffix("0"))
        keys.insert(k, at: i)
    }
    #expect(keys == keys.sorted())
}

@Test func appendingStaysShort() {
    var key: String? = nil
    for _ in 0 ..< 1_000 { key = FractionalIndex.between(key, nil) }
    #expect(key!.count < 40)
}

@Test func concurrentInsertsAtSameSpotGetDistinctKeys() {
    let k1 = FractionalIndex.between("a", "b", jitter: 12345)
    let k2 = FractionalIndex.between("a", "b", jitter: 67890)
    #expect(k1 != k2)
}
