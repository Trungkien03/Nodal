import CanvasUI
import DesignSystem
import DocumentStore
import NodalCore
import NodalCRDT
import SearchIndex
import SwiftData
import SwiftUI

/// Màn hình gốc dùng chung cho macOS, iPadOS, iOS.
public struct RootView: View {
    enum Item: Hashable {
        case canvas(CanvasID)
        case renderBenchmark
    }

    @State private var library: LibraryStore?
    @State private var selection: Item?
    @State private var open: (id: CanvasID, document: CanvasDocument)?
    @State private var errorMessage: String?
    @State private var renaming: CanvasMeta?
    @State private var renameText = ""
    @State private var deleting: CanvasMeta?
    @State private var searchIndex: SearchIndex?
    @State private var searchText = ""
    @State private var hits: [SearchIndex.Hit] = []
    @State private var reveal: ObjectID?
    @State private var indexTasks: [CanvasID: Task<Void, Never>] = [:]
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        Group {
            if let library {
                NavigationSplitView {
                    LibrarySidebar(selection: $selection,
                                   onRename: { renaming = $0; renameText = $0.title },
                                   onDelete: { deleting = $0 },
                                   onTogglePin: { try? library.togglePin($0) },
                                   searchText: searchText, hits: hits,
                                   onOpenHit: { hit in reveal = hit.object; selection = .canvas(hit.canvas) })
                        .searchable(text: $searchText, placement: .sidebar, prompt: "Tìm trong mọi canvas")
                        .task(id: searchText) {
                            try? await Task.sleep(for: .milliseconds(150)) // gõ liên tục: chỉ tìm khi dừng
                            hits = (try? await searchIndex?.search(searchText)) ?? []
                        }
                        .toolbar {
                            Button("Canvas mới", systemImage: "plus") { createCanvas(in: library) }
                                .keyboardShortcut("n")
                        }
                } detail: {
                    detail(library)
                }
                .modelContainer(library.container)
            } else if let errorMessage {
                ContentUnavailableView("Không mở được thư viện", systemImage: "exclamationmark.triangle",
                                       description: Text(errorMessage))
            } else {
                ProgressView()
            }
        }
        .task { loadLibrary() }
        .task(id: selection) { await openSelection() }
        .onChange(of: scenePhase) { _, phase in
            // Vào nền: ghi snapshot để lần mở sau nhanh và không mất dữ liệu.
            guard phase != .active, let document = open?.document else { return }
            Task { try? await document.writeSnapshot() }
        }
        .alert("Đổi tên canvas", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Tên", text: $renameText)
            Button("Huỷ", role: .cancel) {}
            Button("Đổi tên") { if let renaming { try? library?.rename(renaming, to: renameText) } }
        }
        .confirmationDialog("Xoá “\(deleting?.title ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Xoá canvas", role: .destructive) { if let deleting { Task { await delete(deleting) } } }
        } message: {
            Text("Không thể hoàn tác.")
        }
    }

    @ViewBuilder
    private func detail(_ library: LibraryStore) -> some View {
        switch selection {
        case let .canvas(id):
            if let open, open.id == id {
                CanvasEditorView(document: open.document, title: (try? library.meta(id))?.title ?? "Canvas",
                                 reveal: $reveal, onOpen: scheduleIndexing) { state in
                    try? library.noteChange(id, nodeCount: state.liveObjects.count)
                    scheduleIndexing(state)
                }
                .id(id)
                .navigationTitle((try? library.meta(id))?.title ?? "Canvas")
            } else if let errorMessage {
                ContentUnavailableView("Không mở được canvas", systemImage: "exclamationmark.triangle",
                                       description: Text(errorMessage))
            } else {
                ProgressView()
            }
        case .renderBenchmark:
            CanvasView(canvasID: CanvasID())
        case nil:
            ContentUnavailableView("Chọn một canvas", systemImage: "square.on.square.dashed")
        }
    }

    private func loadLibrary() {
        guard library == nil else { return }
        do {
            let library = try LibraryStore(root: AppLibrary.root)
            searchIndex = try? SearchIndex(url: AppLibrary.root.appending(path: "search.sqlite"))
            if try library.canvases().isEmpty { try library.createCanvas(title: "Canvas đầu tiên") }
            self.library = library
            selection = try library.canvases().first.map { .canvas($0.canvasID) }
        } catch {
            errorMessage = "\(error)"
        }
    }

    /// Đóng canvas đang mở (ghi snapshot) rồi mở canvas được chọn.
    private func openSelection() async {
        guard case let .canvas(id) = selection, open?.id != id else { return }
        await closeOpenCanvas()
        guard let library, let meta = try? library.meta(id) else { return }
        do {
            open = (id, try library.open(meta, replica: AppLibrary.replica))
            errorMessage = nil
        } catch {
            errorMessage = "\(error)"
        }
    }

    private func closeOpenCanvas() async {
        guard let current = open else { return }
        open = nil
        try? await current.document.close()
    }

    private func createCanvas(in library: LibraryStore) {
        guard let meta = try? library.createCanvas() else { return }
        selection = .canvas(meta.canvasID)
    }

    private func delete(_ meta: CanvasMeta) async {
        if open?.id == meta.canvasID {
            selection = nil
            await closeOpenCanvas()
        }
        do { try library?.delete(meta) } catch { errorMessage = "\(error)" }
        try? await searchIndex?.remove(canvas: meta.canvasID)
    }

    /// Cập nhật chỉ mục sau khi canvas đổi, gộp các thay đổi liên tiếp trong 1 giây.
    private func scheduleIndexing(_ state: CanvasState) {
        guard let searchIndex else { return }
        indexTasks[state.canvas]?.cancel()
        indexTasks[state.canvas] = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let entries = state.liveObjects.map { ($0, state.title(of: $0) ?? "", state.text(.body, of: $0)) }
            try? await searchIndex.index(canvas: state.canvas, entries: entries)
        }
    }
}
