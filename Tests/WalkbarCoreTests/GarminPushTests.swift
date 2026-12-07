import Foundation
import Testing
@testable import WalkbarCore

private let zone = TimeZone(secondsFromGMT: 3600)!
// 2026-11-30T10:00:00+01:00
private let start = Instant(milliseconds: 1_796_029_200_000)
private let body = BodyMetrics(heightM: 1.75, weightKg: 70)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func text(_ second: Int) -> String {
    Timestamps(timeZone: zone).text(at(second))
}

/// A log line of a walk that starts `from` seconds after 10:00 and ends `to` seconds after it.
private func line(
    from: Int = 0, to: Int, seconds: Int? = nil, distanceKm: Double = 2.01, kcal: Int? = nil,
    garmin: GarminRecord? = nil, commands: [(second: Int, name: String)] = []
) -> WalkLine {
    var fields: [(String, JSON)] = [
        ("started_at", .string(text(from))),
        ("ended_at", .string(text(to))),
        ("seconds", .int(seconds ?? to - from)),
        ("distance_km", .double(distanceKm)),
        ("steps", .int(3120)),
    ]
    if let kcal { fields.append(("kcal", .int(kcal))) }
    fields.append(("commands", .array(commands.map {
        .object([("at", .string(text($0.second))), ("command", .string($0.name)), ("kmh", .double(0))])
    })))
    fields.append(("samples_file", .string("sessions/\(Timestamps(timeZone: zone).fileName(at(from))).jsonl")))
    if let garmin { fields.append(("garmin", garmin.json)) }
    return WalkLine(line: JSON.object(fields).text)!
}

@Suite struct GarminPlanTests {
    @Test func aWalkIsPushedTenMinutesAfterItsEnd() {
        let walk = line(to: 1800)
        #expect(GarminPush.plan(lines: [walk], now: at(1800 + 540), pushSince: at(-60), body: body) == [])
        #expect(GarminPush.plan(lines: [walk], now: at(1800 + 600), pushSince: at(-60), body: body) == [.push(walk)])
    }

    @Test func aWalkEndedWithStopIsPushedAtOnce() {
        let ended = line(to: 1800, commands: [(1795, "stop"), (1830, "end")])
        #expect(GarminPush.plan(lines: [ended], now: at(1830), pushSince: at(-60), body: body) == [.push(ended)])
        let paused = line(to: 1800, commands: [(1795, "stop")])
        #expect(GarminPush.plan(lines: [paused], now: at(1830), pushSince: at(-60), body: body) == [])
    }

    @Test func aWalkIsPushedAtOnceWhenANewerWalkFollowsIt() {
        let first = line(to: 1800)
        let second = line(from: 1900, to: 1990)
        let plan = GarminPush.plan(lines: [first, second], now: at(2000), pushSince: at(-60), body: body)
        #expect(plan == [.push(first)])
    }

    @Test func aWalkThatEndedBeforeThePushWasTurnedOnIsSkipped() {
        let walk = line(to: 1800)
        #expect(GarminPush.plan(lines: [walk], now: at(3600), pushSince: at(1800), body: body) == [])
        #expect(GarminPush.plan(lines: [walk], now: at(3600), pushSince: at(1799), body: body) == [.push(walk)])
    }

    @Test func aWalkWaitsWithoutHeightAndWeight() {
        let walk = line(to: 1800)
        let resumed = line(from: 4000, to: 5800, garmin: GarminRecord(activityId: 1001, seconds: 900))
        let plan = GarminPush.plan(lines: [walk, resumed], now: at(7200), pushSince: at(-60), body: nil)
        #expect(plan == [.waitForBody, .waitForBody])
    }

    @Test func aWalkPushedWithTheSameSecondsIsDone() {
        let walk = line(to: 1800, garmin: GarminRecord(activityId: 1001, seconds: 1800))
        #expect(GarminPush.plan(lines: [walk], now: at(3600), pushSince: at(-60), body: body) == [])
    }

    @Test func aResumedWalkReplacesItsActivity() {
        let walk = line(to: 1800, garmin: GarminRecord(activityId: 1001, seconds: 900))
        let plan = GarminPush.plan(lines: [walk], now: at(3600), pushSince: at(-60), body: body)
        #expect(plan == [.replace(walk, oldActivityId: 1001)])
    }
}

@Suite struct GarminArgumentsTests {
    @Test func theArgumentsDescribeAManualWalk() {
        let walk = line(from: 59, to: 1900, seconds: 1801, distanceKm: 2.01)
        #expect(GarminPush.addArguments(walk: walk, kcal: 250, timeZone: zone) == [
            "activity", "create", "--type", "walking", "--name", "Walking pad", "--start", "2026-11-30 10:00",
            "--duration", "31", "--distance", "2.01", "--calories", "250",
        ])
    }

    @Test func theStartUsesTheGivenTimeZone() {
        let walk = line(from: 59, to: 1900)
        let arguments = GarminPush.addArguments(walk: walk, kcal: 250, timeZone: TimeZone(secondsFromGMT: 0)!)
        #expect(arguments[7] == "2026-11-30 09:00")
    }

    @Test func theDurationIsBeltTimeInWholeMinutesRoundedUp() {
        let arguments = { (seconds: Int) in
            GarminPush.addArguments(walk: line(to: 1900, seconds: seconds), kcal: 250, timeZone: zone)[9]
        }
        #expect(arguments(1800) == "30")
        #expect(arguments(1801) == "31")
        #expect(arguments(60) == "1")
    }

    @Test func theDistanceHasTwoDecimals() {
        let arguments = { (km: Double) in
            GarminPush.addArguments(walk: line(to: 1900, distanceKm: km), kcal: 250, timeZone: zone)[11]
        }
        #expect(arguments(0.5) == "0.50")
        #expect(arguments(0.0) == "0.00")
        #expect(arguments(12.34) == "12.34")
    }
}

@Suite struct GarminCaloriesTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("sessions"), withIntermediateDirectories: true
        )
        return folder
    }

    @Test func theLineHasTheCalories() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(GarminPush.kcal(walk: line(to: 600, kcal: 250), body: body, logFolder: folder) == 250)
    }

    @Test func withoutCaloriesOnTheLineTheSamplesFileGivesThem() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let walk = line(to: 600)
        let samples = (0...600).map { second -> String in
            let status = Status(
                beltState: 1, speedKmh: 4.0, mode: Mode.manual, seconds: second, distanceKm: 0, steps: 0
            )
            return Event.sample(at: at(second), status: status, frame: "").json(Timestamps(timeZone: zone)).text
        }
        try (samples.joined(separator: "\n") + "\n")
            .write(to: folder.appendingPathComponent(walk.samplesFile!), atomically: true, encoding: .utf8)
        #expect(GarminPush.kcal(walk: walk, body: body, logFolder: folder) == 40)
    }

    @Test func theCaloriesAreAtLeastOne() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(GarminPush.kcal(walk: line(to: 600), body: body, logFolder: folder) == 1)
        #expect(GarminPush.kcal(walk: line(to: 600, kcal: 0), body: body, logFolder: folder) == 1)
    }
}
