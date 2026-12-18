import Foundation

struct Counters: Equatable {
    let seconds: Int
    let distanceKm: Double
    let steps: Int

    /// The steps do not count: after a pause the pad can report a wrong, higher step count in
    /// one sample, and the steps then go down without a reset.
    func continues(_ other: Counters) -> Bool {
        seconds >= other.seconds && distanceKm >= other.distanceKm
    }
}

struct Walk: Equatable {
    let startedAt: Instant
    let endedAt: Instant
    let counters: Counters

    init(startedAt: Instant, endedAt: Instant, counters: Counters) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.counters = counters
    }

    init?(line: String) {
        guard let parsed = WalkLine(line: line) else { return nil }
        self.init(
            startedAt: parsed.startedAt, endedAt: parsed.endedAt,
            counters: Counters(seconds: parsed.seconds, distanceKm: parsed.distanceKm, steps: parsed.steps)
        )
    }

    /// Decides if counters seen after a gap in the link belong to this walk.
    func resumes(with counters: Counters, at now: Instant) -> Bool {
        if counters == self.counters {
            return true
        }
        let sessionStarted = now.adding(seconds: -counters.seconds)
        return counters.continues(self.counters) && sessionStarted < endedAt
    }

    func samplesFile(_ timestamps: Timestamps) -> String {
        "\(WalkRecorder.samplesFolder)/\(timestamps.fileName(startedAt)).jsonl"
    }

    func totals(_ timestamps: Timestamps) -> [(String, JSON)] {
        let seconds = Double(counters.seconds)
        let steps = Double(counters.steps)
        return [
            ("started_at", .string(timestamps.text(startedAt))),
            ("ended_at", .string(timestamps.text(endedAt))),
            ("seconds", .int(counters.seconds)),
            ("distance_km", .double(counters.distanceKm)),
            ("steps", .int(counters.steps)),
            ("elapsed_seconds", .int(Int(endedAt.seconds(since: startedAt).rounded()))),
            ("avg_kmh", .double(rounded(counters.distanceKm / seconds * 3600, places: 2))),
            ("steps_per_minute", .double(rounded(steps / seconds * 60, places: 1))),
            ("stride_m", counters.steps == 0 ? .null : .double(rounded(counters.distanceKm * 1000 / steps, places: 2))),
        ]
    }

    private func rounded(_ value: Double, places: Int) -> Double {
        let scale = pow(10.0, Double(places))
        return (value * scale).rounded(.toNearestOrEven) / scale
    }
}

/// One line of `walks.jsonl`, with the values that other code reads.
public struct WalkLine: Equatable, Sendable {
    static let finishedAfterSeconds = 600.0

    public let startedAt: Instant
    public let endedAt: Instant
    public let seconds: Int
    public let distanceKm: Double
    public let steps: Int
    public let kcal: Int?
    public let maxKmh: Double?
    public let pausesSeconds: [Int]
    public let samplesFile: String?
    public var garmin: GarminRecord?
    public let workout: WorkoutRecord?
    /// The walk ended with the panel's Stop: an `end` command at or after `ended_at`.
    public let endedByStop: Bool

    public init?(line: String) {
        guard let record = JSON.parse(line),
              let startedAt = (record["started_at"] as? String).flatMap(Timestamps.parse),
              let endedAt = (record["ended_at"] as? String).flatMap(Timestamps.parse),
              let seconds = record["seconds"] as? Int,
              let distanceKm = record["distance_km"] as? Double,
              let steps = record["steps"] as? Int
        else { return nil }
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.seconds = seconds
        self.distanceKm = distanceKm
        self.steps = steps
        kcal = record["kcal"] as? Int
        maxKmh = record["max_kmh"] as? Double
        pausesSeconds = (record["pauses"] as? [[String: Any]] ?? []).compactMap { $0["seconds"] as? Int }
        samplesFile = record["samples_file"] as? String
        garmin = GarminRecord(record["garmin"])
        workout = WorkoutRecord(record["workout"])
        let commands = record["commands"] as? [[String: Any]] ?? []
        endedByStop = commands.contains { command in
            guard command["command"] as? String == "end",
                  let at = (command["at"] as? String).flatMap(Timestamps.parse)
            else { return false }
            return at >= endedAt
        }
    }

    public var averageKmh: Double {
        seconds > 0 ? distanceKm / Double(seconds) * 3600 : 0
    }

    /// The number of pauses and their total time, such as `2 (3:02)`.
    public var pausesText: String {
        guard !pausesSeconds.isEmpty else { return "None" }
        return "\(pausesSeconds.count) (\(StageInput.text(seconds: pausesSeconds.reduce(0, +))))"
    }

