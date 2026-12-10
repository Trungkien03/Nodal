import Combine
import Foundation
import GroupActivities
import NodalCore
import Observation

/// Hoạt động SharePlay: cùng sửa một canvas trong cuộc gọi FaceTime (ADR-006).
public struct NodalActivity: GroupActivity {
    public static let activityIdentifier = "app.nodal.canvas-session"

    public let canvasID: CanvasID
    public let title: String

    public init(canvasID: CanvasID, title: String) {
        self.canvasID = canvasID
        self.title = title
    }

    public var metadata: GroupActivityMetadata {
        var meta = GroupActivityMetadata()
        meta.title = title
        meta.subtitle = "Cùng vẽ trên Nodal"
        meta.type = .generic
        return meta
    }
}

/// Kênh SharePlay: op/lịch sử qua messenger tin cậy, con trỏ qua messenger không tin cậy.
public final class SharePlayTransport: LiveTransport, @unchecked Sendable {
    public let localParticipant: String
    private let session: GroupSession<NodalActivity>
    private let reliable: GroupSessionMessenger
    private let unreliable: GroupSessionMessenger

    @MainActor
    public init(session: GroupSession<NodalActivity>) {
        self.session = session
        localParticipant = session.localParticipant.id.uuidString
        reliable = GroupSessionMessenger(session: session, deliveryMode: .reliable)
        unreliable = GroupSessionMessenger(session: session, deliveryMode: .unreliable)
    }

    public func send(_ message: LiveMessage, reliable: Bool) async throws {
        try await (reliable ? self.reliable : unreliable).send(message)
    }

    public func incoming() -> AsyncStream<(LiveMessage, String)> {
        let (stream, continuation) = AsyncStream.makeStream(of: (LiveMessage, String).self)
        let tasks = [reliable, unreliable].map { messenger in
            Task {
                for await (message, context) in messenger.messages(of: LiveMessage.self) {
                    continuation.yield((message, context.source.id.uuidString))
                }
            }
        }
        continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
        return stream
    }

    public func participants() -> AsyncStream<Set<String>> {
        let (stream, continuation) = AsyncStream.makeStream(of: Set<String>.self)
        let session = session
        let task = Task { @MainActor in
            for await active in session.$activeParticipants.values {
                continuation.yield(Set(active.map(\.id.uuidString)))
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}

/// Theo dõi phiên SharePlay của app: nhận lời mời, bắt đầu, rời phiên.
@MainActor
@Observable
public final class LiveSessionCenter {
    /// Phiên đang tham gia (nil = không cộng tác).
    public private(set) var session: GroupSession<NodalActivity>?
    /// Số người trong phiên, gồm mình.
    public private(set) var participantCount = 0
    public private(set) var lastError: String?
    @ObservationIgnored private var watchers: [Task<Void, Never>] = []

    public init() {}

    public var canvasID: CanvasID? { session?.activity.canvasID }

    /// Chạy suốt đời app: mỗi phiên mới (do mình bắt đầu hoặc nhận từ FaceTime) được tham gia ngay.
    public func observe() async {
        for await session in NodalActivity.sessions() {
            adopt(session)
        }
    }

    /// Mời người khác cùng sửa canvas này qua SharePlay (trong cuộc gọi FaceTime, hoặc bảng chia sẻ hệ thống).
    public func start(canvasID: CanvasID, title: String) async {
        let activity = NodalActivity(canvasID: canvasID, title: title)
        switch await activity.prepareForActivation() {
        case .activationPreferred:
            do { _ = try await activity.activate() } catch { lastError = "\(error)" }
        case .activationDisabled:
            lastError = "SharePlay đang tắt. Hãy bắt đầu một cuộc gọi FaceTime rồi thử lại."
        case .cancelled:
            break
        @unknown default:
            break
        }
    }

    public func clearError() { lastError = nil }

    public func leave() {
        session?.leave()
        reset()
    }

    private func adopt(_ session: GroupSession<NodalActivity>) {
        self.session?.leave()
        reset()
        self.session = session
        session.join()
        watchers.append(Task { [weak self] in
            for await state in session.$state.values {
                if case .invalidated = state {
                    self?.reset()
                    return
                }
            }
        })
        watchers.append(Task { [weak self] in
            for await active in session.$activeParticipants.values {
                self?.participantCount = active.count
            }
        })
    }

    private func reset() {
        for w in watchers { w.cancel() }
        watchers.removeAll()
        session = nil
        participantCount = 0
    }
}
