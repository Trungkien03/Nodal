# Nodal

Visual workspace thuần Swift cho macOS, iPadOS, iOS 26+. Thiết kế: xem PRD v0.3 và Technical Design Document.

## Bắt đầu

```sh
make open    # mở Nodal.xcworkspace (luôn mở workspace, không mở .xcodeproj)
make test    # test 3 package bằng swift test
make test-xcode  # cùng bộ test qua scheme NodalMac (⌘U trong Xcode)
make deps    # kiểm tra quy tắc phụ thuộc
```

Bundle ID, Team và entitlements iCloud nằm trong `Config/`. `make mac` tự tạo provisioning profile (`-allowProvisioningUpdates`); máy mới cần đăng ký vào Team (`-allowProvisioningDeviceRegistration` hoặc mở bằng Xcode).

## Tính năng hiện có

- Thư viện nhiều canvas (⌘N, đổi tên, ghim, xoá), tìm kiếm không dấu xuyên mọi canvas.
- Canvas Metal: nhấp đúp thêm nút, kéo, Tab thêm nhánh (tự sắp xếp), Delete, ⇧⌘L sắp xếp, ⌘Z/⇧⌘Z.
- Ghi chú cho từng nút (CRDT văn bản Fugue, ADR-002): gõ cùng lúc trên nhiều máy không mất chữ, giữ con trỏ;
  tìm kiếm được cả nội dung ghi chú.
- Sơ đồ: nối hai nút (⌘K), connector vuông góc tự né nút (spike S4).
- Nhập dàn ý OPML/Markdown thành cây nút (tiêu đề, danh sách lồng nhau, đoạn văn thành ghi chú).
- Xuất PNG, PDF, SVG, Markdown, OPML (dàn ý kèm ghi chú).
- Lưu bằng log op CRDT + snapshot; đồng bộ iCloud qua CKSyncEngine (container `iCloud.com.trungkien.nodal`).

Việc đang chờ tài khoản/thiết bị: `Docs/Backlog.md`. Tiến độ: `Docs/Phase2-local-core.md`, `Docs/Spikes/`.

## Cấu trúc

```
Apps/
  NodalMac/          app macOS (target mỏng, chỉ ghép Features)
  NodalMobile/       app iPadOS + iOS
  Extensions/        widget, Quick Look, Share… (chưa tạo)
Packages/
  Core/              NodalCore · NodalCRDT · Geometry          — chỉ Foundation + simd
  Engine/            DocumentStore · LayoutEngine · RenderEngine · SyncEngine
                     LiveSession · SearchIndex · Knowledge · Interop · Intelligence
  UI/                DesignSystem · CanvasUI · Features
Config/              xcconfig dùng chung
Tools/               script CI
Resources/Stencils/  định nghĩa stencil
Docs/ADR/            quyết định kiến trúc
```

Phụ thuộc chỉ đi từ trên xuống: App → UI → Engine → Core. Trong Engine, module không import lẫn nhau, trừ `SyncEngine → DocumentStore` và `Interop → LayoutEngine`.

## Quy ước

- Swift 6, strict concurrency. Test dùng Swift Testing.
- Dữ liệu canvas chỉ thay đổi qua `Operation` (NodalCRDT); không ghi trực tiếp vào state.
- Code mới vào package phù hợp; app target chỉ chứa `@main`, Scene và menu.
- Thêm file nguồn vào `Apps/*` là đủ — Xcode tự đồng bộ thư mục, không cần sửa project.

## Capability cần bật (khi có team)

iCloud (CloudKit, container `iCloud.<bundle id>`), App Groups (`group.<bundle id>`), Group Activities (SharePlay), Push Notifications (cho CKSyncEngine).
