import Testing
@testable import WalkbarCore

private func running(seconds: Int = 0, distanceKm: Double = 0, steps: Int = 0) -> Status {
    Status(beltState: 1, speedKmh: 5.0, mode: 1, seconds: seconds, distanceKm: distanceKm, steps: steps)
}

private let walk = running(seconds: 3725, distanceKm: 4.92, steps: 4886)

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
        #expect(allOn.text(status: walk, kcal: 340.6) == "5.0 · 1:02:05 · 4.92 km · 341 kcal · 4886 steps")
        #expect(allOn.showsIcon(status: walk, kcal: 340.6) == true)
    }

    @Test func caloriesWithNoEstimateAreLeftOut() {
        #expect(allOn.text(status: walk, kcal: nil) == "5.0 · 1:02:05 · 4.92 km · 4886 steps")

        var item = allOff
        item.calories = true
        #expect(item.text(status: walk, kcal: 340.6) == "341 kcal")
        #expect(item.text(status: walk, kcal: nil) == nil)
        #expect(item.showsIcon(status: walk, kcal: nil) == true)
    }

    @Test func stepsAloneHaveNoGroupingSeparator() {
        var item = allOff
        item.steps = true
        #expect(item.text(status: running(steps: 12345), kcal: nil) == "12345 steps")
    }

    @Test func durationAloneUnderAnHourHasNoHours() {
        var item = allOff
        item.duration = true
        #expect(item.text(status: running(seconds: 725), kcal: nil) == "12:05")
        #expect(item.showsIcon(status: running(seconds: 725), kcal: nil) == false)
    }

    @Test func distanceAloneHasTwoDecimalsAndTheUnit() {
        let item = MenuBarItem(speed: false, distance: true)
        #expect(item.text(status: running(distanceKm: 0.5), kcal: nil) == "0.50 km")
    }

    @Test func aSkippedPartLeavesNoDoubleSeparator() {
        let item = MenuBarItem(speed: true, duration: false, distance: true)
        #expect(item.text(status: walk, kcal: nil) == "5.0 · 4.92 km")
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
}