    /// A walk is finished when the belt has not moved for 10 minutes, when a newer walk follows
    /// it, or at once when it ended with the panel's Stop.
    func isFinished(isLast: Bool, now: Instant) -> Bool {
        !isLast || endedByStop || now.seconds(since: endedAt) >= WalkLine.finishedAfterSeconds
    }

    public static func read(_ path: URL) -> [WalkLine] {
        WalkRecorder.lines(of: path).compactMap(WalkLine.init(line:))
    }

    /// The events of the walk's samples file, which sits next to the log at `logFolder`.
    public func events(logFolder: URL) -> [Event] {
        guard let samplesFile else { return [] }
        return WalkRecorder.events(of: logFolder.appendingPathComponent(samplesFile))
    }
}

/// Keeps one summary line per walk in a JSONL file, and one samples file per walk.
///
/// The pad counts time, distance and steps per session. A walk is a run of
/// samples in which neither the time nor the distance goes down. The samples
/// file holds every sample that differs from the one before it, and the
/// commands and link events between them. The summary line is calculated from
/// the samples file.
public final class WalkRecorder {
    static let samplesFolder = "sessions"
    static let minWalkSeconds = 60
    static let saveIntervalSeconds = 30.0
    static let commandMaxAgeSeconds = 30.0

    public private(set) var lastError: Error?
    public var body: BodyMetrics?
    /// The `workout` key of the current walk. A change is written at the next `flush()`.
    public var workout: WorkoutRecord?

    private let path: URL
    private let timestamps: Timestamps
    private var device: [(String, String)] = []
    private var walk: Walk?
    private var saved: Walk?
    /// The events of the current walk, with those that its samples file does not have yet.
    public private(set) var events: [Event] = []
    private var savedEvents = 0
    private var lastSample: Event?
    private var pendingCommands: [(sentAt: Instant, event: Event)] = []
    private var previous: Counters?
    private var linkWasLost = false
    private var garmin: GarminRecord?
    private var savedWorkout: WorkoutRecord?

    public init(path: URL, timeZone: TimeZone = .current) {
        self.path = path
        timestamps = Timestamps(timeZone: timeZone)
        let last = WalkRecorder.lines(of: path).last
        walk = last.flatMap(Walk.init(line:))
        let line = last.flatMap(WalkLine.init(line:))
        garmin = line?.garmin
        workout = line?.workout
        savedWorkout = workout
        saved = walk
        if let walk {
            let samples = path.deletingLastPathComponent().appendingPathComponent(walk.samplesFile(timestamps))
            events = WalkRecorder.events(of: samples)
        }
        savedEvents = events.count
        lastSample = events.last(where: WalkRecorder.isSample)
    }

    /// The estimate for the walk the pad's counters show now.
    public func currentKcal() -> Double? {
        guard let body, walk != nil, let previous, previous.seconds > 0 else { return nil }
        return Calories.kcal(events: events, body: body)
    }

    /// The walk that the pad's counters belong to, or else the last walk of the log. It is newer than
    /// its line in the log, which a walk gets only after one minute.
    public var currentWalk: WalkLine? {
        walk.flatMap { WalkLine(line: line(of: $0)) }
    }

    public func setDevice(_ device: [(String, String)]) {
        self.device = device
    }

    public func command(at date: Date, name: String, kmh: Double) {
        let now = Instant(date)
        pendingCommands.append((now, .command(at: now, name: name, kmh: kmh)))
    }

    public func record(_ status: Status, frame: [UInt8], at date: Date) {
        let now = Instant(date)
        let at = now.wholeSecond
        let counters = Counters(seconds: status.seconds, distanceKm: status.distanceKm, steps: status.steps)
        let previous = self.previous
        self.previous = counters
        guard status.seconds > 0 else {
            flush()
            return
        }
        let sameWalk: Bool
        if let previous {
            sameWalk = previous.seconds > 0 && counters.continues(previous)
        } else {
            sameWalk = walk?.resumes(with: counters, at: at) ?? false
        }
        if let current = walk, sameWalk {
            if counters != current.counters {
                walk = Walk(startedAt: current.startedAt, endedAt: at, counters: counters)
            }
        } else {
            flush()
            walk = Walk(startedAt: at.adding(seconds: -status.seconds), endedAt: at, counters: counters)
            events = []
            savedEvents = 0
            lastSample = nil
            linkWasLost = false
            garmin = nil
            workout = nil
        }
        addSample(status, frame: frame.hex, at: now)
        if counters == previous || saveIsDue {
            flush()
        }
    }

