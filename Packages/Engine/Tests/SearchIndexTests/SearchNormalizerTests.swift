import Testing
@testable import SearchIndex

@Test(arguments: [
    ("Đường đi", "duong di"),
    ("Sơ đồ ERD", "so do erd"),
    ("Tiếng Việt có dấu", "tieng viet co dau"),
])
func foldsVietnamese(input: String, expected: String) {
    #expect(SearchNormalizer.fold(input) == expected)
}
