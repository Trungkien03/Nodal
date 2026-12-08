# Extensions

Chưa tạo target. Thêm trong Xcode (File › New › Target) khi tới mốc tương ứng:

| Target | Mốc | Link được |
|---|---|---|
| NodalWidgets (WidgetKit) | v1.0 | NodalCore, DocumentStore, SearchIndex |
| NodalQuickLook, NodalThumbnail | v1.0 | NodalCore, DocumentStore (dùng `preview.png`) |
| NodalShare (Share Extension) | v1.0 | NodalCore, NodalCRDT, DocumentStore — là một replica riêng |
| App Intents | MVP | đặt trong app target hoặc một module Engine riêng |

Quy tắc: extension **không** link `CanvasUI` hay `RenderEngine` (TDD §2.2). `make deps` kiểm tra điều này.