    public func linkLost(at date: Date) {
        if let previous, previous.seconds > 0 {
            events.append(.link(at: Instant(date), lost: true))
            linkWasLost = true
        }
        flush()
        previous = nil
    }

    /// Sets or removes the `garmin` key of the line that starts at `startedAt`, and adds
    /// `kcal` to a line that has none.
    public func markPushed(startedAt: Instant, garmin: GarminRecord?, kcal: Int? = nil) throws {
        var lines = WalkRecorder.lines(of: path)
        guard let index = lines.firstIndex(where: { WalkLine(line: $0)?.startedAt == startedAt }) else { return }
        lines[index] = WalkRecorder.line(lines[index], garmin: garmin, kcal: kcal)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: path, options: .atomic)
        if walk?.startedAt == startedAt {
            self.garmin = garmin
        }
    }

    public func flush() {
        guard let walk, walk.counters.seconds >= WalkRecorder.minWalkSeconds,
              walk != saved || savedEvents < events.count || workout != savedWorkout
        else { return }
        do {
            let samples = path.deletingLastPathComponent().appendingPathComponent(walk.samplesFile(timestamps))
            try FileManager.default.createDirectory(at: samples.deletingLastPathComponent(), withIntermediateDirectories: true)
            let unsaved = events[savedEvents...].map { $0.json(timestamps).text + "\n" }.joined()
            try WalkRecorder.append(unsaved, to: samples)
            savedEvents = events.count

            var lines = WalkRecorder.lines(of: path)
            if let last = lines.last, Walk(line: last)?.startedAt == walk.startedAt {
                lines.removeLast()
            }
            lines.append(line(of: walk))
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: path, options: .atomic)
            saved = walk
            savedWorkout = workout
            lastError = nil
        } catch {
            lastError = error
        }
    }

    private func line(of walk: Walk) -> String {
        let kcal = body.map { [("kcal", JSON.int(Int(Calories.kcal(events: events, body: $0).rounded())))] } ?? []
        let summary = walk.totals(timestamps) + kcal + WalkSummary(events: events).json(timestamps) + [
            ("device", .object(device.map { ($0.0, .string($0.1)) })),
            ("samples_file", .string(walk.samplesFile(timestamps))),
        ] + (workout.map { [("workout", $0.json)] } ?? []) + (garmin.map { [("garmin", $0.json)] } ?? [])
        return JSON.object(summary).text
    }

    private func addSample(_ status: Status, frame: String, at now: Instant) {
        if case .sample(_, let lastStatus, let lastFrame) = lastSample, lastStatus == status, lastFrame == frame {
            return
        }
        if linkWasLost {
            events.append(.link(at: now, lost: false))
            linkWasLost = false
        }
        events += pendingCommands
            .filter { now.seconds(since: $0.sentAt) <= WalkRecorder.commandMaxAgeSeconds }
            .map(\.event)
        pendingCommands = []
        let sample = Event.sample(at: now, status: status, frame: frame)
        events.append(sample)
        lastSample = sample
    }

    private var saveIsDue: Bool {
        guard let walk, let saved, saved.startedAt == walk.startedAt else { return true }
        return walk.endedAt.seconds(since: saved.endedAt) >= WalkRecorder.saveIntervalSeconds
    }

    private static func isSample(_ event: Event) -> Bool {
        if case .sample = event { return true }
        return false
    }

    /// Edits the text of a line, so that the order of its keys stays. The `garmin` key is
    /// always the last one, and `kcal` goes before `max_kmh` as `flush()` writes it.
    static func line(_ text: String, garmin: GarminRecord?, kcal: Int?) -> String {
        var text = text
        if let range = text.range(of: #", "garmin": {"#, options: .backwards) {
            text = text[..<range.lowerBound] + "}"
        }
        if let kcal, JSON.parse(text)?["kcal"] == nil, let range = text.range(of: #", "max_kmh": "#) {
            text.insert(contentsOf: #", "kcal": \#(kcal)"#, at: range.lowerBound)
        }
        if let garmin {
            text = text.dropLast() + #", "garmin": "# + garmin.json.text + "}"
        }
        return text
    }

    static func events(of samples: URL) -> [Event] {
        lines(of: samples).compactMap(Event.init(line:))
    }

    static func lines(of file: URL) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    private static func append(_ text: String, to file: URL) throws {
        if !FileManager.default.fileExists(atPath: file.path) {
            try Data().write(to: file)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }
}
