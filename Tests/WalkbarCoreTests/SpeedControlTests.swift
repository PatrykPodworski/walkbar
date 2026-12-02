import Testing
@testable import WalkbarCore

private let start = Instant(milliseconds: 1_796_029_200_000)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func at(milliseconds: Int) -> Instant {
    Instant(milliseconds: start.milliseconds + milliseconds)
}

private func stopped() -> Status {
    Status(beltState: 0, speedKmh: 0.0, mode: Mode.manual, seconds: 0, distanceKm: 0, steps: 0)
}

private func belt(_ beltState: Int, kmh: Double = 0, mode: Int = Mode.manual) -> Status {
    Status(beltState: beltState, speedKmh: kmh, mode: mode, seconds: 0, distanceKm: 0, steps: 0)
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

@Suite struct MainButtonTests {
    @Test func withoutALinkTheButtonIsADisabledStop() {
        #expect(SpeedControl().mainButton(status: nil, now: at(0)) == .stop(enabled: false))
    }

    @Test func anIdleBeltAtSpeedZeroShowsStart() {
        let control = SpeedControl()
        #expect(control.mainButton(status: belt(0), now: at(0)) == .start)
        #expect(control.mainButton(status: belt(4, mode: Mode.standby), now: at(0)) == .start)
    }

    @Test func aRunningBeltShowsStop() {
        #expect(SpeedControl().mainButton(status: belt(1, kmh: 3.0), now: at(0)) == .stop(enabled: true))
    }

    @Test func thePadsCountdownShowsTheDigitWithoutACommand() {
        let control = SpeedControl()
        #expect(control.mainButton(status: belt(9), now: at(0)) == .starting(secondsLeft: 4))
        #expect(control.mainButton(status: belt(8), now: at(1)) == .starting(secondsLeft: 3))
        #expect(control.mainButton(status: belt(7), now: at(2)) == .starting(secondsLeft: 2))
        #expect(control.mainButton(status: belt(6), now: at(3)) == .starting(secondsLeft: 1))
    }

    @Test func aPendingStartShowsStartingWithoutADigitUntilTheWaitEnds() {
        var control = SpeedControl()
        _ = control.setSpeed(SpeedControl.startKmh, status: belt(0), now: at(0))
        #expect(control.mainButton(status: belt(0), now: at(0)) == .starting(secondsLeft: nil))
        #expect(control.mainButton(status: belt(0), now: at(14)) == .starting(secondsLeft: nil))
        #expect(control.mainButton(status: belt(0), now: at(15)) == .start)
    }

    @Test func thePadsCountdownWinsOverAPendingStart() {
        var control = SpeedControl()
        _ = control.setSpeed(SpeedControl.startKmh, status: belt(0), now: at(0))
        #expect(control.mainButton(status: belt(9), now: at(1)) == .starting(secondsLeft: 4))
    }

    @Test func startShowsTwoSecondsAfterAStop() {
        var control = SpeedControl()
        _ = control.setSpeed(0, status: belt(1, kmh: 3.0), now: at(10))
        #expect(control.mainButton(status: belt(0), now: at(milliseconds: 11_900)) == .stop(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(12)) == .start)
    }

    @Test func anIdleBeltThatStillMovesShowsStop() {
        #expect(SpeedControl().mainButton(status: belt(0, kmh: 0.8), now: at(0)) == .stop(enabled: true))
    }

    @Test func anUnknownBeltStateShowsStop() {
        let control = SpeedControl()
        #expect(control.mainButton(status: belt(5, mode: Mode.standby), now: at(0)) == .stop(enabled: true))
        #expect(control.mainButton(status: belt(2), now: at(0)) == .stop(enabled: true))
    }

    @Test func aStopDuringThePadsCountdownKeepsTheDigitWhileThePadCounts() {
        var control = SpeedControl()
        _ = control.setSpeed(0, status: belt(8), now: at(1))
        #expect(control.mainButton(status: belt(8), now: at(1)) == .starting(secondsLeft: 3))
    }
}
