import Foundation

/// The parts of the menu bar item: the icon and the numbers that show while the belt runs.
public struct MenuBarItem: Equatable, Sendable {
    public var icon: Bool
    public var speed: Bool
    public var duration: Bool
    public var distance: Bool
    public var calories: Bool
    public var steps: Bool

    public init(
        icon: Bool = true, speed: Bool = true, duration: Bool = false,
        distance: Bool = false, calories: Bool = false, steps: Bool = false
    ) {
        self.icon = icon
        self.speed = speed
        self.duration = duration
        self.distance = distance
        self.calories = calories
        self.steps = steps
    }

    /// Nil when the belt does not run or no part is left to show.
    public func text(status: Status?, kcal: Double?) -> String? {
        guard let status, status.isRunning else { return nil }
        let parts = [
            speed ? String(format: "%.1f", status.speedKmh) : nil,
            duration ? MenuBarItem.time(status.seconds) : nil,
            distance ? String(format: "%.2f km", status.distanceKm) : nil,
            calories ? kcal.map { "\(Int($0.rounded())) kcal" } : nil,
            steps ? "\(status.steps) steps" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The item is the only way to open the panel, so the icon shows whenever no number does.
    public func showsIcon(status: Status?, kcal: Double?) -> Bool {
        icon || text(status: status, kcal: kcal) == nil
    }

    private static func time(_ seconds: Int) -> String {
        let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}
