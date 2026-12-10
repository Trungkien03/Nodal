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

## CloudKit thật (2026-12-09)

Team `7WWD56Z85U`, bundle ID `com.trungkien.nodal`, container `iCloud.com.trungkien.nodal` (cơ sở dữ liệu riêng).
Entitlements: `Config/NodalMac.entitlements`, `Config/NodalMobile.entitlements` (CloudKit + push);
iOS thêm `UIBackgroundModes = remote-notification` (`Config/NodalMobile-Info.plist`).

| File | Nội dung |
|---|---|
| `Engine/Sources/SyncEngine/CloudSync.swift` | bọc `CKSyncEngine`: gửi outbox, nhận record → `receive` + fsync trước khi engine lưu trạng thái, xử lý lỗi từng record, đổi tài khoản |
| `Engine/Sources/SyncEngine/CloudOutbox.swift` | lô đã xếp hàng; con trỏ upload chỉ tiến qua phần đầu đã xác nhận liền mạch |
| `Engine/Sources/DocumentStore/DocumentPool.swift` | một `CanvasDocument` mỗi canvas, dùng chung giữa màn hình sửa và đồng bộ |
| `UI/Sources/Features/AppLibrary.swift` | `AppServices`: khởi động đồng bộ, gửi sau 1 giây yên lặng khi canvas đổi |

Lỗi record: `serverRecordChanged` = lô đã có trên server (bất biến) → coi như đã lưu; `zoneNotFound` → tạo lại
zone rồi gửi lại; lỗi mạng, giới hạn tốc độ → CKSyncEngine tự thử lại.

**Trạng thái:** app ký đúng (entitlements và provisioning profile có container), chạy được. Mac dev hiện báo tài
khoản iCloud `temporarilyUnavailable`: cần xác minh lại Apple Account trong Cài đặt hệ thống. App tự bắt đầu
đồng bộ khi tài khoản sẵn sàng (theo dõi `CKAccountChanged`).

**Còn để đóng S2:** chạy trên 2 thiết bị cùng tài khoản, đo độ trễ (tiêu chí ≤ 10 s), kiểm tra offline dài.
