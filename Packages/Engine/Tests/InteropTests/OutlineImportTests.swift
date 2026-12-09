import Foundation
import NodalCore
import NodalCRDT
import Testing
@testable import Interop

typealias Operation = NodalCRDT.Operation

struct OutlineImportTests {
    typealias Item = Outline.Item

    @Test func markdownHeadingsListsAndNotes() {
        let md = """
        # Kế hoạch quý

        Mục tiêu chung của nhóm.

        ## Sản phẩm
        - Ra mắt bản 1.0
          Ưu tiên ổn định.

          Không thêm tính năng mới.
          - [x] Sửa lỗi đồng bộ
          - [ ] Viết tài liệu
        * Thu thập phản hồi
        ## Tuyển dụng
        1. Kỹ sư iOS
        2) Nhà thiết kế
        ```
        mã không phải mục
        - cũng không phải mục
        ```
        ---
        """
        let doc = Outline.parseMarkdown(md)
        #expect(doc.title == "Kế hoạch quý")
        // Đoạn văn trước mọi nút thành một nút gốc (không mất chữ).
        #expect(doc.items == [
            Item("Mục tiêu chung của nhóm."),
            Item("Sản phẩm", children: [
                Item("Ra mắt bản 1.0", note: "Ưu tiên ổn định.\n\nKhông thêm tính năng mới.", children: [
                    Item("Sửa lỗi đồng bộ"), Item("Viết tài liệu"),
                ]),
                Item("Thu thập phản hồi"),
            ]),
            Item("Tuyển dụng", children: [
                Item("Kỹ sư iOS"),
                Item("Nhà thiết kế", note: "```\nmã không phải mục\n- cũng không phải mục\n```"),
            ]),
        ])
    }

    @Test func markdownWithoutHeadingsAndLeadingText() {
        let doc = Outline.parseMarkdown("Ý tưởng\n- a\n\t- b\n- c")
        #expect(doc.title == nil)
        #expect(doc.items == [Item("Ý tưởng"), Item("a", children: [Item("b")]), Item("c")])
        // Nhiều `#` cấp 1 thì đều là nút.
        #expect(Outline.parseMarkdown("# A\n# B").items == [Item("A"), Item("B")])
    }

    @Test func opmlParsesNotesAndNesting() throws {
        let opml = """
        <?xml version="1.0"?>
        <opml version="2.0"><head><title>Dự án &amp; việc</title></head><body>
          <outline text="Gốc" _note="dòng 1&#10;dòng 2">
            <outline title="Con không có text"/>
            <outline text="Con &lt;2&gt;"><outline text="Cháu"/></outline>
          </outline>
          <outline text="Gốc 2"/>
        </body></opml>
        """
        let doc = try Outline.parseOPML(Data(opml.utf8))
        #expect(doc.title == "Dự án & việc")
        #expect(doc.items == [
            Item("Gốc", note: "dòng 1\ndòng 2", children: [Item("Con không có text"), Item("Con <2>", children: [Item("Cháu")])]),
            Item("Gốc 2"),
        ])
        #expect(throws: Outline.ImportError.self) { try Outline.parseOPML(Data("<html><body/></html>".utf8)) }
        #expect(throws: Outline.ImportError.self) { try Outline.parseOPML(Data("không phải xml <".utf8)) }
    }

    /// Nhập vào canvas rồi xuất ra phải được cùng dàn ý (OPML và Markdown).
    @Test func importThenExportRoundTrips() throws {
        let source = Outline.Document(title: "T", items: [
            Item("Gốc A", note: "Ghi chú\nhai dòng", children: [
                Item("A1", children: [Item("A1a"), Item("A1b", note: "x & <y>")]),
                Item("A2"),
            ]),
            Item("Gốc B", children: [Item("B1")]),
        ])
        var state = CanvasState(canvas: CanvasID())
        var b = OperationBuilder(canvas: state.canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        let command = Outline.ImportOutline(source, origin: .zero)
        let tx = try Transaction.perform(command, on: &state, builder: &b)
        #expect(tx.created.count == 7)
        #expect(state.liveObjects.count == 7)
        #expect(Outline.items(from: state) == source.items)
        #expect(state.text(.body, of: command.rootIDs[0]) == "Ghi chú\nhai dòng")

        // Hai cây không chồng lên nhau.
        let frames = state.liveObjects.compactMap(state.frame(of:))
        for (i, f) in frames.enumerated() {
            for g in frames[(i + 1)...] {
                #expect(f.x + f.z <= g.x || g.x + g.z <= f.x || f.y + f.w <= g.y || g.y + g.w <= f.y)
            }
        }

        let viaOPML = try Outline.parseOPML(Data(Outline.opml(state, title: "T").utf8))
        #expect(viaOPML == source)
        let viaMarkdown = Outline.parseMarkdown(Outline.markdown(state, title: "T"))
        #expect(viaMarkdown == source)
    }

    @Test func largeImportIsQuick() throws {
        let items = (0 ..< 40).map { i in Item("Nhánh \(i)", children: (0 ..< 50).map { Item("Mục \(i).\($0)", note: "ghi chú") }) }
        var state = CanvasState(canvas: CanvasID())
        var b = OperationBuilder(canvas: state.canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        let start = ContinuousClock.now
        _ = try Transaction.perform(Outline.ImportOutline(.init(items: [Item("Gốc", children: items)]), origin: .zero),
                                    on: &state, builder: &b)
        #expect(state.liveObjects.count == 2041)
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test func emptyImportThrows() {
        var state = CanvasState(canvas: CanvasID())
        var b = OperationBuilder(canvas: state.canvas, clock: HybridLogicalClock(replica: ReplicaID()), now: 1)
        #expect(throws: Outline.ImportError.empty) {
            try Transaction.perform(Outline.ImportOutline(.init(items: []), origin: .zero), on: &state, builder: &b)
        }
    }
}
