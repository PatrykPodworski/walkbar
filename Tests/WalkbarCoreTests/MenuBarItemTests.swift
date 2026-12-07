import Testing
@testable import WalkbarCore

private func running(seconds: Int = 0, distanceKm: Double = 0, steps: Int = 0) -> Status {
    Status(beltState: 1, speedKmh: 5.0, mode: 1, seconds: seconds, distanceKm: distanceKm, steps: steps)
}

private let walk = running(seconds: 3725, distanceKm: 4.92, steps: 4886)

private let shortWalk = running(seconds: 725, distanceKm: 1.02, steps: 1400)

private let stopped = Status(beltState: 0, speedKmh: 0, mode: 1, seconds: 3725, distanceKm: 4.92, steps: 4886)

private let allOn = MenuBarItem(icon: true, speed: true, duration: true, distance: true, calories: true, steps: true)

private let allOff = MenuBarItem(
    icon: false, speed: false, duration: false, distance: false, calories: false, steps: false
)

@Suite struct MenuBarItemTests {
    @Test func theDefaultsShowTheIconAndTheSpeed() {
        let item = MenuBarItem()
        #expect(item.text(status: walk, kcal: 340.6) == "5.0")
        #expect(item.showsIcon(status: walk, kcal: 340.6) == true)
    }

    @Test func allSixOnShowEveryNumberInOrder() {
        #expect(allOn.text(status: walk, kcal: 340.6) == "5.0 · 1:02:05 · 4.92 · 341 · 4886")
        #expect(allOn.showsIcon(status: walk, kcal: 340.6) == true)

        var item = allOn
        item.units = true
        #expect(item.text(status: walk, kcal: 340.6) == "5.0 km/h · 1:02:05 · 4.92 km · 341 kcal · 4886 steps")
    }

    @Test func caloriesWithNoEstimateAreLeftOut() {
        #expect(allOn.text(status: walk, kcal: nil) == "5.0 · 1:02:05 · 4.92 · 4886")

        var item = allOff
        item.calories = true
        item.units = true
        #expect(item.text(status: walk, kcal: 340.6) == "341 kcal")
        #expect(item.text(status: walk, kcal: nil) == nil)
        #expect(item.showsIcon(status: walk, kcal: nil) == true)
    }

    @Test func stepsAloneHaveNoGroupingSeparator() {
        var item = allOff
        item.steps = true
        item.units = true
        #expect(item.text(status: running(steps: 12345), kcal: nil) == "12345 steps")
    }

    @Test func durationAloneUnderAnHourHasNoHours() {
        var item = allOff
        item.duration = true
        #expect(item.text(status: running(seconds: 725), kcal: nil) == "12:05")
        #expect(item.showsIcon(status: running(seconds: 725), kcal: nil) == false)
    }

    @Test func durationHasNoUnitWithUnitsOn() {
        var item = allOff
        item.duration = true
        item.units = true
        #expect(item.text(status: running(seconds: 725), kcal: nil) == "12:05")
    }

    @Test func distanceAloneHasTwoDecimalsAndTheUnit() {
        let item = MenuBarItem(speed: false, distance: true, units: true)
        #expect(item.text(status: running(distanceKm: 0.5), kcal: nil) == "0.50 km")
    }

    @Test func aSkippedPartLeavesNoDoubleSeparator() {
        let item = MenuBarItem(speed: true, duration: false, distance: true)
        #expect(item.text(status: walk, kcal: nil) == "5.0 · 4.92")
    }

    @Test func aStoppedBeltShowsNoNumbers() {
        #expect(allOn.text(status: stopped, kcal: 340.6) == nil)
        #expect(allOn.showsIcon(status: stopped, kcal: 340.6) == true)
    }

    @Test func theIconShowsWhenItIsOffAndTheBeltIsStopped() {
        let item = MenuBarItem(icon: false, speed: true)
        #expect(item.text(status: walk, kcal: nil) == "5.0")
        #expect(item.showsIcon(status: walk, kcal: nil) == false)
        #expect(item.text(status: stopped, kcal: nil) == nil)
        #expect(item.showsIcon(status: stopped, kcal: nil) == true)
    }

    @Test func theIconShowsWhenAllSixAreOff() {
        #expect(allOff.text(status: walk, kcal: 340.6) == nil)
        #expect(allOff.showsIcon(status: walk, kcal: 340.6) == true)
    }

    @Test func theIconShowsWithNoLink() {
        var item = allOn
        item.icon = false
        #expect(item.text(status: nil, kcal: nil) == nil)
        #expect(item.showsIcon(status: nil, kcal: nil) == true)
    }

