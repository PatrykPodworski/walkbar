import Testing
@testable import WalkbarCore

private let start = Instant(milliseconds: 1_796_029_200_000)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func running(_ seconds: Int, km: Double = 0, kmh: Double = 3.0) -> Status {
    Status(beltState: 1, speedKmh: kmh, mode: Mode.manual, seconds: seconds, distanceKm: km, steps: seconds * 2)
}

private func idle(_ seconds: Int, km: Double = 0, mode: Int = Mode.manual) -> Status {
    Status(beltState: 0, speedKmh: 0, mode: mode, seconds: seconds, distanceKm: km, steps: seconds * 2)
}

private func standby(_ seconds: Int, km: Double = 0) -> Status {
    Status(beltState: 4, speedKmh: 0, mode: Mode.standby, seconds: seconds, distanceKm: km, steps: seconds * 2)
}

private let hill = Workout(name: "Hill intervals", stages: [
    Stage(kmh: 3.0, length: .seconds(600)),
    Stage(kmh: 5.0, length: .distanceKm(1.0)),
    Stage(kmh: 3.0, length: .seconds(300)),
])

private func minutes(_ count: Int, _ kmh: Double = 3.0) -> Stage {
    Stage(kmh: kmh, length: .seconds(count * 60))
}

/// A run picked on a New walk at second 0. The belt runs from second 1, and stage 1 counts from 0.
private func started(_ workout: Workout = hill) -> WorkoutRun {
    var run = WorkoutRun(workout: workout, file: "hill-intervals.json", status: idle(0))
    run.commandSent(now: at(0))
    _ = run.statusReceived(running(1), now: at(1))
    return run
}

@Suite struct WorkoutRunStageTests {
    @Test func theFirstRunningStatusAfterThePickIsTheBaseOfStageOne() {
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: idle(100, km: 0.5))
        run.commandSent(now: at(0))
        #expect(run.statusReceived(idle(100, km: 0.5), now: at(1)) == [])
        #expect(run.statusReceived(running(101, km: 0.5), now: at(2)) == [])
        #expect(run.statusReceived(running(700, km: 3.0), now: at(600)) == [])
        #expect(run.statusReceived(running(701, km: 3.0), now: at(601)) == [
            .setSpeed(kmh: 5.0, command: "stage"),
            .notify(.stage(number: 2, of: 3, stage: Stage(kmh: 5.0, length: .distanceKm(1.0)))),
        ])
        #expect(run.currentKmh == 5.0)
    }

    @Test func aDistanceStageEndsAtItsBasePlusItsDistance() {
        var run = started()
        _ = run.statusReceived(running(600, km: 0.5), now: at(601))
        #expect(run.statusReceived(running(800, km: 1.49, kmh: 5.0), now: at(801)) == [])
        #expect(run.statusReceived(running(801, km: 1.5, kmh: 5.0), now: at(802)) == [
            .setSpeed(kmh: 3.0, command: "stage"),
            .notify(.stage(number: 3, of: 3, stage: Stage(kmh: 3.0, length: .seconds(300)))),
        ])
    }

    @Test func aLateSampleDoesNotMoveTheNextTimeBoundary() {
        var run = started(Workout(name: "Two", stages: [minutes(10), minutes(1), minutes(1)]))
        #expect(run.statusReceived(running(602), now: at(603)).count == 2)
        #expect(run.statusReceived(running(659), now: at(660)) == [])
        #expect(run.statusReceived(running(660), now: at(661)).count == 2)
    }

    @Test func aLateSampleDoesNotMoveTheNextDistanceBoundary() {
        var run = started(Workout(name: "Two", stages: [
            Stage(kmh: 3.0, length: .distanceKm(0.5)), Stage(kmh: 3.0, length: .distanceKm(0.5)), minutes(1),
        ]))
        #expect(run.statusReceived(running(600, km: 0.52), now: at(601)).count == 2)
        #expect(run.statusReceived(running(1190, km: 0.99), now: at(1191)) == [])
        #expect(run.statusReceived(running(1200, km: 1.0), now: at(1201)).count == 2)
    }

    @Test func theLastStagePausesAndCompletesTheWorkout() {
        var run = started(Workout(name: "Short", stages: [minutes(1), minutes(1)]))
        _ = run.statusReceived(running(60), now: at(61))
        #expect(run.statusReceived(running(120), now: at(121)) == [
            .pause, .notify(.done(name: "Short")), .ended(.completed),
        ])
        #expect(run.record == WorkoutRecord(
            name: "Short", file: "hill-intervals.json", stagesDone: 2, stages: 2, ended: .completed
        ))
        #expect(run.statusReceived(running(121), now: at(122)) == [])
    }

    @Test func anIdleBeltAddsNoProgressAndContinuesAtTheStageSpeed() {
        var run = started()
        _ = run.statusReceived(running(600), now: at(601))
        #expect(run.statusReceived(idle(650, km: 0.3), now: at(700)) == [])
        #expect(run.statusReceived(idle(650, km: 0.3), now: at(800)) == [])
        #expect(run.currentKmh == 5.0)
        #expect(run.progress.stageNumber == 2)
    }

    @Test func aLinkGapPastTwoStageEndsLandsOnTheRightStage() {
        let workout = Workout(name: "Four", stages: [minutes(1), minutes(1, 4.0), minutes(1, 5.0), minutes(1)])
        var run = started(workout)
        #expect(run.statusReceived(running(130, kmh: 3.0), now: at(200)) == [
            .setSpeed(kmh: 5.0, command: "stage"),
            .notify(.stage(number: 3, of: 4, stage: minutes(1, 5.0))),
        ])
        #expect(run.record?.stagesDone == 2)
    }

    @Test func aLinkGapPastTheEndCompletesTheWorkout() {
        var run = started(Workout(name: "Four", stages: [minutes(1), minutes(1), minutes(1), minutes(1)]))
        #expect(run.statusReceived(running(300), now: at(400)) == [
            .pause, .notify(.done(name: "Four")), .ended(.completed),
        ])
    }

    @Test func aLinkGapWithAnIdleBeltMovesOnWithoutSendingASpeed() {
        var run = started(Workout(name: "Four", stages: [minutes(1), minutes(1, 4.0), minutes(1), minutes(1)]))
        #expect(run.statusReceived(idle(70), now: at(200)) == [
            .notify(.stage(number: 2, of: 4, stage: minutes(1, 4.0))),
        ])
        #expect(run.currentKmh == 4.0)
    }
}

