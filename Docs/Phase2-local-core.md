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
| Editor trên canvas: nhấp đúp tạo nút, kéo, Tab thêm nhánh con, Delete, đổi tên | `UI/Sources/CanvasUI/CanvasEditor*.swift` | Test đầu-cuối: thao tác → đĩa → mở lại |
| Cập nhật scene khi kéo: chỉ sửa nút đang kéo + connector nối với nó; cache xếp chữ; tái dùng buffer GPU | `CanvasUI/SceneBuilder.swift`, `RenderEngine/GlyphAtlas.swift` | 5.000 nút: kéo 3,4 ms/bước (trước ~180 ms), dựng lại 26–29 ms |
| `UndoManager` hệ thống: menu Edit, ⌘Z đúng ngữ cảnh (ô chữ vs canvas), cử chỉ iPad | `CanvasUI/CanvasEditor.swift` | |
| `receive` chỉ ghi op làm đổi state | `DocumentStore/CanvasDocument.swift` | Nhận trùng → 0 op ghi thêm |
| Thư viện nhiều canvas (SwiftData `CanvasMeta`): tạo ⌘N, đổi tên, ghim, xoá, nhận thư mục cũ | `DocumentStore/LibraryStore.swift`, `Features/LibrarySidebar.swift` | 4 test (lưu bền, xoá thư mục, nhận thư mục mồ côi) |

Thư viện tạm ở `~/Library/Application Support/Nodal/canvases/<id>/` (chưa có App Group).

Số đo hiệu năng ở bản build có `-O` trên M2 (`swift test -Xswiftc -O --scratch-path .build-opt --filter RebuildPerformance`).
`swift test -c release` hiện lỗi link SwiftUI trong FeaturesTests (toolchain), nên chưa dùng được làm cổng CI.

## Còn lại (không chặn spike S2)

- [ ] Dựng lại khi state đổi vẫn ~27 ms với 5.000 nút: làm tăng dần theo đối tượng đổi (cùng R-tree tăng dần).
- [ ] Nén log: gộp op cũ hơn snapshot; payload nhị phân thay JSON.
- [ ] Fractional index: thêm phần số nguyên độ dài thay đổi để khoá ngắn theo log.
- [ ] "Đã xoá gần đây" 30 ngày thay vì xoá hẳn canvas; Folder/Workspace trong thư viện.
- [ ] App Group khi có Development Team.
