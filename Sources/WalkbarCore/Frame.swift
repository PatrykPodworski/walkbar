public enum Mode {
    public static let auto = 0
    public static let manual = 1
    public static let standby = 2
}

private func checksum(_ frame: [UInt8]) -> UInt8 {
    UInt8(frame[1..<(frame.count - 2)].reduce(0) { ($0 + Int($1)) % 256 })
}

private func integer(_ bytes: ArraySlice<UInt8>) -> Int {
    bytes.reduce(0) { $0 << 8 | Int($1) }
}

public struct Status: Equatable, Sendable {
    // The codes were seen in a belt test on 2026-11-30: 0 stopped, 4 standby,
    // 9 to 6 the pad's start countdown (one per second), then 1 running.
    public static let beltStopped = 0
    public static let beltRunning = 1
    public static let beltStandby = 4
    public static let beltCountdown = 6...9
    private static let frameLength = 20

    public let beltState: Int
    public let speedKmh: Double
    public let mode: Int
    public let seconds: Int
    public let distanceKm: Double
    public let steps: Int

    public init(beltState: Int, speedKmh: Double, mode: Int, seconds: Int, distanceKm: Double, steps: Int) {
        self.beltState = beltState
        self.speedKmh = speedKmh
        self.mode = mode
        self.seconds = seconds
        self.distanceKm = distanceKm
        self.steps = steps
    }

    public init?(frame: [UInt8]) {
        guard frame.count == Status.frameLength, frame[0] == 0xF8, frame[1] == 0xA2 else { return nil }
        guard frame[frame.count - 2] == checksum(frame) else { return nil }
        self.init(
            beltState: Int(frame[2]),
            speedKmh: Double(frame[3]) / 10,
            mode: Int(frame[4]),
            seconds: integer(frame[5..<8]),
            distanceKm: Double(integer(frame[8..<11])) / 100,
            steps: integer(frame[11..<14])
        )
    }

    public var isRunning: Bool { beltState == Status.beltRunning }

    public var isIdle: Bool { beltState == Status.beltStopped || beltState == Status.beltStandby }

    /// The seconds left in the pad's start countdown, from 4 to 1.
    public var countdown: Int? {
        Status.beltCountdown.contains(beltState) ? beltState - 5 : nil
    }
}

public enum Frame {
    public static let askStatus: [UInt8] = [0xF7, 0xA2, 0x00, 0x00, 0xA2, 0xFD]

    public static func setSpeed(kmh: Double) -> [UInt8] {
        command(0x01, UInt8((kmh * 10).rounded(.toNearestOrEven)))
    }

    public static func startBelt() -> [UInt8] {
        command(0x04, 0x01)
    }

    public static func switchMode(_ mode: Int) -> [UInt8] {
        command(0x02, UInt8(mode))
    }

    private static func command(_ code: UInt8, _ value: UInt8) -> [UInt8] {
        var frame: [UInt8] = [0xF7, 0xA2, code, value, 0x00, 0xFD]
        frame[4] = checksum(frame)
        return frame
    }
}

/// The frames to send now for a speed change, and the speed to send once the belt runs.
///
/// The pad ignores speed commands during its start countdown. A stop is sent in
/// every belt state, because the reported state can lag behind the belt.
public struct SpeedPlan: Equatable, Sendable {
    public let frames: [[UInt8]]
    public let pendingKmh: Double?

    public init(status: Status, kmh: Double) {
        if status.isRunning || kmh == 0 {
            frames = [Frame.setSpeed(kmh: kmh)]
            pendingKmh = nil
        } else if status.mode == Mode.manual {
            frames = [Frame.startBelt()]
            pendingKmh = kmh
        } else {
            frames = [Frame.switchMode(Mode.manual), Frame.startBelt()]
            pendingKmh = kmh
        }
    }
}

extension Array where Element == UInt8 {
    public var hex: String {
        map { byte in
            let digits = String(byte, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
    }
}
