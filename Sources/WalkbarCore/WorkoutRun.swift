public enum WorkoutEnd: String, Equatable, Sendable {
    case completed
    case endedEarly = "ended_early"
}

public struct WorkoutRecord: Equatable, Sendable {
    public let name: String
    public let file: String
    public let stagesDone: Int
    public let stages: Int
    public let ended: WorkoutEnd
    public init(name: String, file: String, stagesDone: Int, stages: Int, ended: WorkoutEnd) {
        self.name = name
        self.file = file
        self.stagesDone = stagesDone
        self.stages = stages
        self.ended = ended
    }

    init?(_ value: Any?) {
        guard let record = value as? [String: Any], let name = record["name"] as? String,
              let file = record["file"] as? String, let stagesDone = record["stages_done"] as? Int,
              let stages = record["stages"] as? Int,
              let ended = (record["ended"] as? String).flatMap(WorkoutEnd.init(rawValue:))
        else { return nil }
        self.init(name: name, file: file, stagesDone: stagesDone, stages: stages, ended: ended)
    }

    var json: JSON {
        .object([
            ("name", .string(name)), ("file", .string(file)), ("stages_done", .int(stagesDone)),
            ("stages", .int(stages)), ("ended", .string(ended.rawValue)),
        ])
    }
}

public enum WorkoutAction: Equatable, Sendable {
    case setSpeed(kmh: Double, command: String)
    case pause
    case notify(WorkoutNotice)
    case ended(WorkoutEnd)
}

/// What the live view, the chart and the menu bar show of a running workout.
public struct WorkoutProgress: Equatable, Sendable {
    public let name: String
    public let stages: [Stage]
    /// From 1.
    public let stageNumber: Int
    public let kmh: Double
    /// For a distance stage: the distance left at the stage's speed.
    public let stageSecondsLeft: Int
    /// Nil for a time stage.
    public let stageKmLeft: Double?
    public let totalSecondsLeft: Int
    /// The position of now on the chart's axis of planned time.
    public let markerMinutes: Double

    /// `Stage 2/3 · 5.0 km/h · 0.62 km left` or `Stage 1/3 · 3.0 km/h · 4:12 left`.
    public var stageText: String {
        let left = stageKmLeft.map { String(format: "%.2f km", $0) } ?? StageInput.text(seconds: stageSecondsLeft)
        return "Stage \(stageNumber)/\(stages.count) · \(StageInput.text(kmh: kmh)) km/h · \(left) left"
    }

    public var totalText: String {
        "Total left \(StageInput.text(seconds: totalSecondsLeft))"
    }
}

/// Runs a workout on the pad's counters: decides when a stage ends, which speed to send, and when
/// the workout ends. Stage time is belt time, so a stopped belt stops the stage too.
public struct WorkoutRun: Sendable {
    /// The counters at the start of the current stage.
    private struct Base: Sendable {
        let seconds: Int
        let hundredths: Int

        init(seconds: Int, hundredths: Int) {
            self.seconds = seconds
            self.hundredths = hundredths
        }

        init(_ status: Status) {
            self.init(seconds: status.seconds, hundredths: Int((status.distanceKm * 100).rounded()))
        }
    }

    public private(set) var workout: Workout
    public private(set) var file: String
    public private(set) var ended: WorkoutEnd?
    /// The run ended because the pad's counters went down: they belong to a new walk.
    public private(set) var endedOnNewWalk = false

    private let pickSeconds: Int
    /// A pick in standby: the pad shows the old counters until the belt starts and resets them.
    private let waitsForReset: Bool
    /// The belt starts a new walk from zero counters.
    private let startsFromZero: Bool
    private var index = 0
    private var base: Base?
    private var lastCommandAt: Instant?
    private var lastStatus: Status?

    /// `workout` must pass its checks. `status` is the pad's status at the pick.
    public init(workout: Workout, file: String, status: Status) {
        self.workout = workout
        self.file = file
        pickSeconds = status.seconds
        waitsForReset = status.seconds > 0 && status.isIdle && status.mode == Mode.standby
        startsFromZero = waitsForReset || status.seconds == 0
    }

    /// The speed of the current stage: for Start and Continue, and the stage speed to hold.
    public var currentKmh: Double {
        workout.stages[min(index, workout.stages.count - 1)].kmh ?? SpeedControl.startKmh
    }

    /// Nil until the belt has run under the workout.
    public var record: WorkoutRecord? {
        guard base != nil else { return nil }
        return WorkoutRecord(
            name: workout.name, file: file, stagesDone: index, stages: workout.stages.count,
            ended: ended ?? .endedEarly
        )
    }

    /// Every frame the app sends other than the status request, so that a hold waits for the speed
    /// it asked for.
    public mutating func commandSent(now: Instant) {
        lastCommandAt = now
    }

    /// The stages stay as they were at the start.
    public mutating func rename(name: String, file: String) {
        workout.name = name
        self.file = file
    }

    public mutating func end() {
        ended = ended ?? .endedEarly
    }

