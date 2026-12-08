import Testing
@testable import Geometry

@Test func rectIntersection() {
    let a = Rect(x: 0, y: 0, width: 10, height: 10)
    #expect(a.intersects(Rect(x: 5, y: 5, width: 10, height: 10)))
    #expect(!a.intersects(Rect(x: 20, y: 0, width: 5, height: 5)))
    #expect(a.contains(Point(10, 10)))
}
