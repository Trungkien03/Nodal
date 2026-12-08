import Testing
@testable import Geometry

@Test(arguments: [0, 1, 15, 16, 17, 1_000, 5_000])
func queryMatchesBruteForce(count: Int) {
    var rng = SystemRandomNumberGenerator()
    let rects = (0 ..< count).map { _ in
        Rect(x: .random(in: 0 ... 10_000, using: &rng), y: .random(in: 0 ... 10_000, using: &rng),
             width: .random(in: 1 ... 300, using: &rng), height: .random(in: 1 ... 300, using: &rng))
    }
    let tree = RTree(rects.enumerated().map { ($0.offset, $0.element) })
    #expect(tree.count == count)

    for _ in 0 ..< 20 {
        let window = Rect(x: .random(in: -500 ... 9_000, using: &rng), y: .random(in: -500 ... 9_000, using: &rng),
                          width: .random(in: 10 ... 3_000, using: &rng), height: .random(in: 10 ... 3_000, using: &rng))
        var hits: [Int] = []
        tree.query(window, into: &hits)
        let expected = rects.indices.filter { rects[$0].intersects(window) }
        #expect(hits.sorted() == expected)
    }
}
