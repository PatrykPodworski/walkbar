import Testing
@testable import WalkbarCore

// 2026-11-30T10:00:00+01:00
private let start = Instant(milliseconds: 1_796_029_200_000)
private let body = BodyMetrics(heightM: 1.75, weightKg: 70)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func sample(_ second: Int, _ kmh: Double) -> Event {
    let status = Status(beltState: 1, speedKmh: kmh, mode: Mode.manual, seconds: second, distanceKm: 0, steps: 0)
    return .sample(at: at(second), status: status, frame: "")
}

private func samples(_ seconds: ClosedRange<Int>, _ kmh: Double) -> [Event] {
    seconds.map { sample($0, kmh) }
}

@Suite struct CaloriesTests {
    @Test func tenMinutesAtFourKilometresPerHour() {
        #expect(abs(Calories.kcal(events: samples(0...600, 4.0), body: body) - 40.47) <= 0.01)
        #expect(abs(Calories.kcal(events: [sample(0, 4.0), sample(600, 4.0)], body: body) - 40.47) <= 0.01)
    }

    @Test func fiveMinutesAtThreeKilometresPerHour() {
        #expect(abs(Calories.kcal(events: samples(0...300, 3.0), body: body) - 17.01) <= 0.01)
    }

    @Test func thePausedBeltAddsNothing() {
        let events = samples(0...300, 3.0) + [sample(300, 0.0), sample(300, 0.0), sample(300, 0.0)]
        #expect(abs(Calories.kcal(events: events, body: body) - 17.01) <= 0.01)
    }

    @Test func aLinkGapAddsItsBeltSecondsAtTheSpeedBeforeTheGap() {
        let events = samples(0...300, 3.0)
            + [.link(at: at(301), lost: true), .link(at: at(420), lost: false), sample(420, 4.0)]
        #expect(abs(Calories.kcal(events: events, body: body) - 23.81) <= 0.01)
    }

    @Test func noSamplesGiveNothing() {
        #expect(Calories.kcal(events: [], body: body) == 0)
        #expect(Calories.kcal(events: [.command(at: at(0), name: "speed", kmh: 4.0)], body: body) == 0)
    }

    @Test func commandsAndLinkEventsDoNotChangeTheEstimate() {
        let events: [Event] = [
            .command(at: at(0), name: "speed", kmh: 4.0),
            sample(0, 4.0),
            .link(at: at(100), lost: true),
            .command(at: at(200), name: "nudge", kmh: 6.0),
            .link(at: at(300), lost: false),
            sample(600, 4.0),
            .command(at: at(601), name: "stop", kmh: 0),
        ]
        #expect(abs(Calories.kcal(events: events, body: body) - 40.47) <= 0.01)
    }
}
