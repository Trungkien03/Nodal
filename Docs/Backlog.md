# Việc đang chờ phụ thuộc

Những việc không làm được cho tới khi có thứ ở cột "Cần". Cập nhật khi gỡ được phụ thuộc.

| Việc | Cần | Ghi chú |
|---|---|---|
| Bật capability iCloud/CloudKit, App Groups, Group Activities, Push | Apple Developer Team (`DEVELOPMENT_TEAM` trong `Config/Shared.xcconfig`) | Mở khoá các dòng dưới |
| `CloudKitSyncServer` (CKSyncEngine) + đo độ trễ 2 thiết bị — đóng spike S2 | Team + iCloud container + 2 thiết bị | Logic đồng bộ đã xong, xem `Docs/Spikes/S2-sync.md` |
| Chia sẻ canvas (CKShare) | Team + iCloud | |
| Thư viện trong App Group (widget, Share Extension, App Intents đọc được) | Team (App Group ID) | Hiện ở Application Support |
| Extension: Widget, Quick Look, Thumbnail, Share | Team (App Group) | `Apps/Extensions/README.md` |
| SharePlay (spike S5) | Team + Group Activities + 2 thiết bị trong FaceTime | `LiveSession` mới có `NodalActivity` |
| Đóng spike S1: fps thật ≥ 118 | MacBook Pro M1 Pro + iPad Pro M2, màn 120 Hz | Offscreen đã đạt, xem `Docs/Spikes/S1-render.md` |
| AI trên máy (spike S6): đánh giá chất lượng tiếng Việt | 5 người dùng thử | `Intelligence` mới có protocol |
| Tên sản phẩm chính thức, bundle ID | Quyết định của bạn (PRD §8.4) | Đang dùng `com.example.nodal` |
| Duyệt ADR-002 (CRDT văn bản: Fugue tự viết) | Quyết định của bạn | `Docs/ADR/002-crdt-van-ban.md`, bằng chứng `Docs/Spikes/S3-text-crdt.md` |
| Cổng hiệu năng trong CI (`swift test -c release`) | Sửa lỗi link SwiftUI ở FeaturesTests của toolchain | Đo tạm bằng `-Xswiftc -O` |
