import Foundation

/// The Garmin Connect activity that holds a walk, as the `garmin` key of its log line.
public struct GarminRecord: Equatable, Sendable {
    public let activityId: Int
    /// The walk's belt seconds at the time of the push.
    public let seconds: Int

    public init(activityId: Int, seconds: Int) {
        self.activityId = activityId
        self.seconds = seconds
    }

    init?(_ value: Any?) {
        guard let record = value as? [String: Any], let activityId = record["activity_id"] as? Int,
              let seconds = record["seconds"] as? Int
        else { return nil }
        self.init(activityId: activityId, seconds: seconds)
    }

    var json: JSON {
        .object([("activity_id", .int(activityId)), ("seconds", .int(seconds))])
    }
}

/// Decides which walks of the log go to Garmin Connect, and builds the garmin-cli arguments.
public enum GarminPush {
    public enum Action: Equatable, Sendable {
        case push(WalkLine)
        case replace(WalkLine, oldActivityId: Int)
        case waitForBody
    }

    /// A walk is finished when the belt has not moved for this long, when a newer walk follows
    /// it, or at once when it ended with the panel's Stop.
    static let finishedAfterSeconds = 600.0
    static let activityType = "walking"
    static let activityName = "Walking pad"

    /// Plans the work for each finished walk that ended after `pushSince`, in file order.
    public static func plan(lines: [WalkLine], now: Instant, pushSince: Instant, body: BodyMetrics?) -> [Action] {
        lines.enumerated().compactMap { index, walk in
            let finished = index < lines.count - 1 || walk.endedByStop
                || now.seconds(since: walk.endedAt) >= finishedAfterSeconds
            guard finished, walk.endedAt > pushSince else { return nil }
            guard let garmin = walk.garmin else { return body == nil ? .waitForBody : .push(walk) }
            guard garmin.seconds < walk.seconds else { return nil }
            return body == nil ? .waitForBody : .replace(walk, oldActivityId: garmin.activityId)
        }
    }

    /// The walk's belt time in whole minutes, rounded up, as it goes to Garmin.
    public static func minutes(_ walk: WalkLine) -> Int {
        (walk.seconds + 59) / 60
    }

    /// The arguments of `garmin activity create` for the walk. The start is rounded down to
    /// the minute and the belt time up to the next whole minute.
    public static func addArguments(walk: WalkLine, kcal: Int, timeZone: TimeZone = .current) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = Date(timeIntervalSince1970: Double(walk.startedAt.milliseconds) / 1000)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let start = String(
            format: "%04d-%02d-%02d %02d:%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0
        )
        return [
            "activity", "create", "--type", activityType, "--name", activityName, "--start", start,
            "--duration", String(minutes(walk)),
            "--distance", String(format: "%.2f", walk.distanceKm),
            "--calories", String(kcal),
        ]
    }

    /// The line's `kcal`, or else the estimate over the walk's samples file. At least 1,
    /// because garmin-cli takes only calories above 0.
    public static func kcal(walk: WalkLine, body: BodyMetrics, logFolder: URL) -> Int {
        let kcal = walk.kcal ?? Int(Calories.kcal(events: walk.events(logFolder: logFolder), body: body).rounded())
        return max(1, kcal)
    }
}
