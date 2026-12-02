/// The panel's main button: Stop, the countdown of a start, or Start.
public enum MainButton: Equatable, Sendable {
    case stop(enabled: Bool)
    case starting(secondsLeft: Int?)
    case start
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
    static let pendingSeconds = 15
    static let targetSeconds = 6

    private var pendingKmh: Double?
    private var pendingUntil = Instant(milliseconds: 0)
    private var targetKmh: Double?
    private var targetUntil = Instant(milliseconds: 0)
    private var lastStopAt: Instant?

    public init() {}

    public func isStarting(now: Instant) -> Bool {
        pendingKmh != nil && now < pendingUntil
    }

    /// State 0 can arrive while the belt still slows down, so Start waits for speed 0
    /// and for a short time after a stop.
    public func mainButton(status: Status?, now: Instant) -> MainButton {
        guard let status else { return .stop(enabled: false) }
        if let countdown = status.countdown { return .starting(secondsLeft: countdown) }
        if status.isRunning { return .stop(enabled: true) }
        if isStarting(now: now) { return .starting(secondsLeft: nil) }
        let settled = lastStopAt.map { now.seconds(since: $0) >= Double(SpeedControl.stopSettleSeconds) } ?? true
        if status.isIdle, status.speedKmh == 0, settled { return .start }
        return .stop(enabled: true)
    }

    /// Returns the frames to send now. Speed 0 stops the belt.
    public mutating func setSpeed(_ kmh: Double, status: Status, now: Instant) -> [[UInt8]] {
        let kmh = kmh == 0 ? 0 : min(SpeedControl.maxKmh, max(SpeedControl.minKmh, kmh))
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

    /// Returns the frame of a speed that waited for the belt to run.
    public mutating func statusReceived(_ status: Status, now: Instant) -> [[UInt8]] {
        guard let kmh = pendingKmh, status.isRunning else { return [] }
        pendingKmh = nil
        return now < pendingUntil ? [Frame.setSpeed(kmh: kmh)] : []
    }
}