    public mutating func statusReceived(_ status: Status, now: Instant) -> [WorkoutAction] {
        guard ended == nil else { return [] }
        // The walk log starts a walk at the first status above 0 seconds, so the base waits for it too.
        if base == nil {
            guard status.isRunning, status.seconds > 0, !waitsForReset || status.seconds < pickSeconds else { return [] }
            base = startsFromZero ? Base(seconds: 0, hundredths: 0) : Base(status)
        }
        guard var base else { return [] }
        let counters = Base(status)
        let last = lastStatus.map(Base.init) ?? base
        lastStatus = status
        if counters.seconds < last.seconds || counters.hundredths < last.hundredths
            || counters.seconds < base.seconds || counters.hundredths < base.hundredths {
            ended = .endedEarly
            endedOnNewWalk = true
            return [.ended(.endedEarly)]
        }
        // The next start from standby resets the counters.
        if status.mode == Mode.standby {
            ended = .endedEarly
            return [.ended(.endedEarly)]
        }
        let stages = workout.stages
        var advanced = false
        while index < stages.count, let next = WorkoutRun.end(of: stages[index], base: base, counters: counters) {
            base = next
            index += 1
            advanced = true
        }
        self.base = base
        if index == stages.count {
            ended = .completed
            lastCommandAt = now
            return [.pause, .notify(.done(name: workout.name)), .ended(.completed)]
        }
        if advanced {
            let notice = WorkoutAction.notify(.stage(number: index + 1, of: stages.count, stage: stages[index]))
            guard status.isRunning else { return [notice] }
            lastCommandAt = now
            return [.setSpeed(kmh: currentKmh, command: "stage"), notice]
        }
        return hold(status, now: now)
    }

    /// The physical remote can still change the speed. The stage speed goes out again once the
    /// pad has had `SpeedControl.targetSeconds` to reach the speed the app sent last.
    private mutating func hold(_ status: Status, now: Instant) -> [WorkoutAction] {
        let waited = lastCommandAt.map { now.seconds(since: $0) >= Double(SpeedControl.targetSeconds) } ?? true
        guard status.isRunning, waited, (status.speedKmh * 10).rounded() != (currentKmh * 10).rounded() else { return [] }
        lastCommandAt = now
        return [.setSpeed(kmh: currentKmh, command: "hold")]
    }

    /// The base of the next stage, or nil while the stage runs. The axis that ended takes the planned
    /// boundary, so that a late sample does not add up over stages.
    private static func end(of stage: Stage, base: Base, counters: Base) -> Base? {
        switch stage.length {
        case .seconds(let seconds):
            guard counters.seconds - base.seconds >= seconds else { return nil }
            return Base(seconds: base.seconds + seconds, hundredths: counters.hundredths)
        case .distanceKm:
            guard counters.hundredths - base.hundredths >= stage.hundredths else { return nil }
            return Base(seconds: counters.seconds, hundredths: base.hundredths + stage.hundredths)
        case nil:
            return base
        }
    }

    public var progress: WorkoutProgress {
        let stages = workout.stages
        let current = min(index, stages.count - 1)
        let stage = stages[current]
        let planned = stage.plannedSeconds
        var secondsLeft = planned
        var kmLeft: Double?
        var done = 0.0
        switch stage.length {
        case .seconds(let seconds):
            if let base, let lastStatus {
                let elapsed = min(seconds, max(0, lastStatus.seconds - base.seconds))
                secondsLeft = Double(seconds - elapsed)
                done = Double(elapsed) / Double(seconds)
            }
        case .distanceKm:
            var hundredthsLeft = stage.hundredths
            if let base, let lastStatus {
                let doneHundredths = min(stage.hundredths, max(0, Base(lastStatus).hundredths - base.hundredths))
                hundredthsLeft = stage.hundredths - doneHundredths
                done = Double(doneHundredths) / Double(stage.hundredths)
            }
            kmLeft = Double(hundredthsLeft) / 100
            secondsLeft = Double(hundredthsLeft) / 100 / (stage.kmh ?? 1) * 3600
        case nil:
            break
        }
        let before = stages[..<current].reduce(0) { $0 + $1.plannedSeconds }
        let after = stages[(current + 1)...].reduce(0) { $0 + $1.plannedSeconds }
        return WorkoutProgress(
            name: workout.name, stages: stages, stageNumber: current + 1, kmh: stage.kmh ?? 0,
            stageSecondsLeft: Int(secondsLeft.rounded()), stageKmLeft: kmLeft,
            totalSecondsLeft: Int((secondsLeft + after).rounded()), markerMinutes: (before + done * planned) / 60
        )
    }
}

extension WalkRecorder {
    /// Sets the run's record as the current walk's key and writes it when it changed. A walk that
    /// started after the run ended on a counter drop does not get the key.
    public func update(workout run: WorkoutRun) {
        guard let record = run.record, record != workout, !run.endedOnNewWalk else { return }
        workout = record
        flush()
    }
}