    @Test func allPartsFollowTheOrderWithUnits() {
        var item = allOn
        item.order = [.steps, .speed, .distance, .calories, .duration]
        item.units = true
        #expect(item.text(status: shortWalk, kcal: 70) == "1400 steps · 5.0 km/h · 1.02 km · 70 kcal · 12:05")
    }

    @Test func allPartsFollowTheOrderWithoutUnits() {
        var item = allOn
        item.order = [.steps, .speed, .distance, .calories, .duration]
        #expect(item.text(status: shortWalk, kcal: 70) == "1400 · 5.0 · 1.02 · 70 · 12:05")
    }

    @Test func shownPartsFollowTheOrder() {
        let item = MenuBarItem(speed: true, steps: true, order: [.steps, .speed], units: true)
        #expect(item.text(status: shortWalk, kcal: 70) == "1400 steps · 5.0 km/h")
    }

    @Test func noStoredOrderIsTheDefaultOrder() {
        #expect(MenuBarItem.order(stored: nil) == [.speed, .duration, .distance, .calories, .steps, .stageLeft])
        #expect(MenuBarItem.order(stored: "") == [.speed, .duration, .distance, .calories, .steps, .stageLeft])
    }

    @Test func missingPartsComeLastInTheDefaultOrder() {
        #expect(
            MenuBarItem.order(stored: "steps,speed") == [.steps, .speed, .duration, .distance, .calories, .stageLeft]
        )
    }

    @Test func unknownAndRepeatedNamesAreDropped() {
        #expect(
            MenuBarItem.order(stored: "speed,bogus,speed,steps")
                == [.speed, .steps, .duration, .distance, .calories, .stageLeft]
        )
    }

    @Test func theStoredOrderReadsBack() {
        #expect(MenuBarItem.stored(order: MenuBarPart.allCases) == "speed,duration,distance,calories,steps,stageLeft")
        let order: [MenuBarPart] = [.calories, .stageLeft, .steps, .speed, .distance, .duration]
        #expect(MenuBarItem.stored(order: order) == "calories,stageLeft,steps,speed,distance,duration")
        #expect(MenuBarItem.order(stored: "calories,stageLeft,steps,speed,distance,duration") == order)
    }

    @Test func aMoveSwapsThePartWithItsNeighbor() {
        #expect(
            MenuBarItem.moved(.distance, by: -1, in: MenuBarPart.allCases)
                == [.speed, .distance, .duration, .calories, .steps, .stageLeft]
        )
        #expect(
            MenuBarItem.moved(.distance, by: 1, in: MenuBarPart.allCases)
                == [.speed, .duration, .calories, .distance, .steps, .stageLeft]
        )
    }

    @Test func aMovePastEitherEndChangesNothing() {
        #expect(MenuBarItem.moved(.speed, by: -1, in: MenuBarPart.allCases) == MenuBarPart.allCases)
        #expect(MenuBarItem.moved(.stageLeft, by: 1, in: MenuBarPart.allCases) == MenuBarPart.allCases)
    }

    @Test func theStageLeftShowsTheTimeLeftInTheStage() {
        let stage = Status(beltState: 1, speedKmh: 3.0, mode: 1, seconds: 348, distanceKm: 0.29, steps: 696)
        var item = MenuBarItem()
        item.stageLeft = true
        #expect(item.text(status: stage, kcal: nil, stageSecondsLeft: 252) == "3.0 · 4:12")
        item.units = true
        #expect(item.text(status: stage, kcal: nil, stageSecondsLeft: 252) == "3.0 km/h · 4:12 left")
        #expect(item.text(status: stage, kcal: nil, stageSecondsLeft: 3900) == "3.0 km/h · 1:05:00 left")
    }

    @Test func theStageLeftWithoutAWorkoutIsLeftOut() {
        var item = allOff
        item.stageLeft = true
        #expect(item.text(status: shortWalk, kcal: nil, stageSecondsLeft: 252) == "4:12")
        #expect(item.text(status: shortWalk, kcal: nil, stageSecondsLeft: nil) == nil)
        #expect(item.showsIcon(status: shortWalk, kcal: nil, stageSecondsLeft: nil) == true)
        #expect(item.showsIcon(status: shortWalk, kcal: nil, stageSecondsLeft: 252) == false)
    }

    @Test func theStageLeftNeedsARunningBelt() {
        var item = allOff
        item.stageLeft = true
        #expect(item.text(status: stopped, kcal: nil, stageSecondsLeft: 252) == nil)
        #expect(item.text(status: shortWalk, kcal: nil, stageSecondsLeft: 252) == "4:12")
    }

    @Test func theStageLeftIsOffByDefault() {
        #expect(MenuBarItem().text(status: shortWalk, kcal: nil, stageSecondsLeft: 252) == "5.0")
    }
}
