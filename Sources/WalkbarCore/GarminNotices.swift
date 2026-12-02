import Foundation

/// A notification about the push of a walk to Garmin Connect.
public enum GarminNotice: Equatable, Sendable {
    case sending(WalkLine)
    case received(WalkLine)
    case failed(message: String)

    public var title: String {
        switch self {
        case .sending: "Sending walk to Garmin"
        case .received: "Garmin received the walk"
        case .failed: "Garmin push failed"
        }
    }

    public var body: String {
        switch self {
        case .sending(let walk), .received(let walk):
            String(format: "%.2f km, %d min", walk.distanceKm, GarminPush.minutes(walk))
        case .failed(let message): message
        }
    }
}

/// Decides which push attempts get a notice, so that the retries of a failed walk stay silent:
/// no Sending notice after a failure, and only the first failure of a walk.
public struct GarminNotices: Sendable {
    private var failed: Set<Instant> = []

    public init() {}

    public mutating func sending(_ walk: WalkLine) -> GarminNotice? {
        failed.contains(walk.startedAt) ? nil : .sending(walk)
    }

    public mutating func received(_ walk: WalkLine) -> GarminNotice {
        failed.remove(walk.startedAt)
        return .received(walk)
    }

    public mutating func failed(_ walk: WalkLine, message: String) -> GarminNotice? {
        failed.insert(walk.startedAt).inserted ? .failed(message: message) : nil
    }
}
