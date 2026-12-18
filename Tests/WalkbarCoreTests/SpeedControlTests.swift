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

private func idle(beltState: Int = 0, mode: Int = Mode.manual, seconds: Int) -> Status {
    Status(beltState: beltState, speedKmh: 0, mode: mode, seconds: seconds, distanceKm: 0.1, steps: 150)
}

/// A control whose pad has shown a paused walk since second 0.
private func pausedControl() -> SpeedControl {
    var control = SpeedControl()
    _ = control.statusReceived(idle(seconds: 120), now: at(0))
    return control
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
        #expect(control.statusReceived(running(0.8), now: at(5)).map(\.hex) == ["f7a20100a3fd"])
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
    @Test func withoutALinkTheButtonIsADisabledPause() {
        #expect(SpeedControl().mainButton(status: nil, now: at(0)) == .pause(enabled: false))
    }

    @Test func anIdleBeltAtSpeedZeroShowsStartAfterTwoSeconds() {
        var stopped = SpeedControl()
        _ = stopped.statusReceived(belt(0), now: at(0))
        #expect(stopped.mainButton(status: belt(0), now: at(milliseconds: 1_900)) == .pause(enabled: true))
        #expect(stopped.mainButton(status: belt(0), now: at(2)) == .start)
        var standby = SpeedControl()
        _ = standby.statusReceived(belt(4, mode: Mode.standby), now: at(0))
        #expect(standby.mainButton(status: belt(4, mode: Mode.standby), now: at(2)) == .start)
    }

    @Test func anyOtherStatusRestartsTheTwoSecondsOfIdle() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(0), now: at(0))
        _ = control.statusReceived(belt(0, kmh: 0.4), now: at(1))
        _ = control.statusReceived(belt(0), now: at(2))
        #expect(control.mainButton(status: belt(0), now: at(milliseconds: 3_900)) == .pause(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(4)) == .start)
    }

    @Test func aStopFromTheRemoteShowsStartAfterTwoSecondsOfIdle() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(0, kmh: 0.8), now: at(0))
        _ = control.statusReceived(belt(0), now: at(1))
        #expect(control.mainButton(status: belt(0), now: at(1)) == .pause(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(milliseconds: 2_900)) == .pause(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(3)) == .start)
    }

    @Test func aLostLinkRestartsTheTwoSecondsOfIdle() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(0), now: at(0))
        control.linkLost()
        _ = control.statusReceived(belt(0), now: at(6))
        #expect(control.mainButton(status: belt(0), now: at(7)) == .pause(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(8)) == .start)
    }

    @Test func startShowsTwoSecondsAfterAStop() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(0), now: at(0))
        _ = control.setSpeed(0, status: belt(0), now: at(10))
        #expect(control.mainButton(status: belt(0), now: at(milliseconds: 11_900)) == .pause(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(12)) == .start)
    }

    @Test func aRunningBeltShowsPauseAlsoWithAPendingStart() {
        var control = SpeedControl()
        _ = control.setSpeed(SpeedControl.startKmh, status: belt(0), now: at(0))
        #expect(control.mainButton(status: belt(1, kmh: 0.5), now: at(1)) == .pause(enabled: true))
    }

    @Test func thePadsCountdownShowsTheDigitWithoutACommand() {
        var control = SpeedControl()
        for (second, state) in [9, 8, 7, 6].enumerated() {
            _ = control.statusReceived(belt(state), now: at(second))
        }
        #expect(control.mainButton(status: belt(9), now: at(0)) == .starting(secondsLeft: 4))
        #expect(control.mainButton(status: belt(8), now: at(1)) == .starting(secondsLeft: 3))
        #expect(control.mainButton(status: belt(7), now: at(2)) == .starting(secondsLeft: 2))
        #expect(control.mainButton(status: belt(6), now: at(3)) == .starting(secondsLeft: 1))
    }

    @Test func aPendingStartShowsStartingWithoutADigitUntilTheWaitEnds() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(0), now: at(0))
        _ = control.setSpeed(SpeedControl.startKmh, status: belt(0), now: at(0))
        _ = control.statusReceived(belt(0), now: at(1))
        #expect(control.mainButton(status: belt(0), now: at(1)) == .starting(secondsLeft: nil))
        _ = control.statusReceived(belt(0), now: at(14))
        #expect(control.mainButton(status: belt(0), now: at(14)) == .starting(secondsLeft: nil))
        #expect(control.mainButton(status: belt(0), now: at(15)) == .start)
    }

    @Test func thePadsCountdownWinsOverAPendingStart() {
        var control = SpeedControl()
        _ = control.setSpeed(SpeedControl.startKmh, status: belt(0), now: at(0))
        _ = control.statusReceived(belt(9), now: at(1))
        #expect(control.mainButton(status: belt(9), now: at(1)) == .starting(secondsLeft: 4))
    }

    @Test func anIdleBeltThatStillMovesShowsPause() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(0, kmh: 0.8), now: at(0))
        #expect(control.mainButton(status: belt(0, kmh: 0.8), now: at(5)) == .pause(enabled: true))
    }

    @Test func anUnknownBeltStateShowsPause() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(5, mode: Mode.standby), now: at(0))
        #expect(control.mainButton(status: belt(5, mode: Mode.standby), now: at(5)) == .pause(enabled: true))
        _ = control.statusReceived(belt(2), now: at(6))
        #expect(control.mainButton(status: belt(2), now: at(11)) == .pause(enabled: true))
    }

    @Test func anIdleBeltWithCountersInManualModeShowsPausedAfterTwoSeconds() {
        let control = pausedControl()
        #expect(control.mainButton(status: idle(seconds: 120), now: at(milliseconds: 1_900)) == .pause(enabled: true))
        #expect(control.mainButton(status: idle(seconds: 120), now: at(2)) == .paused)
    }

    @Test func anIdleBeltWithCountersAtZeroShowsStart() {
        var control = SpeedControl()
        _ = control.statusReceived(idle(seconds: 0), now: at(0))
        #expect(control.mainButton(status: idle(seconds: 0), now: at(2)) == .start)
    }

    @Test func standbyWithCountersShowsStartBecauseTheNextStartResetsThem() {
        var control = SpeedControl()
        let standby = idle(beltState: 4, mode: Mode.standby, seconds: 120)
        _ = control.statusReceived(standby, now: at(0))
        #expect(control.mainButton(status: standby, now: at(2)) == .start)
    }

    @Test func aStopDuringThePadsCountdownKeepsTheDigitWhileThePadCounts() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(8), now: at(0))
        _ = control.setSpeed(0, status: belt(8), now: at(1))
        #expect(control.mainButton(status: belt(8), now: at(1)) == .starting(secondsLeft: 3))
    }
}

