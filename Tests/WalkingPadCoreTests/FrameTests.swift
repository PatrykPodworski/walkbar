import Testing
@testable import WalkingPadCore

private func bytes(_ hex: String) -> [UInt8] {
    let digits = Array(hex.filter { $0 != " " })
    return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! }
}

private let idleFrame = bytes("f8a2000001" + String(repeating: "00", count: 13) + "a3fd")
private let runningFrame = bytes("f8a2012301 00025d 00002a 0003e8 00000000 3bfd")

@Suite struct CommandFrames {
    @Test func setSpeedSendsTenthsOfKmhWithChecksum() {
        #expect(Frame.setSpeed(kmh: 3.5).hex == "f7a20123c6fd")
    }

    @Test func setSpeedZeroIsTheStopCommand() {
        #expect(Frame.setSpeed(kmh: 0).hex == "f7a20100a3fd")
    }

    @Test func setSpeedRoundsToTheNearestTenth() {
        #expect(Frame.setSpeed(kmh: 0.3).hex == "f7a20103a6fd")
    }

    @Test func startBelt() {
        #expect(Frame.startBelt().hex == "f7a20401a7fd")
    }

    @Test func switchMode() {
        #expect(Frame.switchMode(Mode.manual).hex == "f7a20201a5fd")
        #expect(Frame.switchMode(Mode.standby).hex == "f7a20202a6fd")
    }
}

@Suite struct ParseStatus {
    @Test func idleFrameRecordedFromThePad() {
        #expect(
            Status(frame: idleFrame)
                == Status(beltState: 0, speedKmh: 0.0, mode: Mode.manual, seconds: 0, distanceKm: 0.0, steps: 0)
        )
    }

    @Test func runningFrame_() {
        #expect(
            Status(frame: runningFrame)
                == Status(beltState: 1, speedKmh: 3.5, mode: Mode.manual, seconds: 605, distanceKm: 0.42, steps: 1000)
        )
    }

    @Test func frameWithAWrongChecksumIsRejected() {
        var corrupted = runningFrame
        corrupted[3] = 0x24
        #expect(Status(frame: corrupted) == nil)
        #expect(Status(frame: runningFrame)?.speedKmh == 3.5)
    }

    @Test func otherFrameTypesAreRejected() {
        var history = runningFrame
        history[1] = 0xA7
        #expect(Status(frame: history) == nil)
        #expect(Status(frame: runningFrame)?.steps == 1000)
    }
}

@Suite struct PlanSpeed {
    @Test func runningBeltGetsTheSpeedAtOnce() throws {
        let running = try #require(Status(frame: runningFrame))
        let plan = SpeedPlan(status: running, kmh: 4.0)
        #expect(plan.frames.map(\.hex) == ["f7a20128cbfd"])
        #expect(plan.pendingKmh == nil)
    }

    @Test func stoppedBeltInManualModeStartsAndKeepsTheSpeedForLater() throws {
        let idle = try #require(Status(frame: idleFrame))
        let plan = SpeedPlan(status: idle, kmh: 4.0)
        #expect(plan.frames.map(\.hex) == ["f7a20401a7fd"])
        #expect(plan.pendingKmh == 4.0)
    }

    @Test func stoppedBeltInStandbySwitchesToManualFirst() {
        let standby = Status(beltState: 5, speedKmh: 0.0, mode: Mode.standby, seconds: 0, distanceKm: 0.0, steps: 0)
        let plan = SpeedPlan(status: standby, kmh: 2.5)
        #expect(plan.frames.map(\.hex) == ["f7a20201a5fd", "f7a20401a7fd"])
        #expect(plan.pendingKmh == 2.5)
    }

    @Test func speedZeroSendsTheStopCommandInEveryBeltState() throws {
        for frame in [idleFrame, runningFrame] {
            let plan = SpeedPlan(status: try #require(Status(frame: frame)), kmh: 0)
            #expect(plan.frames.map(\.hex) == ["f7a20100a3fd"])
            #expect(plan.pendingKmh == nil)
        }
    }
}
