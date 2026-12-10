import Foundation
import NodalCore
import NodalCRDT
import Observation

/// Vị trí con trỏ và vùng chọn của một người trong phiên cộng tác.
public struct LivePresence: Codable, Sendable, Equatable {
    public var participant: String
    public var name: String
    public var color: UInt32
    /// Toạ độ thế giới; nil = con trỏ đang ở ngoài canvas.
    public var x: Double?
    public var y: Double?
    public var page: ObjectID?
    public var selection: [ObjectID]

    public init(participant: String, name: String, color: UInt32, x: Double? = nil, y: Double? = nil,
                page: ObjectID? = nil, selection: [ObjectID] = []) {
        self.participant = participant
        self.name = name
        self.color = color
        self.x = x
        self.y = y
        self.page = page
        self.selection = selection
    }
}

/// Tin nhắn giữa những người cùng sửa một canvas.
public enum LiveMessage: Codable, Sendable, Equatable {
    /// Người mới vào: ai đang trong phiên gửi lại lịch sử op.
    case hello
    /// Lịch sử op (chia lô) để người mới dựng lại đúng state.
    case history([NodalCRDT.Operation])
    /// Op vừa tạo trên máy gửi.
    case operations([NodalCRDT.Operation])
    case presence(LivePresence)
    case bye
}

/// Kênh gửi/nhận tin nhắn (SharePlay, hoặc bộ giả trong test).
public protocol LiveTransport: AnyObject, Sendable {
    /// Mã của mình trong phiên.
    var localParticipant: String { get }
    /// - reliable: op và lịch sử cần đến đủ, đúng thứ tự; con trỏ thì không (mất vài gói không sao).
    func send(_ message: LiveMessage, reliable: Bool) async throws
    /// Tin nhắn đến kèm mã người gửi.
    func incoming() -> AsyncStream<(LiveMessage, String)>
    /// Tập người đang trong phiên (để bỏ con trỏ của người đã rời).
    func participants() -> AsyncStream<Set<String>>
}

/// Điều phối cộng tác thời gian thực cho một canvas đang mở:
/// phát op cục bộ, áp op nhận được (CRDT nên thứ tự đến không quan trọng), đồng bộ con trỏ ≤ 30 Hz,
/// gửi lịch sử cho người mới vào.
@MainActor
@Observable
public final class LiveCollaboration {
    public static let historyBatch = 200
    public static let presenceInterval: Duration = .milliseconds(33)

    /// Người khác trong phiên (không gồm mình), theo mã.
    public private(set) var peers: [String: LivePresence] = [:]
    @ObservationIgnored public var onPeersChange: (([LivePresence]) -> Void)?

    @ObservationIgnored private let transport: any LiveTransport
    @ObservationIgnored private var me: LivePresence
    @ObservationIgnored private let apply: @Sendable ([NodalCRDT.Operation]) async -> Void
    @ObservationIgnored private let history: @Sendable () async -> [NodalCRDT.Operation]
    @ObservationIgnored private let local: AsyncStream<[NodalCRDT.Operation]>
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var lastPresence: ContinuousClock.Instant?
    @ObservationIgnored private var presenceFlush: Task<Void, Never>?

    /// - apply: đưa op nhận được vào document (`CanvasDocument.receive`).
    /// - history: toàn bộ op của document (`CanvasDocument.allOperations`).
    /// - local: luồng op cục bộ (`CanvasDocument.localOperations()`), lấy trước khi `start`.
    public init(transport: any LiveTransport, name: String, color: UInt32,
                apply: @escaping @Sendable ([NodalCRDT.Operation]) async -> Void,
                history: @escaping @Sendable () async -> [NodalCRDT.Operation],
                local: AsyncStream<[NodalCRDT.Operation]>) {
        self.transport = transport
        self.me = LivePresence(participant: transport.localParticipant, name: name, color: color)
        self.apply = apply
        self.history = history
        self.local = local
    }

    public func start() {
        guard tasks.isEmpty else { return }
        let transport = transport
        tasks.append(Task { [weak self] in
            for await (message, sender) in transport.incoming() {
                await self?.handle(message, from: sender)
            }
        })
        tasks.append(Task { [local] in
            for await ops in local {
                try? await transport.send(.operations(ops), reliable: true)
            }
        })
        tasks.append(Task { [weak self] in
            for await present in transport.participants() {
                self?.prune(keeping: present)
            }
        })
        tasks.append(Task { [weak self] in
            try? await transport.send(.hello, reliable: true)
            // Gửi lịch sử của mình: người đã trong phiên cũng nhận được phần mình sửa khi offline.
            await self?.sendHistory()
        })
    }

    public func stop() {
        let transport = transport
        Task { try? await transport.send(.bye, reliable: true) }
        for t in tasks { t.cancel() }
        tasks.removeAll()
        presenceFlush?.cancel()
        peers = [:]
        onPeersChange?([])
    }

    /// Cập nhật con trỏ của mình; gửi tối đa ~30 lần/giây, lần cuối luôn được gửi.
    public func updatePresence(x: Double?, y: Double?, page: ObjectID?, selection: [ObjectID]) {
        me.x = x
        me.y = y
        me.page = page
        me.selection = selection
        let now = ContinuousClock.now
        if let last = lastPresence, now - last < Self.presenceInterval {
            guard presenceFlush == nil else { return }
            presenceFlush = Task { [weak self] in
                try? await Task.sleep(until: last + Self.presenceInterval)
                guard !Task.isCancelled else { return }
                self?.presenceFlush = nil
                self?.sendPresence()
            }
            return
        }
        sendPresence()
    }

    private func sendPresence() {
        lastPresence = .now
        let message = LiveMessage.presence(me), transport = transport
        Task { try? await transport.send(message, reliable: false) }
    }

    private func sendHistory() async {
        let ops = await history()
        guard !ops.isEmpty else { return }
        var start = 0
        while start < ops.count {
            let end = min(start + Self.historyBatch, ops.count)
            try? await transport.send(.history(Array(ops[start ..< end])), reliable: true)
            start = end
        }
    }

    func handle(_ message: LiveMessage, from sender: String) async {
        guard sender != transport.localParticipant else { return }
        switch message {
        case .hello:
            sendPresence()
            await sendHistory()
        case let .history(ops), let .operations(ops):
            await apply(ops)
        case var .presence(p):
            p.participant = sender
            peers[sender] = p
            notify()
        case .bye:
            if peers.removeValue(forKey: sender) != nil { notify() }
        }
    }

    private func prune(keeping present: Set<String>) {
        let before = peers.count
        peers = peers.filter { present.contains($0.key) }
        if peers.count != before { notify() }
    }

    private func notify() {
        onPeersChange?(peers.values.sorted { $0.name < $1.name })
    }
}
