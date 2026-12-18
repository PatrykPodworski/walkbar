/// The panel's main button: Pause, the countdown of a start, Start, Continue and Stop
/// side by side, or the wait for a Stop.
public enum MainButton: Equatable, Sendable {
    case pause(enabled: Bool)
    case starting(secondsLeft: Int?)
    case start
    case paused
    case stopping
}

/// Turns the panel's speed requests into command frames.
public struct SpeedControl: Sendable {
    public struct Nudge: Equatable, Sendable {
        public let kmh: Double
        public let frames: [[UInt8]]
    }

    public static let minKmh = 0.5
    public static let maxKmh = 6.0
    public static let startKmh = 2.0
    static let stopSettleSeconds = 2
    static let endSeconds = 5
    static let pendingSeconds = 15
    static let targetSeconds = 6

    private var pendingKmh: Double?
    private var pendingUntil = Instant(milliseconds: 0)
    private var targetKmh: Double?
    private var targetUntil = Instant(milliseconds: 0)
    private var lastStopAt: Instant?
    private var idleSince: Instant?
    private var stopOnRunUntil: Instant?
    private var countdownSinceStop = false
    private var endAt: Instant?

    public init() {}

    public func isStarting(now: Instant) -> Bool {
        pendingKmh != nil && now < pendingUntil
    }

    /// State 0 can arrive while the belt still slows down, so Start and Continue wait until
    /// the pad has reported idle with speed 0 for 2 s, and for 2 s after a Pause.
    public func mainButton(status: Status?, now: Instant) -> MainButton {
        guard let status else { return .pause(enabled: false) }
        if let countdown = status.countdown { return .starting(secondsLeft: countdown) }
        if status.isRunning { return .pause(enabled: true) }
        if isStarting(now: now) { return .starting(secondsLeft: nil) }
        if isEnding(now: now), status.mode != Mode.standby { return .stopping }
        let settle = Double(SpeedControl.stopSettleSeconds)
        let idleLongEnough = idleSince.map { now.seconds(since: $0) >= settle } ?? false
        let stopLongAgo = lastStopAt.map { now.seconds(since: $0) >= settle } ?? true
        if status.isIdle, status.speedKmh == 0, idleLongEnough, stopLongAgo {
            return status.isPaused ? .paused : .start
        }
        return .pause(enabled: true)
    }

    /// True when the last command was a Stop and the pad has not reported standby within 5 s.
    public func endFailed(now: Instant) -> Bool {
        endAt != nil && !isEnding(now: now)
    }

    /// The next time at which `mainButton` or `endFailed` can change without a new status or command.
    public func nextButtonChange(after now: Instant) -> Instant? {
        [
            idleSince?.adding(seconds: SpeedControl.stopSettleSeconds),
            lastStopAt?.adding(seconds: SpeedControl.stopSettleSeconds),
            endAt?.adding(seconds: SpeedControl.endSeconds),
            pendingKmh == nil ? nil : pendingUntil,
        ].compactMap { $0 }.filter { $0 > now }.min()
    }

    private func isEnding(now: Instant) -> Bool {
        endAt.map { now < $0.adding(seconds: SpeedControl.endSeconds) } ?? false
    }

    /// Returns the frames to send now. Speed 0 stops the belt.
    public mutating func setSpeed(_ kmh: Double, status: Status, now: Instant) -> [[UInt8]] {
        let kmh = kmh == 0 ? 0 : min(SpeedControl.maxKmh, max(SpeedControl.minKmh, kmh))
        if kmh == 0, status.countdown != nil || isStarting(now: now) {
            stopOnRunUntil = now.adding(seconds: SpeedControl.pendingSeconds)
            countdownSinceStop = status.countdown != nil
        } else if kmh > 0 {
            stopOnRunUntil = nil
        }
        endAt = nil
        let plan = SpeedPlan(status: status, kmh: kmh)
        pendingKmh = plan.pendingKmh
        if kmh == 0 {
            lastStopAt = now
        }
        pendingUntil = now.adding(seconds: SpeedControl.pendingSeconds)
        targetKmh = kmh
        targetUntil = now.adding(seconds: SpeedControl.targetSeconds)
        return plan.frames
    }

    /// Changes the speed of a running belt. Returns nil for a belt that does not run.
    public mutating func nudge(_ delta: Double, status: Status, now: Instant) -> Nudge? {
        guard status.isRunning else { return nil }
        // The reported speed ramps toward the commanded speed, so a second nudge
        // during the ramp must start from the commanded speed.
        var base = status.speedKmh
        if let targetKmh, targetKmh > 0, now < targetUntil {
            base = targetKmh
        }
        let kmh = min(SpeedControl.maxKmh, max(SpeedControl.minKmh, ((base + delta) * 10).rounded() / 10))
        return Nudge(kmh: kmh, frames: setSpeed(kmh, status: status, now: now))
    }

    /// Ends a paused walk. The pad resets its counters at the next start from standby.
    public mutating func end(status: Status, now: Instant) -> [[UInt8]] {
        guard mainButton(status: status, now: now) == .paused else { return [] }
        endAt = now
        return [Frame.switchMode(Mode.standby)]
    }

    public mutating func linkLost() {
        idleSince = nil
        endAt = nil
    }

    /// Returns the frame of a speed that waited for the belt to run, or of a stop that
    /// is sent again.
    public mutating func statusReceived(_ status: Status, now: Instant) -> [[UInt8]] {
        if status.isIdle, status.speedKmh == 0 {
            idleSince = idleSince ?? now
        } else {
            idleSince = nil
        }
        if status.mode == Mode.standby {
            endAt = nil
        }
        if let stopFrames = stopOnRun(status, now: now) {
            return stopFrames
        }
        guard let kmh = pendingKmh, status.isRunning else { return [] }
        pendingKmh = nil
        return now < pendingUntil ? [Frame.setSpeed(kmh: kmh)] : []
    }

    /// The pad probably ignores a stop during its start countdown, so a stop sent then, or while
    /// a start is pending, is sent again once the belt runs. Idle after a countdown shows
    /// that the pad took the stop. Idle before a countdown does not: a start frame that
    /// was already written can still begin one.
    private mutating func stopOnRun(_ status: Status, now: Instant) -> [[UInt8]]? {
        guard let until = stopOnRunUntil else { return nil }
        if now >= until {
            stopOnRunUntil = nil
        } else if status.isRunning {
            stopOnRunUntil = nil
            lastStopAt = now
            return [Frame.setSpeed(kmh: 0)]
        } else if status.countdown != nil {
            countdownSinceStop = true
        } else if status.isIdle, countdownSinceStop {
            stopOnRunUntil = nil
        }
        return nil
    }
}

extension Status {
    /// The belt is idle with the counters of a walk that the next start continues. A start
    /// from standby resets the counters.
    public var isPaused: Bool {
        isIdle && seconds > 0 && mode != Mode.standby
    }
}
