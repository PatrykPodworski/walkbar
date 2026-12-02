/// A notification about the Bluetooth link to the pad.
public enum LinkNotice: Equatable, Sendable {
    case connected
    case disconnected
}

/// Decides when a change of the link gets a notice: only when the new state lasts
/// `settleSeconds`, and a disconnect only after a notified connect.
public struct LinkNotices: Sendable {
    public static let settleSeconds = 5

    private var isUp = false
    private var changedAt = Instant(milliseconds: 0)
    private var notifiedUp = false

    public init() {}

    /// Returns false when the link was already in this state, so the wait does not restart.
    public mutating func linkChanged(up: Bool, now: Instant) -> Bool {
        guard up != isUp else { return false }
        isUp = up
        changedAt = now
        return true
    }

    /// Returns each notice once.
    public mutating func due(now: Instant) -> LinkNotice? {
        guard isUp != notifiedUp, now >= changedAt.adding(seconds: LinkNotices.settleSeconds) else { return nil }
        notifiedUp = isUp
        return isUp ? .connected : .disconnected
    }
}
