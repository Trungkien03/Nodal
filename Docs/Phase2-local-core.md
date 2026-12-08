# Phase 2 — Lõi dữ liệu cục bộ

Mục tiêu: mọi thay đổi trên canvas là op CRDT thật, lưu bền trên máy, undo được. Điều kiện để làm spike S2 (đồng bộ).

## Đã xong

| Phần | File | Test |
|---|---|---|
| `CanvasState`: áp op giao hoán/lũy đẳng, nhận `set` trước `create`, giải chu trình cây | `Core/Sources/NodalCRDT/CanvasState.swift` | 200 kịch bản hội tụ ngẫu nhiên, 3 replica |
| Khoá thứ tự fractional + hậu tố replica | `NodalCRDT/FractionalIndex.swift` | 2.000 lần chèn ngẫu nhiên giữ thứ tự |
| `Command`, `Transaction`, undo chọn lọc | `NodalCRDT/Command.swift` | Undo không ghi đè sửa đổi sau của người khác |
| Command: `CreateNode`, `SetFrames`, `SetTitle`, `DeleteObjects` (kèm con cháu), `Reparent` | `NodalCRDT/CanvasCommands.swift` | |
| Log op: segment 4 MB, CRC32, fsync ≤ 1 s, cắt đuôi hỏng khi mở | `Engine/Sources/DocumentStore/OpLog.swift` | Ghi dở → mở lại vẫn đúng và ghi tiếp được |
| Snapshot `state.sqlite` (chỉ ghi đối tượng đổi) + vị trí log | `DocumentStore/SnapshotStore.swift` | Mở = snapshot + phát lại log phía sau |
| `CanvasDocument` actor: perform/undo/redo/receive, luồng `updates()` | `DocumentStore/CanvasDocument.swift` | |
| Editor trên canvas: nhấp đúp tạo nút, kéo, Tab thêm nhánh con, Delete, ⌘Z/⇧⌘Z, đổi tên | `UI/Sources/CanvasUI/CanvasEditor*.swift` | Test đầu-cuối: thao tác → đĩa → mở lại |

Thư viện tạm ở `~/Library/Application Support/Nodal/canvases/<id>/` (chưa có App Group).

## Còn lại của Phase 2

- [ ] Cập nhật display list tăng dần: hiện mỗi thay đổi (cả khi kéo) dựng lại toàn bộ scene — ổn với canvas nhỏ, chậm với hàng nghìn node.
- [ ] Bridge `UndoManager` hệ thống (menu Edit, cử chỉ 3 ngón trên iPad).
- [ ] Nén log: gộp op cũ hơn snapshot; payload nhị phân thay JSON.
- [ ] `receive` ghi cả op trùng vào log (đúng nhưng tốn chỗ) — lọc theo tập op đã thấy.
- [ ] Fractional index: thêm phần số nguyên độ dài thay đổi để khoá ngắn theo log.
- [ ] Thư viện nhiều canvas (SwiftData `CanvasMeta`), App Group khi có Development Team.
