import GroupActivities
import NodalCore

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
        meta.type = .generic
        return meta
    }
}

// TODO: GroupSessionMessenger reliable (op) + unreliable (presence ≤ 30 Hz),
// GroupSessionJournal cho tệp đính kèm.
