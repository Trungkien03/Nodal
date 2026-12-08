# Icon Nodal

Nguồn: `Apps/Shared/AppIcon.icon` (định dạng Icon Composer, Liquid Glass, dùng chung cho macOS/iPadOS/iOS).
Mở file đó bằng Icon Composer (Xcode › Open Developer Tool) để chỉnh, xem chế độ Dark/Tinted/Clear.

| macOS | iPadOS |
|---|---|
| ![macOS](AppIcon-macOS.png) | ![iPadOS](AppIcon-iPadOS.png) |

**Ý tưởng:** chữ **N** được vẽ bằng 4 nút nối nhau — node + connector, đúng thứ người dùng tạo trong app.
Nút cuối (trên phải) màu cam san hô: ý tưởng/insight ở cuối mạch suy nghĩ.

| Lớp | File | Ghi chú |
|---|---|---|
| Nền | `icon.json` › fill | Gradient Display P3 `#548FFF → #2633C7` |
| Links (sau) | `Assets/links.svg` | Nét N trắng, kính, trong mờ 20% |
| Nodes (trước) | `Assets/nodes.svg`, `Assets/spark.svg` | 3 nút trắng + nút nhấn cam `#FFB36B → #FF6A4D` |

Màu nhấn trong app (`AccentColor`): Display P3 `#2F6FEB`, cùng tông với nền icon.
