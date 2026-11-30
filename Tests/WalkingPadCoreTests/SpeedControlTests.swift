import Testing
@testable import WalkingPadCore

private let start = Instant(milliseconds: 1_796_029_200_000)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func stopped() -> Status {
    Status(beltState: 0, speedKmh: 0.0, mode: Mode.manual, seconds: 0, distanceKm: 0, steps: 0)
}

private func running(_ kmh: Double) -> Status {
    Status(beltState: 1, speedKmh: kmh, mode: Mode.manual, seconds: 30, distanceKm: 0.02, steps: 40)
}

@Suite struct SpeedControlTests {
    @Test func aSpeedForAStoppedBeltIsSentOnceTheBeltRuns() {
        var control = SpeedControl()
        #expect(control.setSpeed(4.0, status: stopped(), now: at(0)).map(\.hex) == ["f7a20401a7fd"])
        #expect(control.isStarting(now: at(1)))
        #expect(control.statusReceived(stopped(), now: at(2)).map(\.hex) == [])
        #expect(control.statusReceived(running(0.8), now: at(5)).map(\.hex) == ["f7a20128cbfd"])
        #expect(control.statusReceived(running(1.2), now: at(6)).map(\.hex) == [])
        #expect(!control.isStarting(now: at(6)))
    }

    @Test func aSpeedThatWaitedTooLongIsDropped() {
        var late = SpeedControl()
        _ = late.setSpeed(4.0, status: stopped(), now: at(0))
        #expect(late.statusReceived(running(0.8), now: at(16)).map(\.hex) == [])
        var inTime = SpeedControl()
        _ = inTime.setSpeed(4.0, status: stopped(), now: at(0))
        #expect(inTime.statusReceived(running(0.8), now: at(14)).map(\.hex) == ["f7a20128cbfd"])
    }

    @Test func stopClearsASpeedThatWaitsForTheBelt() {
        var control = SpeedControl()
        _ = control.setSpeed(4.0, status: stopped(), now: at(0))
        #expect(control.setSpeed(0, status: stopped(), now: at(1)).map(\.hex) == ["f7a20100a3fd"])
        #expect(control.statusReceived(running(0.8), now: at(5)).map(\.hex) == [])
    }

    @Test func aSpeedOutsideTheLimitsIsClamped() {
        var control = SpeedControl()
        #expect(control.setSpeed(9.0, status: running(3.0), now: at(0)).map(\.hex) == ["f7a2013cdffd"])
        #expect(control.setSpeed(0.2, status: running(3.0), now: at(1)).map(\.hex) == ["f7a20105a8fd"])
    }

    @Test func aNudgeChangesTheSpeedOfARunningBelt() {
        var control = SpeedControl()
        let nudge = control.nudge(0.5, status: running(3.0), now: at(0))
        #expect(nudge?.kmh == 3.5)
        #expect(nudge?.frames.map(\.hex) == ["f7a20123c6fd"])
    }

    @Test func aSecondNudgeDuringTheRampStartsFromTheCommandedSpeed() {
        var control = SpeedControl()
        _ = control.nudge(0.5, status: running(3.0), now: at(0))
        #expect(control.nudge(0.5, status: running(3.1), now: at(1))?.kmh == 4.0)
        #expect(control.nudge(0.5, status: running(3.2), now: at(8))?.kmh == 3.7)
    }

    @Test func aNudgeStaysInsideTheLimits() {
        var control = SpeedControl()
        #expect(control.nudge(0.5, status: running(5.8), now: at(0))?.kmh == 6.0)
        #expect(control.nudge(-0.5, status: running(0.7), now: at(10))?.kmh == 0.5)
    }

    @Test func aNudgeDoesNotStartAStoppedBelt() {
        var control = SpeedControl()
        #expect(control.nudge(0.5, status: stopped(), now: at(0)) == nil)
        #expect(control.nudge(0.5, status: running(2.0), now: at(1))?.kmh == 2.5)
    }
}
