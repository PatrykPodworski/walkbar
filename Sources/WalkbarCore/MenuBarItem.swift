import Foundation

/// The numbers of the menu bar item. The case order is the default order.
public enum MenuBarPart: String, CaseIterable, Sendable {
    case speed, duration, distance, calories, steps, stageLeft
}

/// The parts of the menu bar item: the icon and the numbers that show while the belt runs.
public struct MenuBarItem: Equatable, Sendable {
    public var icon: Bool
    public var speed: Bool
    public var duration: Bool
    public var distance: Bool
    public var calories: Bool
    public var steps: Bool
    public var stageLeft: Bool
    public var order: [MenuBarPart]
    public var units: Bool

    public init(
        icon: Bool = true, speed: Bool = true, duration: Bool = false,
        distance: Bool = false, calories: Bool = false, steps: Bool = false, stageLeft: Bool = false,
        order: [MenuBarPart] = MenuBarPart.allCases, units: Bool = false
    ) {
        self.icon = icon
        self.speed = speed
        self.duration = duration
        self.distance = distance
        self.calories = calories
        self.steps = steps
        self.stageLeft = stageLeft
        self.order = order
        self.units = units
    }

    /// Always every part once: unknown and repeated names are dropped, and missing parts come last in the default order.
    public static func order(stored: String?) -> [MenuBarPart] {
        var order: [MenuBarPart] = []
        for name in (stored ?? "").split(separator: ",") {
            if let part = MenuBarPart(rawValue: String(name)), !order.contains(part) {
                order.append(part)
            }
        }
        return order + MenuBarPart.allCases.filter { !order.contains($0) }
    }

    public static func stored(order: [MenuBarPart]) -> String {
        order.map(\.rawValue).joined(separator: ",")
    }

    /// A move past either end returns the order unchanged.
    public static func moved(_ part: MenuBarPart, by offset: Int, in order: [MenuBarPart]) -> [MenuBarPart] {
        guard let index = order.firstIndex(of: part), order.indices.contains(index + offset) else { return order }
        var moved = order
        moved.swapAt(index, index + offset)
        return moved
    }

    /// Nil when the belt does not run or no part is left to show. `stageSecondsLeft` is nil
    /// when no workout runs.
    public func text(status: Status?, kcal: Double?, stageSecondsLeft: Int? = nil) -> String? {
        guard let status, status.isRunning else { return nil }
        let parts = order.compactMap { part in
            shows(part) ? number(part, status: status, kcal: kcal, stageSecondsLeft: stageSecondsLeft) : nil
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The item is the only way to open the panel, so the icon shows whenever no number does.
    public func showsIcon(status: Status?, kcal: Double?, stageSecondsLeft: Int? = nil) -> Bool {
        icon || text(status: status, kcal: kcal, stageSecondsLeft: stageSecondsLeft) == nil
    }

    private func shows(_ part: MenuBarPart) -> Bool {
        switch part {
        case .speed: speed
        case .duration: duration
        case .distance: distance
        case .calories: calories
        case .steps: steps
        case .stageLeft: stageLeft
        }
    }

    private func number(_ part: MenuBarPart, status: Status, kcal: Double?, stageSecondsLeft: Int?) -> String? {
        switch part {
        case .speed: withUnit(String(format: "%.1f", status.speedKmh), "km/h")
        case .duration: StageInput.text(seconds: status.seconds)
        case .distance: withUnit(String(format: "%.2f", status.distanceKm), "km")
        case .calories: kcal.map { withUnit("\(Int($0.rounded()))", "kcal") }
        case .steps: withUnit("\(status.steps)", "steps")
        case .stageLeft: stageSecondsLeft.map { withUnit(StageInput.text(seconds: $0), "left") }
        }
    }

    private func withUnit(_ number: String, _ unit: String) -> String {
        units ? "\(number) \(unit)" : number
    }
}
