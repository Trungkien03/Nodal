# ADR-002 — CRDT cho văn bản

- **Trạng thái:** Đề xuất (chờ duyệt)
- **Ngày:** 2026-12-08
- **Bằng chứng:** `Docs/Spikes/S3-text-crdt.md`

## Bối cảnh

Ghi chú và nhãn dài cần sửa đồng thời trên nhiều thiết bị (CloudKit) và sau này cộng tác thời gian thực (SharePlay).
Canvas đã dùng LWW theo trường + log op + `OpBatch`. Cần một CRDT chuỗi: mở ghi chú 5.000 từ ≤ 100 ms, app nặng
thêm ≤ 5 MB, hội tụ đúng.

## Quyết định

Dùng **Fugue tự viết** (`NodalCRDT.TextCRDT`), không dùng Automerge-swift.

## Hệ quả

- (+) Mở 3,6 ms; app nặng thêm ≈ 0,07 MB (Automerge: 13,8 ms; +3,7 MB).
- (+) Op văn bản đi chung log, outbox, đồng bộ và CloudKit với op canvas; không có FFI Rust.
- (+) Không xen kẽ khi gõ đồng thời; hợp nhất nhanh.
- (−) Tự bảo trì: phải giữ bộ test thuộc tính trong CI.
- (−) Phải tự làm: định dạng chữ (Peritext), con trỏ từ xa, undo văn bản, thu gom bia mộ, mã hoá log nhị phân.

## Phương án đã cân nhắc

- **Automerge-swift 0.7.2:** trưởng thành, có marks và lịch sử; nhưng +3,7 MB, mô hình tài liệu và sync riêng,
  phụ thuộc binary Rust.
- **Yjs/Y-CRDT qua FFI:** cùng nhược điểm FFI như Automerge, không có binding Swift chính thức.
