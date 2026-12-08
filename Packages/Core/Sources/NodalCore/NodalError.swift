public enum NodalError: Error, Sendable, Equatable {
    case objectNotFound(ObjectID)
    case cycleDetected(ObjectID)
    case unsupportedFormatVersion(found: Int, supported: Int)
}
