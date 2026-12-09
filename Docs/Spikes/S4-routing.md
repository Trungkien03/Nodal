# Spike S4 — Định tuyến connector vuông góc

**Câu hỏi (TDD §11.1):** định tuyến vuông góc có tính lại 200 connector trong 16 ms không?
**Tiêu chí:** ≤ 16 ms/frame khi kéo trên M1 Pro. **Dự phòng nếu không đạt:** giữ đường tạm khi kéo, tính đầy đủ khi thả.

**Kết luận: đạt, không cần phương án dự phòng.** 200 connector trên sơ đồ 500 nút: 12,7–14,5 ms một luồng,
3,5–3,7 ms khi chia đều cho các lõi. Khi kéo chỉ tính lại connector nối vào nút đang kéo: < 1 ms mỗi bước.

## Thuật toán

`Packages/Engine/Sources/LayoutEngine/OrthogonalRouter.swift`

- **Lưới thưa riêng cho từng connector**, trong vùng bao hai đầu nới thêm 56 pt. Đường lưới đi qua mép các vật
  cản trong vùng (đã nới lề 14 pt), điểm ra của cổng, và đường giữa khe hở giữa hai nút.
- **A\*** với trạng thái (nút lưới, hướng): mỗi lần rẽ bị phạt 40 pt. Heuristic = Manhattan + số lần rẽ tối thiểu
  theo hướng hiện tại × phạt rẽ. Heuristic không vượt chi phí thật nên đường vẫn tối ưu, nhưng cắt bớt
  khoảng một nửa số bước A*.
- **Cổng tự chọn:** trung điểm một trong bốn cạnh mỗi đầu, đường ra vuông góc với cạnh.
- **Connector dài** (vùng có hàng trăm vật cản, lưới tới 520.000 nút, 100–210 ms): bỏ bớt đường lưới, còn
  ≤ 120 mỗi trục. Cạnh lưới bị chặn khi chạm phần trong vật cản, nên đường vẫn không cắt nút. Đường dài nhất còn 0,7 ms.
- Không tìm được đường: nới vùng, tối đa 3 lần, rồi trả đường gấp khúc đơn giản (`avoidsObstacles = false`).
- `routeAll`: chia connector cho các lõi bằng `DispatchQueue.concurrentPerform`. Kết quả giống hệt khi chạy
  tuần tự (có test).

## Đo — 2026-12-09, Mac M2 (4P + 4E), bản tối ưu

`swift test -Xswiftc -O --scratch-path .build-opt --filter OrthogonalRouterTests` (trong `Packages/Engine`);
`--filter DiagramSceneTests` (trong `Packages/UI`).

| Kịch bản | Kết quả |
|---|---|
| 200 connector, 500 nút (bộ định tuyến), một luồng | trung vị 12,7–14,5 ms |
| Như trên, song song 8 lõi | trung vị 3,5–3,7 ms |
| Sơ đồ 500 nút / 210 connector trong SceneBuilder: dựng lại toàn bộ | 8,3 ms |
| Kéo nút có ~12 connector: mỗi bước | 0,88 ms |
| Connector phải dùng đường dự phòng | 0 |

Quá trình tối ưu, cùng bộ dữ liệu (một luồng):
- Bản đầu: 34,5 ms.
- Heuristic tính cả số lần rẽ tối thiểu: 19,4 ms.
- Vòng lặp A* dùng con trỏ bộ đệm: 17,7 ms.
- Bỏ bớt đường lưới cho connector dài: 12,7–14,5 ms.

Test kiểm tra mọi đoạn đường đều ngang hoặc dọc, đầu và cuối nằm trên mép nút, và không cắt nút nào. Có 20 sơ đồ
ngẫu nhiên, 25 connector dài xuyên sơ đồ 500 nút, và các trường hợp riêng: thẳng hàng, tường chắn, đích bị bao kín.

M1 Pro (8P + 2E) có nhiều lõi hiệu năng hơn M2, nên bản song song dự kiến không chậm hơn. Chưa đo trên máy thật.

## Đã đưa vào app

- `CreateEdge` (đối tượng `.edge` với trường `source`/`target`). Đường đi không lưu, tính khi vẽ.
- Xoá nút thì xoá luôn connector nối vào nó, trong cùng bước undo.
- `SceneBuilder` vẽ connector có mũi tên; khi kéo chỉ định tuyến lại connector của nút đang kéo.
- Nút **Nối** (⌘K): chọn hai nút (⇧-nhấp) rồi nối từ nút bên trái/trên sang nút còn lại.
- Dàn ý (Markdown/OPML) bỏ qua connector.

## Việc còn lại

- Chọn chiều nối và cổng bằng tay: kéo từ cổng của nút; nhãn trên connector; chọn/xoá connector (hit-test theo
  khoảng cách tới đoạn).
- Tách các connector chạy chồng lên nhau trên cùng một đường (nudging), giảm số chỗ cắt nhau giữa connector.
- Đo trên M1 Pro và iPad thật (cùng việc đóng S1).
