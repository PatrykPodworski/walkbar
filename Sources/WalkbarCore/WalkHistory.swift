import Foundation

/// One walk in the list of the Walks window.
public struct HistoryWalk: Equatable, Sendable, Identifiable {
    public let line: WalkLine
    /// The walk is not finished yet.
    public let isCurrent: Bool

    public init(line: WalkLine, isCurrent: Bool) {
        self.line = line
        self.isCurrent = isCurrent
    }

    public var id: Instant { line.startedAt }
}

/// The speed from this time on, in minutes since the start of the walk.
public struct SpeedPoint: Equatable, Sendable {
    public let minutes: Double
    public let kmh: Double

    public init(minutes: Double, kmh: Double) {
        self.minutes = minutes
        self.kmh = kmh
    }
}

public enum WalkHistory {
    /// The walks of the log, newest first. `current` is the recorder's walk, which can be ahead of its
    /// line in the log, or not in the log yet. A walk that finished too short for the log is left out.
    public static func walks(lines: [WalkLine], current: WalkLine?, now: Instant) -> [HistoryWalk] {
        var all = lines
        var isInLog = true
        if let current {
            if let index = lines.firstIndex(where: { $0.startedAt == current.startedAt }) {
                if current.seconds > lines[index].seconds {
                    all[index] = current
                }
            } else {
                all.append(current)
                isInLog = false
            }
        }
        var walks = all.enumerated().map { index, line in
            HistoryWalk(line: line, isCurrent: !line.isFinished(isLast: index == all.count - 1, now: now))
        }
        if !isInLog, walks.last?.isCurrent == false {
            walks.removeLast()
        }
        return walks.reversed()
    }

    /// The speed changes of a walk, and its last speed again at the end. The idle time that the
    /// samples hold after the end is left out.
    public static func speedPoints(events: [Event], from start: Instant, to end: Instant) -> [SpeedPoint] {
        let runs = WalkSummary.speedRuns(WalkSummary.speeds(events)).filter { $0.from < end }
        guard let last = runs.last else { return [] }
        return runs.map { SpeedPoint(minutes: $0.from.seconds(since: start) / 60, kmh: $0.kmh) }
            + [SpeedPoint(minutes: end.seconds(since: start) / 60, kmh: last.kmh)]
    }
}
