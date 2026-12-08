# Spike S2 — Đồng bộ qua OpBatch

**Câu hỏi (TDD §11.1):** OpBatch + CKSyncEngine có hội tụ đúng khi offline dài, đổi thứ tự, gửi trùng?
**Tiêu chí:** 0 sai lệch qua 1.000 kịch bản; độ trễ ≤ 10 s.

## Thiết kế đã hiện thực

- **Log op chính là outbox.** Op của replica này nằm sau `uploadCursor` (lưu trong `state.sqlite`) là op chưa
  được server xác nhận. App bị tắt bất kỳ lúc nào: mở lại đọc log từ `min(snapshot, uploadCursor)` và dựng lại outbox.
- **Đẩy:** lấy các bản ghi đầu outbox thành lô ≤ 400 op, tên lô tất định (`replica-đầu-cuối`). Con trỏ chỉ tiến
  sau khi server xác nhận. Mất phản hồi → gửi lại cùng tên → server coi là trùng.
- **Kéo:** op ghi vào log trước, token server lưu sau. Mất token → nhận lại, CRDT bỏ qua trùng; op không làm đổi
  state không được ghi thêm vào log.
- **CloudKit:** zone `Canvas-<id>`, record `OpBatch` (payload JSON nén LZFSE, ≤ 900 KB). Codec kiểm thử được
  không cần tài khoản.

| File | Nội dung |
|---|---|
| `Engine/Sources/DocumentStore/CanvasDocument.swift` | outbox, `nextUpload`, `confirmUpload`, `serverToken` |
| `Engine/Sources/SyncEngine/CanvasSync.swift` | push / pull |
| `Engine/Sources/SyncEngine/CloudRecordCodec.swift` | OpBatch ↔ CKRecord |
| `Engine/Sources/SyncEngine/InMemorySyncServer.swift` | server giả có chèn lỗi |
| `Engine/Tests/SyncEngineTests/SyncSimulationTests.swift` | mô phỏng |

## Kết quả mô phỏng — 2026-12-08

`NODAL_SYNC_SCENARIOS=1000 swift test --filter SyncEngineTests` (trong `Packages/Engine`): **1.000/1.000 kịch bản đạt, 7,7 s.**

Mỗi kịch bản: 3 máy, 40 bước ngẫu nhiên (sửa, đẩy, kéo, offline/online, app bị tắt không đóng). Server lỗi:
15% lưu thất bại, 15% lưu được nhưng mất phản hồi, 15% kéo thất bại, 30% trả trùng, luôn xáo thứ tự, trang 1–4 lô.
Sau khi hết lỗi và đồng bộ đủ: mọi máy cùng state, outbox rỗng, mọi nút từng được tạo đều còn, mở lại từ đĩa vẫn
đúng, cây không có chu trình.

## Chưa xong để đóng spike (cần Development Team)

- [ ] `CloudKitSyncServer` bọc CKSyncEngine (delegate, lưu `State.Serialization`, push notification).
- [ ] Đo độ trễ thật giữa 2 thiết bị (tiêu chí ≤ 10 s).
- [ ] Lô > 900 KB → CKAsset; zone `Library` cho metadata; CKShare.
