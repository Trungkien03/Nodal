# Spike S3 — CRDT văn bản: Automerge-swift hay Fugue tự viết

**Câu hỏi (TDD §11.1):** ghi chú (Knowledge, nhãn node dài) dùng CRDT chuỗi nào?
**Tiêu chí:** mở ghi chú 5.000 từ ≤ 100 ms · app nặng thêm ≤ 5 MB · hội tụ đúng. Kết quả quyết định ADR-002.

**Kết luận: dùng Fugue tự viết** (`NodalCRDT.TextCRDT`). Cả hai phương án đều qua tiêu chí, nhưng Fugue mở nhanh
gấp 4, hợp nhất nhanh gấp 10, gần như không làm app nặng thêm, và ăn khớp với log op / đồng bộ đã có.

## Fugue đã hiện thực

`Packages/Core/Sources/NodalCRDT/TextCRDT.swift` — thuật toán Fugue (Weidner & Kleppmann 2023): mỗi ký tự là
con trái/phải của một ký tự khác, văn bản là duyệt trung thứ tự, anh em xếp theo `(seq, replica)`.

- **Không xen kẽ:** hai người gõ cùng chỗ (gõ xuôi hay gõ lùi) thì đoạn của mỗi người vẫn liền nhau.
- **Op gộp đoạn:** `insert(start, parent, side, text)`: ký tự k > 0 có id `seq+k`, là con phải ký tự trước;
  `delete(replica, seqs: ClosedRange)`. Một lần gõ một từ = một op.
- **Nhận sai thứ tự / trùng:** op tới trước cha được giữ chờ; áp lại op cũ không đổi gì.
- **Bố cục để chạy nhanh:** ID nội bộ `UInt64` (replica đã intern << 32 | seq); phần tử theo thứ tự văn bản
  chia khối ≤ 1.024, mỗi khối nhớ số ký tự hiển thị → tìm vị trí và chèn gần O(√n).
- **Snapshot nhị phân** (`NTX2`): gộp đoạn gõ liền thành một bản ghi varint + UTF-8; không cần sắp xếp khi mở.
- **Dựng một lượt từ op** (`init(replaying:)`), O(n log n).
- Ký tự = grapheme của Swift (`Character`), giữ trọn dấu tiếng Việt kể cả dạng tổ hợp (NFD).

Test (`Packages/Core/Tests/NodalCRDTTests/TextCRDTTests.swift`): 200 kịch bản ngẫu nhiên 3 replica nhận op xáo
trộn + trùng lặp; văn bản dài nhiều khối so với mô hình `String`; dựng từ op và từ snapshot khớp áp từng op;
không xen kẽ; grapheme tiếng Việt. Tất cả đạt.

## Đo — 2026-12-08, Mac M2, build release

`cd Spikes/S3Text && swift run -c release S3Bench`. Ghi chú mô phỏng: 5.048 từ (24.692 ký tự, 28.854 phần tử
kể cả bia mộ) gõ tiếng Việt có dời con trỏ và xoá; cùng chuỗi sửa áp vào cả hai thư viện, kiểm tra ra cùng văn
bản. Trung vị 21 lần.

| | Fugue | Automerge-swift 0.7.2 |
|---|---|---|
| **Mở ghi chú** (tiêu chí ≤ 100 ms) | **3,6 ms** từ snapshot · 5,4 ms snapshot + 200 op đuôi log | 13,8 ms (`Document(data)` + `text`) |
| Dựng lại toàn bộ từ op (khi không có snapshot) | 12 ms (mỗi từ một op) · 20 ms (mỗi phím một op) | — |
| Chèn một từ giữa văn bản | 0,002 ms | 0,12 ms |
| Hợp nhất 500 sửa đổi đồng thời | 1,6 ms | 17,7 ms |
| Kích thước lưu | snapshot 59 KB | 34 KB |
| **App nặng thêm** (tiêu chí ≤ 5 MB, arm64 đã strip) | **≈ 0,07 MB** (`__TEXT` của TextCRDT) | **+3,69 MB** (4.108.464 − 414.432 byte) |
| Hội tụ | đạt (test thuộc tính) | đạt (thư viện trưởng thành) |

Kích thước Automerge đo bằng hai binary tối giản `SizeBaseline` / `SizeAutomerge`; app dùng thêm API (marks,
sync, patch) thì còn lớn hơn. Bản phân phối `automergeFFI.xcframework` tải về 54 MB (thư viện tĩnh iOS 24 MB).

