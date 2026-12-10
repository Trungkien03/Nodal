import DocumentStore
import NodalCore
import SearchIndex
import SwiftData
import SwiftUI

/// Danh sách canvas, tự cập nhật theo SwiftData.
struct LibrarySidebar: View {
    @Binding var selection: RootView.Item?
    let onRename: (CanvasMeta) -> Void
    let onDelete: (CanvasMeta) -> Void
    let onTogglePin: (CanvasMeta) -> Void
    let searchText: String
    let hits: [SearchIndex.Hit]
    let onOpenHit: (SearchIndex.Hit) -> Void

    @Query(sort: \CanvasMeta.modifiedAt, order: .reverse) private var canvases: [CanvasMeta]

    var body: some View {
        List(selection: $selection) {
            if !searchText.isEmpty {
                Section("Kết quả") {
                    let titles = Dictionary(canvases.map { ($0.canvasID, $0.title) }, uniquingKeysWith: { a, _ in a })
                    ForEach(canvases.filter { SearchNormalizer.fold($0.title).contains(SearchNormalizer.fold(searchText)) }) { meta in
                        Label(meta.title, systemImage: "rectangle.on.rectangle")
                            .tag(RootView.Item.canvas(meta.canvasID))
                    }
                    ForEach(hits, id: \.self) { hit in
                        Button { onOpenHit(hit) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(hit.title, systemImage: "circle.hexagongrid")
                                Text(titles[hit.canvas] ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section("Thư viện") {
                ForEach(canvases.filter(\.isPinned) + canvases.filter { !$0.isPinned }) { meta in
                    CanvasRow(meta: meta)
                        .tag(RootView.Item.canvas(meta.canvasID))
                    .contextMenu {
                        Button("Đổi tên…", systemImage: "pencil") { onRename(meta) }
                        Button(meta.isPinned ? "Bỏ ghim" : "Ghim", systemImage: meta.isPinned ? "pin.slash" : "pin") {
                            onTogglePin(meta)
                        }
                        Divider()
                        Button("Xoá…", systemImage: "trash", role: .destructive) { onDelete(meta) }
                    }
                }
            }
        }
        .overlay {
            if canvases.isEmpty {
                ContentUnavailableView("Chưa có canvas", systemImage: "square.on.square.dashed",
                                       description: Text("Bấm + để tạo canvas đầu tiên."))
            }
        }
        .navigationTitle("Nodal")
    }
}

/// Một dòng canvas: ô biểu tượng gradient theo màu icon app, tên, số đối tượng và thời gian sửa.
struct CanvasRow: View {
    let meta: CanvasMeta

    /// Mỗi canvas một cặp màu ổn định (lấy từ bảng màu icon).
    private var colors: [Color] {
        let pairs: [(Double, Double, Double, Double, Double, Double)] = [
            (0.33, 0.56, 1.0, 0.15, 0.2, 0.78),     // xanh trời → chàm
            (1.0, 0.70, 0.42, 1.0, 0.42, 0.30),     // mơ → san hô
            (0.18, 0.44, 0.92, 0.15, 0.2, 0.78),    // xanh nhấn → chàm
            (0.42, 0.78, 0.62, 0.18, 0.55, 0.45),   // bạc hà
        ]
        let p = pairs[Int(meta.canvasID.rawValue.uuid.0) % pairs.count]
        return [Color(red: p.0, green: p.1, blue: p.2), Color(red: p.3, green: p.4, blue: p.5)]
    }

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: meta.isPinned ? "pin.fill" : "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .shadow(color: colors[1].opacity(0.3), radius: 3, y: 1.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(meta.title).font(.body.weight(.medium)).lineLimit(1)
                Text("\(meta.nodeCount) đối tượng · \(meta.modifiedAt.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}