@Suite struct StopOnRunTests {
    @Test func aStopDuringThePadsCountdownIsSentAgainOnceWhenTheBeltRuns() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(8), now: at(0))
        #expect(control.setSpeed(0, status: belt(8), now: at(milliseconds: 500)).map(\.hex) == ["f7a20100a3fd"])
        #expect(control.statusReceived(belt(7), now: at(1)).map(\.hex) == [])
        #expect(control.statusReceived(belt(1, kmh: 0.5), now: at(4)).map(\.hex) == ["f7a20100a3fd"])
        #expect(control.statusReceived(belt(1, kmh: 0.5), now: at(5)).map(\.hex) == [])
    }

    @Test func aStopDuringAPendingStartIsSentAgainInPlaceOfTheSpeed() {
        var control = SpeedControl()
        _ = control.setSpeed(SpeedControl.startKmh, status: belt(0), now: at(0))
        _ = control.setSpeed(0, status: belt(0), now: at(1))
        #expect(control.statusReceived(belt(0), now: at(2)).map(\.hex) == [])
        #expect(control.statusReceived(belt(9), now: at(3)).map(\.hex) == [])
        #expect(control.statusReceived(belt(1, kmh: 0.5), now: at(7)).map(\.hex) == ["f7a20100a3fd"])
    }

    @Test func aStopFromTheRunAgainWaitsTwoSecondsBeforeStart() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(8), now: at(0))
        _ = control.setSpeed(0, status: belt(8), now: at(milliseconds: 500))
        _ = control.statusReceived(belt(1, kmh: 0.5), now: at(4))
        _ = control.statusReceived(belt(0), now: at(5))
        #expect(control.mainButton(status: belt(0), now: at(milliseconds: 5_900)) == .pause(enabled: true))
        #expect(control.mainButton(status: belt(0), now: at(7)) == .start)
    }

    @Test func idleAfterTheCountdownMeansThePadTookTheStop() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(8), now: at(0))
        _ = control.setSpeed(0, status: belt(8), now: at(milliseconds: 500))
        _ = control.statusReceived(belt(0), now: at(milliseconds: 1_500))
        #expect(control.statusReceived(belt(1, kmh: 0.5), now: at(10)).map(\.hex) == [])
    }

    @Test func aStopIsNotSentAgainAfterFifteenSeconds() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(8), now: at(0))
        _ = control.setSpeed(0, status: belt(8), now: at(milliseconds: 500))
        #expect(control.statusReceived(belt(1, kmh: 0.5), now: at(16)).map(\.hex) == [])
    }

    @Test func aSpeedAfterTheStopCancelsTheStopAgain() {
        var control = SpeedControl()
        _ = control.statusReceived(belt(8), now: at(0))
        _ = control.setSpeed(0, status: belt(8), now: at(milliseconds: 500))
        _ = control.setSpeed(4.0, status: belt(7), now: at(2))
        #expect(control.statusReceived(belt(1, kmh: 0.5), now: at(5)).map(\.hex) == ["f7a20128cbfd"])
    }

    @Test func aStopOnARunningBeltIsNotRemembered() {
        var control = SpeedControl()
        _ = control.setSpeed(0, status: running(3.0), now: at(0))
        #expect(control.statusReceived(running(2.0), now: at(1)).map(\.hex) == [])
    }
}

