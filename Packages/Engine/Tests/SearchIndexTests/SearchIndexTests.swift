import NodalCore
import Testing
@testable import SearchIndex

struct SearchIndexTests {
    let a = CanvasID(), b = CanvasID()
    let n1 = ObjectID(), n2 = ObjectID(), n3 = ObjectID()

    func make() async throws -> SearchIndex {
        let index = try SearchIndex(url: nil)
        try await index.index(canvas: a, entries: [(n1, "Đường đi của dữ liệu"), (n2, "Thanh toán quốc tế")])
        try await index.index(canvas: b, entries: [(n3, "Đơn hàng đường biển")])
        return index
    }

    @Test(arguments: ["duong", "Đường", "DUONG", "đuong"])
    func findsWithOrWithoutDiacritics(query: String) async throws {
        let hits = try await make().search(query)
        #expect(Set(hits.map(\.object)) == [n1, n3])
    }

    @Test func prefixAndMultipleTermsNarrow() async throws {
        let index = try await make()
        #expect(try await index.search("thanh to").map(\.object) == [n2])
        #expect(try await index.search("duong bien").map(\.object) == [n3])
        #expect(try await index.search("đường bi").first?.title == "Đơn hàng đường biển")
    }

    @Test func reindexReplacesAndRemoveDeletes() async throws {
        let index = try await make()
        try await index.index(canvas: a, entries: [(n1, "Tên mới")])
        #expect(try await index.search("thanh").isEmpty)
        try await index.remove(canvas: b)
        #expect(try await index.search("don hang").isEmpty)
    }

    @Test func userInputCannotBreakQuerySyntax() async throws {
        let index = try await make()
        #expect(try await index.search("\"* OR NEAR( -").isEmpty)
        #expect(try await index.search("dữ-liệu").map(\.object) == [n1])
    }

    @Test func findsNoteBody() async throws {
        let index = try SearchIndex(url: nil)
        let a = CanvasID(), n = ObjectID()
        try await index.index(canvas: a, entries: [(n, "Họp tuần", "Chốt ngân sách quảng cáo tháng sau")])
        let hits = try await index.search("ngan sach")
        #expect(hits.map(\.object) == [n])
        #expect(hits.first?.title == "Họp tuần")
    }
}