@Suite struct WorkoutRunEndTests {
    @Test func standbyAfterTheBeltRanEndsTheWorkoutEarly() {
        var run = started()
        _ = run.statusReceived(idle(300), now: at(400))
        #expect(run.statusReceived(standby(300), now: at(401)) == [.ended(.endedEarly)])
        #expect(run.record?.ended == .endedEarly)
    }

    @Test func aPickFromStandbyWaitsForTheCountersToReset() {
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: standby(300, km: 0.4))
        run.commandSent(now: at(0))
        #expect(run.statusReceived(standby(300, km: 0.4), now: at(1)) == [])
        #expect(run.statusReceived(running(300, km: 0.4), now: at(2)) == [])
        #expect(run.record == nil)
        #expect(run.statusReceived(running(1), now: at(3)) == [])
        #expect(run.record?.stagesDone == 0)
        #expect(run.statusReceived(running(599, km: 0.3), now: at(601)) == [])
        #expect(run.statusReceived(running(600, km: 0.3), now: at(602)).count == 2)
    }

    @Test func countersBelowTheStageBaseEndTheWorkoutEarly() {
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: running(500, km: 1.0))
        run.commandSent(now: at(0))
        _ = run.statusReceived(running(500, km: 1.0), now: at(1))
        #expect(run.statusReceived(running(400, km: 1.0), now: at(2)) == [.ended(.endedEarly)])
    }

    @Test func endingTheRunEndsItEarlyWithTheStagesDone() {
        var run = started()
        _ = run.statusReceived(running(600), now: at(601))
        run.end()
        #expect(run.record == WorkoutRecord(
            name: "Hill intervals", file: "hill-intervals.json", stagesDone: 1, stages: 3, ended: .endedEarly
        ))
        #expect(run.statusReceived(running(5000, km: 5), now: at(5000)) == [])
    }

    @Test func theRecordWaitsForTheBeltToRun() {
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: idle(0))
        #expect(run.record == nil)
        _ = run.statusReceived(idle(0), now: at(1))
        #expect(run.record == nil)
        _ = run.statusReceived(running(1), now: at(2))
        #expect(run.record == WorkoutRecord(
            name: "Hill intervals", file: "hill-intervals.json", stagesDone: 0, stages: 3, ended: .endedEarly
        ))
    }
}

@Suite struct WorkoutRunHoldTests {
    @Test func aRemoteSpeedIsHeldSixSecondsAfterTheLastCommand() {
        var run = started()
        #expect(run.statusReceived(running(4, kmh: 3.5), now: at(5)) == [])
        #expect(run.statusReceived(running(5, kmh: 3.5), now: at(6)) == [.setSpeed(kmh: 3.0, command: "hold")])
    }

    @Test func aHoldIsSentAtMostOnceInSixSeconds() {
        var run = started()
        #expect(run.statusReceived(running(5, kmh: 3.5), now: at(6)) == [.setSpeed(kmh: 3.0, command: "hold")])
        #expect(run.statusReceived(running(10, kmh: 3.5), now: at(11)) == [])
        #expect(run.statusReceived(running(11, kmh: 3.5), now: at(12)) == [.setSpeed(kmh: 3.0, command: "hold")])
    }

