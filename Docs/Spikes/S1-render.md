# Spike S1 — Render Metal

**Câu hỏi (TDD §11.1):** Metal + display list có đạt 120 fps với 5.000 node + 8.000 connector + text?
**Tiêu chí:** ≥ 118 fps trung bình trên M1 Pro và iPad Pro M2.

## Đã làm

| Phần | File |
|---|---|
| R-tree STR (culling) | `Packages/Core/Sources/Geometry/RTree.swift` |
| Camera (Double, toạ độ tương đối camera khi lên GPU) | `RenderEngine/Camera.swift` |
| Display list | `RenderEngine/DisplayList.swift` |
| LOD 3 mức theo TDD §4.4 | `RenderEngine/LOD.swift` |
| Shader: shape SDF instancing (bo góc, elip, thoi, mũi tên), connector capsule, glyph | `RenderEngine/Shaders.swift` |
| Glyph atlas Core Text (đúng dấu tiếng Việt) | `RenderEngine/GlyphAtlas.swift` |
| Renderer, triple buffering, đo CPU/GPU | `RenderEngine/CanvasRenderer.swift` |
| Benchmark offscreen + CLI | `RenderEngine/RenderBenchmark.swift`, `Engine/Benchmarks/RenderBench` |
| View tương tác + HUD + autopilot | `UI/Sources/CanvasUI/` |

Chạy lại: `cd Packages/Engine && swift run -c release RenderBench --snapshot /tmp/s1`

## Kết quả đo — Apple M2 (MacBook Air, GPU 10 nhân), 2026-12-08

Offscreen 1512×982 pt @2x (3024×1964 px), 600 frame/kịch bản, bản release.

| Kịch bản | CPU tb / p95 | GPU tb / p95 | fps tối đa (không vsync) | Thấy (shape / đoạn / glyph) |
|---|---|---|---|---|
| Toàn cảnh, LOD tối giản | 0.43 / 0.53 ms | 1.94 / 2.09 ms | 1153 | 5000 / 24000 / 0 |
| Zoom 30%, pan (LOD đầy đủ) | 0.18 / 0.22 ms | 0.98 / 1.04 ms | 2073 | 941 / 4726 / 11917 |
| Zoom 100%, pan | 0.04 / 0.04 ms | 0.54 / 0.63 ms | 3417 | 98 / 520 / 1249 |
| Zoom 5% → 150% → 5% | 0.25 / 0.51 ms | 1.16 / 1.96 ms | 1814 | 2230 / 10847 / 4801 |
| Stress: toàn scene, bỏ LOD | 0.54 / 0.72 ms | 2.27 / 2.43 ms | 985 | 5000 / 24000 / 62890 |

Ngân sách frame 120 Hz (TDD §4.1): CPU ≤ 4 ms, GPU ≤ 5 ms. Kịch bản nặng nhất dùng ~18% CPU và ~49% GPU ngân sách.
Chuẩn bị scene (R-tree + xếp 5.000 nhãn): 62 ms.

## Kết luận tạm

Trên M2 thường (yếu hơn M1 Pro về GPU), mọi kịch bản nằm trong ngân sách với dư địa lớn → hướng Metal + display list **khả thi**; chưa cần phương án Core Animation (ADR-005).

## Chưa xong để đóng spike

- [ ] Đo fps thật trên màn hình 120 Hz: M1 Pro (MacBook Pro) và iPad Pro M2, bật Autopilot trong HUD, kèm Instruments (Metal System Trace). Máy đo hiện tại chỉ có màn 60 Hz.
- [ ] Glyph MSDF: atlas bitmap hiện tại mờ khi zoom > 200%.
- [ ] Cập nhật tăng dần (R-tree, buffer chỉ ghi đối tượng dirty) thay cho dựng lại cả scene.
- [ ] Nét Pencil (PKCanvasView overlay) và stencil BPMN/UML tessellate.
- [ ] Shader biên dịch sẵn (.metallib) thay vì biên dịch lúc chạy.