## Vì sao chọn Fugue (đề xuất ADR-002)

1. **Đạt tiêu chí với biên rộng:** mở 3,6 ms (ngân sách 100 ms); không ăn vào ngân sách 5 MB, trong khi Automerge
   dùng 74%.
2. **Một mô hình dữ liệu, một đường đồng bộ:** op văn bản đi chung log op, outbox, `OpBatch`, CKRecord với op canvas
   (S2). Automerge mang theo tài liệu, lịch sử và giao thức sync riêng; phải bọc nó trong op của mình hoặc chạy hai hệ.
3. **Không FFI Rust/binary đóng gói:** build, debug, Swift 6 concurrency và kiểm duyệt bảo mật đơn giản hơn.
4. **Chất lượng hợp nhất:** Fugue đảm bảo không xen kẽ cả khi gõ lùi; nhanh hơn 10 lần khi hợp nhất.

**Đánh đổi chấp nhận:** tự chịu trách nhiệm đúng đắn (giảm bằng test thuộc tính, chạy mỗi lần CI); chưa có
định dạng (marks) và lịch sử như Automerge.

## Đã tích hợp vào app (2026-12-08)

| Phần | Ở đâu |
|---|---|
| Op `Payload.text(object, field, TextOp)`, trường `Field.body` | `NodalCRDT/Operation.swift` |
| `ObjectRecord.texts` (lưu trong snapshot SQLite dạng snapshot `NTX2`), đọc snapshot cũ không có trường này | `NodalCRDT/CanvasState.swift` |
| `TextOp` mã hoá nhị phân (base64 trong JSON): mỗi phím < 400 byte log (có test) | `NodalCRDT/TextCRDT.swift` |
| Lệnh `EditText(base → new)`: tự dời chỗ sửa khi op từ máy khác tới giữa chừng (`TextChange.rebased`) | `NodalCRDT/CanvasCommands.swift` |
| `CanvasDocument.perform(_:undoable: false)`: gõ chữ dùng undo của ô soạn thảo, không vào ngăn undo canvas | `DocumentStore/CanvasDocument.swift` |
| `CanvasEditor.editText` gửi các lần sửa nối tiếp; ô `NoteEditor` trong inspector | `CanvasUI/` |
| Ô soạn thảo hệ thống TextKit 2 (`NSTextView` / `UITextView`): op từ xa vá đúng đoạn đổi, giữ con trỏ và vùng chọn; không gửi chữ tạm của bộ gõ (Telex) cho tới khi chốt; undo riêng của ô ghi chú | `CanvasUI/NoteEditor.swift`, `NoteTextSync.swift` |
| Tìm kiếm cả nội dung ghi chú | `SearchIndex`, `Features/RootView.swift` |

Mở ghi chú đi đường snapshot (mỗi 500 op) + đuôi log ≤ 500 op, nên không phải giải mã toàn bộ log JSON.

## Việc còn lại

- **Con trỏ người khác:** neo theo `CharID`, gửi qua kênh hiện diện SharePlay (chờ spike S5).
- **Vá nhiều chỗ:** op từ xa ở nhiều nơi cùng lúc hiện được gộp thành một đoạn vá (từ chỗ đổi đầu tới chỗ đổi
  cuối); con trỏ nằm giữa đoạn đó về cuối đoạn. Dùng diff nhiều đoạn nếu thấy khó chịu khi dùng thật.
- **Undo sau op từ xa:** khi vá op từ xa, các bước undo của ô ghi chú bị xoá (vị trí đã lệch). Làm undo theo
  `CharID` nếu cần giữ.
- **Định dạng chữ:** đậm/nghiêng/link kiểu Peritext — mark neo vào `CharID` hai đầu, LWW theo HLC.
- **Gộp op khi đẩy lên server:** các op chèn liên tiếp của cùng replica nối được thành một đoạn.
- **Thu gom bia mộ** khi mọi replica đã thấy (cần vector phiên bản từ sync).
- **Hiệu năng mỗi phím** với ghi chú rất dài: `CanvasDocument` chép state trước khi áp (copy-on-write chép bảng
  vị trí của `TextCRDT`). Chưa đo với ghi chú rất dài; đo và tối ưu khi cần.
- Snapshot văn bản không chứa op còn chờ cha; khi làm nén log phải giữ lại các op đó.