    @Test func aCommandSentByThePadRestartsTheWait() {
        var run = started()
        run.commandSent(now: at(4))
        #expect(run.statusReceived(running(8, kmh: 3.5), now: at(9)) == [])
        #expect(run.statusReceived(running(9, kmh: 3.5), now: at(10)) == [.setSpeed(kmh: 3.0, command: "hold")])
    }

    @Test func theStageSpeedNeedsNoHold() {
        var run = started()
        #expect(run.statusReceived(running(20, kmh: 3.0), now: at(30)) == [])
        #expect(run.statusReceived(running(21, kmh: 2.96), now: at(31)) == [])
    }

    @Test func anIdleBeltIsNotHeld() {
        var run = started()
        #expect(run.statusReceived(idle(20), now: at(30)) == [])
    }
}

@Suite struct WorkoutProgressTests {
    @Test func aTimeStageShowsTheTimeLeft() {
        var run = started()
        _ = run.statusReceived(running(348), now: at(349))
        let progress = run.progress
        #expect(progress.stageText == "Stage 1/3 · 3.0 km/h · 4:12 left")
        #expect(progress.totalText == "Total left 21:12")
        #expect(progress.stageSecondsLeft == 252)
        #expect(abs(progress.markerMinutes - 5.8) < 1e-9)
    }

    @Test func aDistanceStageShowsTheDistanceLeft() {
        var run = started()
        _ = run.statusReceived(running(600, km: 0.5), now: at(601))
        _ = run.statusReceived(running(900, km: 0.88, kmh: 5.0), now: at(901))
        let progress = run.progress
        #expect(progress.stageText == "Stage 2/3 · 5.0 km/h · 0.62 km left")
        #expect(progress.stageSecondsLeft == 446)
        #expect(progress.totalText == "Total left 12:26")
        #expect(abs(progress.markerMinutes - 14.56) < 1e-9)
    }

    @Test func beforeTheBeltRunsStageOneIsFull() {
        let run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: standby(300))
        let progress = run.progress
        #expect(progress.stageText == "Stage 1/3 · 3.0 km/h · 10:00 left")
        #expect(progress.totalText == "Total left 27:00")
        #expect(progress.markerMinutes == 0)
    }

    @Test func theTimeLeftFromAnHourHasHours() {
        var run = started(Workout(name: "Long", stages: [minutes(90)]))
        _ = run.statusReceived(running(60), now: at(61))
        #expect(run.progress.stageText == "Stage 1/1 · 3.0 km/h · 1:29:00 left")
    }
}

@Suite struct WorkoutRunZeroSecondsTests {
    @Test func countersBelowTheLastStatusEndTheWorkoutEarly() {
        var run = started()
        _ = run.statusReceived(running(200), now: at(201))
        #expect(run.statusReceived(running(3), now: at(202)) == [.ended(.endedEarly)])
        #expect(run.endedOnNewWalk == true)
    }

    @Test func standbyIsNotANewWalk() {
        var run = started()
        _ = run.statusReceived(running(200), now: at(201))
        #expect(run.statusReceived(standby(200), now: at(202)) == [.ended(.endedEarly)])
        #expect(run.endedOnNewWalk == false)
    }

    @Test func aRunningStatusAtZeroSecondsGivesNoBase() {
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: idle(0))
        #expect(run.statusReceived(running(0), now: at(1)) == [])
        #expect(run.record == nil)
        _ = run.statusReceived(running(1), now: at(2))
        #expect(run.record?.stagesDone == 0)
        #expect(run.statusReceived(running(599), now: at(600)) == [])
        #expect(run.statusReceived(running(600), now: at(601)).count == 2)
    }
}

@Suite struct WorkoutRunRenameTests {
    @Test func aRenameSetsTheNameAndFileOfTheRecordAndKeepsTheStage() {
        var run = started()
        _ = run.statusReceived(running(600, km: 0.5), now: at(601))
        run.rename(name: "Hill", file: "hill.json")
        #expect(run.record == WorkoutRecord(name: "Hill", file: "hill.json", stagesDone: 1, stages: 3, ended: .endedEarly))
        #expect(run.progress.name == "Hill")
        #expect(run.progress.stageNumber == 2)
        #expect(run.progress.stageKmLeft == 1.0)
        #expect(run.progress.stageSecondsLeft == 720)
        #expect(run.statusReceived(running(801, km: 1.5, kmh: 5.0), now: at(802)) == [
            .setSpeed(kmh: 3.0, command: "stage"),
            .notify(.stage(number: 3, of: 3, stage: Stage(kmh: 3.0, length: .seconds(300)))),
        ])
    }
}
