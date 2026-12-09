import Testing
@testable import WalkbarCore

@Suite struct WorkoutNoticesTests {
    @Test func aTimeStageInWholeMinutesShowsMinutes() {
        let notice = WorkoutNotice.stage(number: 3, of: 5, stage: Stage(kmh: 5.0, length: .seconds(600)))
        #expect(notice.title == "Stage 3/5: 5.0 km/h for 10 min")
    }

    @Test func aTimeStageWithSecondsShowsMinutesAndSeconds() {
        let notice = WorkoutNotice.stage(number: 2, of: 3, stage: Stage(kmh: 3.0, length: .seconds(90)))
        #expect(notice.title == "Stage 2/3: 3.0 km/h for 1:30")
    }

    @Test func aDistanceStageShowsKilometres() {
        #expect(WorkoutNotice.stage(number: 2, of: 3, stage: Stage(kmh: 3.0, length: .distanceKm(1))).title
            == "Stage 2/3: 3.0 km/h for 1.0 km")
        #expect(WorkoutNotice.stage(number: 2, of: 3, stage: Stage(kmh: 3.0, length: .distanceKm(0.25))).title
            == "Stage 2/3: 3.0 km/h for 0.25 km")
    }

    @Test func theEndOfAWorkoutNamesIt() {
        #expect(WorkoutNotice.done(name: "Hill intervals").title == "Workout done: Hill intervals")
    }
}
