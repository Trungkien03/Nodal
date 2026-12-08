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
                    VStack(alignment: .leading, spacing: 2) {
                        Label(meta.title, systemImage: meta.isPinned ? "pin.fill" : "point.3.connected.trianglepath.dotted")
                        Text("\(meta.nodeCount) nút · \(meta.modifiedAt.formatted(.relative(presentation: .named)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
            Section("Phát triển") {
                Label("Spike S1 · Render", systemImage: "speedometer").tag(RootView.Item.renderBenchmark)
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