@Suite struct EndTests {
    @Test func endFromPausedSwitchesThePadToStandby() {
        var control = pausedControl()
        #expect(control.end(status: idle(seconds: 120), now: at(3)).map(\.hex) == ["f7a20202a6fd"])
    }

    @Test func endFromAnyOtherStateSendsNothing() {
        var running = pausedControl()
        #expect(running.end(status: idle(beltState: 1, seconds: 120), now: at(3)).map(\.hex) == [])
        var settling = pausedControl()
        #expect(settling.end(status: idle(seconds: 120), now: at(1)).map(\.hex) == [])
        var new = SpeedControl()
        _ = new.statusReceived(idle(seconds: 0), now: at(0))
        #expect(new.end(status: idle(seconds: 0), now: at(3)).map(\.hex) == [])
        var stopping = pausedControl()
        _ = stopping.end(status: idle(seconds: 120), now: at(3))
        #expect(stopping.end(status: idle(seconds: 120), now: at(4)).map(\.hex) == [])
    }

    @Test func endShowsStoppingUntilThePadReportsStandby() {
        var control = pausedControl()
        _ = control.end(status: idle(seconds: 120), now: at(3))
        _ = control.statusReceived(idle(seconds: 120), now: at(4))
        #expect(control.mainButton(status: idle(seconds: 120), now: at(4)) == .stopping)
        let standby = idle(beltState: 4, mode: Mode.standby, seconds: 120)
        _ = control.statusReceived(standby, now: at(5))
        #expect(control.mainButton(status: standby, now: at(5)) == .start)
        #expect(!control.endFailed(now: at(9)))
    }

    @Test func endWithoutStandbyForFiveSecondsShowsPausedAgainAndFails() {
        var control = pausedControl()
        _ = control.end(status: idle(seconds: 120), now: at(3))
        #expect(control.mainButton(status: idle(seconds: 120), now: at(milliseconds: 7_900)) == .stopping)
        #expect(!control.endFailed(now: at(milliseconds: 7_900)))
        #expect(control.mainButton(status: idle(seconds: 120), now: at(8)) == .paused)
        #expect(control.endFailed(now: at(8)))
    }

    @Test func aLaterCommandClearsTheFailedEnd() {
        var control = pausedControl()
        _ = control.end(status: idle(seconds: 120), now: at(3))
        #expect(control.endFailed(now: at(10)))
        _ = control.setSpeed(SpeedControl.startKmh, status: idle(seconds: 120), now: at(11))
        #expect(!control.endFailed(now: at(12)))
    }
}

@Suite struct NextButtonChangeTests {
    @Test func anIdleBeltChangesTheButtonOnceAfterTwoSeconds() {
        var control = SpeedControl()
        #expect(control.nextButtonChange(after: at(0)) == nil)
        _ = control.statusReceived(belt(0), now: at(0))
        #expect(control.nextButtonChange(after: at(0)) == at(2))
        _ = control.statusReceived(belt(0), now: at(1))
        #expect(control.nextButtonChange(after: at(1)) == at(2))
        #expect(control.nextButtonChange(after: at(2)) == nil)
    }

    @Test func aPauseChangesTheButtonTwoSecondsLater() {
        var control = pausedControl()
        _ = control.setSpeed(0, status: idle(seconds: 120), now: at(10))
        #expect(control.nextButtonChange(after: at(10)) == at(12))
        #expect(control.nextButtonChange(after: at(12)) == nil)
    }

    @Test func aPendingStartChangesTheButtonWhenTheWaitEnds() {
        var control = SpeedControl()
        _ = control.setSpeed(4.0, status: stopped(), now: at(0))
        #expect(control.nextButtonChange(after: at(0)) == at(15))
        _ = control.statusReceived(running(0.8), now: at(5))
        #expect(control.nextButtonChange(after: at(5)) == nil)
    }

    @Test func aStopChangesTheButtonAfterFiveSecondsWithoutStandby() {
        var control = pausedControl()
        _ = control.end(status: idle(seconds: 120), now: at(10))
        #expect(control.nextButtonChange(after: at(10)) == at(15))
        _ = control.statusReceived(idle(beltState: 4, mode: Mode.standby, seconds: 120), now: at(11))
        #expect(control.nextButtonChange(after: at(11)) == nil)
    }

    @Test func theEarliestOfTwoChangesComesFirst() {
        var control = SpeedControl()
        _ = control.statusReceived(stopped(), now: at(0))
        _ = control.setSpeed(4.0, status: stopped(), now: at(1))
        #expect(control.nextButtonChange(after: at(1)) == at(2))
        #expect(control.nextButtonChange(after: at(2)) == at(16))
    }
}
