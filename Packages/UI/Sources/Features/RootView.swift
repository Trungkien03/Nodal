import CanvasUI
import DesignSystem
import DocumentStore
import Geometry
import LiveSession
import NodalCore
import NodalCRDT
import SearchIndex
import SyncEngine
import SwiftData
import SwiftUI

/// Màn hình gốc dùng chung cho macOS, iPadOS, iOS.
public struct RootView: View {
    enum Item: Hashable {
        case canvas(CanvasID)
    }

    @State private var library: LibraryStore?
    @State private var services: AppServices?
    @State private var cloudStatus: CloudSync.Status = .off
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
    @State private var showingGallery = false
    /// Mẫu chờ dựng vào canvas vừa tạo (dựng khi document mở xong).
    @State private var pendingTemplates: [CanvasID: CanvasTemplate] = [:]
    @Environment(\.scenePhase) private var scenePhase
    /// SharePlay: phiên đang tham gia, bộ điều phối của canvas đang mở, editor để hiện con trỏ.
    @State private var live = LiveSessionCenter()
    @State private var collaboration: LiveCollaboration?
    @State private var openEditor: CanvasEditor?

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
                            Button("Canvas mới", systemImage: "plus") { showingGallery = true }
                                .keyboardShortcut("n")
                                .help("Canvas mới từ mẫu (⌘N)")
                            CloudStatusButton(status: cloudStatus) {
                                Task { await services?.cloud?.syncNow() }
                            }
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
        .sheet(isPresented: $showingGallery) {
            TemplateGallery { template in
                if let library { createCanvas(in: library, from: template) }
            }
        }
        .task { loadLibrary() }
        .task { await live.observe() }
        .onChange(of: live.canvasID) { _, id in
            // Nhận lời mời (hoặc tự bắt đầu): mở đúng canvas, tạo trống nếu máy này chưa có.
            guard let id, let session = live.session else { return connectCollaboration()  }
            _ = try? library?.ensureCanvas(id, title: session.activity.title)
            if selection != .canvas(id) { selection = .canvas(id) } else { connectCollaboration() }
        }
        .task(id: services == nil) {
            guard let cloud = services?.cloud else { return }
            for await status in await cloud.statusUpdates() { cloudStatus = status }
        }
        .task(id: selection) { await openSelection() }
        .onChange(of: scenePhase) { _, phase in
            // Vào nền: ghi snapshot để lần mở sau nhanh và không mất dữ liệu.
            guard phase != .active else { return }
            let document = open?.document, cloud = services?.cloud
            Task {
                try? await document?.writeSnapshot()
                await cloud?.syncNow()
            }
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
                                 reveal: $reveal, onOpen: scheduleIndexing,
                                 onEditorReady: { editor in openEditor = editor; connectCollaboration() }) { state in
                    try? library.noteChange(id, nodeCount: state.liveObjects.count)
                    scheduleIndexing(state)
                    services?.canvasDidChange(id)
                }
                .id(id)
                .navigationTitle((try? library.meta(id))?.title ?? "Canvas")
                .toolbar {
                    ToolbarItem {
                        CollaborateButton(active: live.canvasID == id, count: live.participantCount) {
                            if live.canvasID == id {
                                live.leave()
                            } else {
                                let title = (try? library.meta(id))?.title ?? "Canvas"
                                Task { await live.start(canvasID: id, title: title) }
                            }
                        }
                    }
                }
                .alert("SharePlay", isPresented: Binding(get: { live.lastError != nil }, set: { if !$0 { live.clearError() } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(live.lastError ?? "") }
            } else if let errorMessage {
                ContentUnavailableView("Không mở được canvas", systemImage: "exclamationmark.triangle",
                                       description: Text(errorMessage))
            } else {
                ProgressView()
            }
        case nil:
            ContentUnavailableView {
                Label("Chọn một canvas", systemImage: "square.on.square.dashed")
            } description: {
                Text("Hoặc tạo canvas mới từ một mẫu.")
            } actions: {
                Button("Canvas mới…") { showingGallery = true }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func loadLibrary() {
        guard library == nil else { return }
        do {
            let library = try LibraryStore(root: AppLibrary.root)
            searchIndex = try? SearchIndex(url: AppLibrary.root.appending(path: "search.sqlite"))
            if try library.canvases().isEmpty {
                // Lần đầu mở app: một lưu đồ mẫu để thấy ngay cách vẽ.
                let first = try library.createCanvas(title: "Canvas đầu tiên")
                pendingTemplates[first.canvasID] = CanvasTemplate(kind: .flowchart)
            }
            self.library = library
            let services = AppServices(library: library, replica: AppLibrary.replica)
            self.services = services
            services.startSync()
            selection = try library.canvases().first.map { .canvas($0.canvasID) }
        } catch {
            errorMessage = "\(error)"
        }
    }

    /// Đóng canvas đang mở (ghi snapshot) rồi mở canvas được chọn.
    private func openSelection() async {
        guard case let .canvas(id) = selection, open?.id != id else { return }
        await closeOpenCanvas()
        guard let services, (try? services.library.meta(id)) != nil else { return }
        do {
            let document = try await services.documents.checkout(id)
            if let template = pendingTemplates.removeValue(forKey: id) {
                _ = try await document.perform(template.command(), undoable: false)
            }
            open = (id, document)
            errorMessage = nil
        } catch {
            errorMessage = "\(error)"
        }
    }

    private func closeOpenCanvas() async {
        guard let current = open else { return }
        disconnectCollaboration()
        openEditor = nil
        open = nil
        await services?.documents.release(current.id)
    }

    /// Nối canvas đang mở với phiên SharePlay nếu phiên là của canvas này.
    private func connectCollaboration() {
        guard let session = live.session, let open, session.activity.canvasID == open.id, let editor = openEditor else {
            disconnectCollaboration()
            return
        }
        guard collaboration == nil else { return }
        let document = open.document
        let transport = SharePlayTransport(session: session)
        Task {
            let local = await document.localOperations()
            let c = LiveCollaboration(transport: transport, name: editor.authorName,
                                      color: CanvasEditor.collaboratorColor(for: editor.authorName),
                                      apply: { ops in _ = try? await document.receive(ops) },
                                      history: { (try? await document.allOperations()) ?? [] },
                                      local: local)
            c.onPeersChange = { [weak editor] peers in
                editor?.remoteCursors = peers.compactMap { p in
                    guard let x = p.x, let y = p.y else { return nil }
                    return RemoteCursor(id: p.participant, name: p.name, color: p.color, point: Point(x, y),
                                        page: p.page, selection: p.selection)
                }
            }
            editor.onLocalCursor = { [weak editor, weak c] point, page in
                c?.updatePresence(x: point?.x, y: point?.y, page: page, selection: Array(editor?.selection ?? []))
            }
            c.start()
            collaboration = c
        }
    }

    private func disconnectCollaboration() {
        collaboration?.stop()
        collaboration = nil
        openEditor?.onLocalCursor = nil
        openEditor?.remoteCursors = []
    }

    private func createCanvas(in library: LibraryStore, from template: CanvasTemplate) {
        let title = template.kind == .blank ? "Canvas mới" : template.title
        guard let meta = try? library.createCanvas(title: title) else { return }
        if template.kind != .blank { pendingTemplates[meta.canvasID] = template }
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

/// Trạng thái iCloud trên thanh công cụ; bấm để đồng bộ ngay.
/// Nút SharePlay: mời cùng sửa canvas đang mở; khi đang cộng tác hiện số người và cho rời phiên.
struct CollaborateButton: View {
    let active: Bool
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(active ? "Đang cộng tác (\(count))" : "Cộng tác", systemImage: active ? "shareplay" : "person.2.wave.2")
        }
        .help(active ? "Rời phiên SharePlay" : "Cùng sửa canvas này qua SharePlay (trong cuộc gọi FaceTime)")
        .symbolEffect(.pulse, isActive: active)
    }
}

struct CloudStatusButton: View {
    let status: CloudSync.Status
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .help(title)
        .disabled(status == .off)
    }

    private var symbol: String {
        switch status {
        case .off: "icloud.slash"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .upToDate: "checkmark.icloud"
        case .noAccount: "person.crop.circle.badge.exclamationmark"
        case .accountNeedsAttention: "exclamationmark.icloud"
        case .failed: "exclamationmark.icloud"
        }
    }

    private var title: String {
        switch status {
        case .off: "Đồng bộ iCloud đang tắt"
        case .syncing: "Đang đồng bộ iCloud…"
        case .upToDate: "Đã đồng bộ iCloud"
        case .noAccount: "Chưa đăng nhập iCloud: dữ liệu chỉ lưu trên máy này"
        case .accountNeedsAttention: "iCloud tạm không dùng được: kiểm tra Apple Account trong Cài đặt hệ thống"
        case let .failed(message): "Lỗi đồng bộ iCloud: \(message)"
        }
    }
}
