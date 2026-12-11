import Foundation
import Testing
@testable import WalkbarCore

private let zone = TimeZone(secondsFromGMT: 3600)!
// 2026-11-30T10:00:00+01:00
private let start = Instant(milliseconds: 1_796_029_200_000)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func date(_ second: Int) -> Date {
    Date(timeIntervalSince1970: Double(at(second).milliseconds) / 1000)
}

private func text(_ second: Int) -> String {
    Timestamps(timeZone: zone).text(at(second))
}

/// A log line of a walk that starts `from` seconds after 10:00 and ends `to` seconds after it.
private func line(
    from: Int, to: Int, distanceKm: Double = 2.0, maxKmh: Double = 4.5, pauses: [Int] = [],
    garmin: GarminRecord? = nil, endedByStop: Bool = false
) -> WalkLine {
    var fields: [(String, JSON)] = [
        ("started_at", .string(text(from))),
        ("ended_at", .string(text(to))),
        ("seconds", .int(to - from)),
        ("distance_km", .double(distanceKm)),
        ("steps", .int(3120)),
        ("max_kmh", .double(maxKmh)),
        ("pauses", .array(pauses.map { .object([("seconds", .int($0))]) })),
    ]
    if endedByStop {
        let end: [(String, JSON)] = [("at", .string(text(to))), ("command", .string("end")), ("kmh", .double(0))]
        fields.append(("commands", .array([.object(end)])))
    }
    if let garmin { fields.append(("garmin", garmin.json)) }
    return WalkLine(line: JSON.object(fields).text)!
}

private func sample(_ second: Int, _ kmh: Double) -> Event {
    let status = Status(beltState: 1, speedKmh: kmh, mode: Mode.manual, seconds: second, distanceKm: 0, steps: 0)
    return .sample(at: at(second), status: status, frame: "")
}

@Suite struct WalkHistoryListTests {
    private let first = line(from: 0, to: 1800)
    private let second = line(from: 4000, to: 5800)

    @Test func theNewestWalkIsFirst() {
        let walks = WalkHistory.walks(lines: [first, second], current: nil, now: at(20_000))
        #expect(walks.map(\.line) == [second, first])
        #expect(walks.map(\.isCurrent) == [false, false])
    }

    @Test func theLastWalkIsCurrentUntilTheBeltHasNotMovedForTenMinutes() {
        let before = WalkHistory.walks(lines: [first, second], current: nil, now: at(5800 + 599))
        #expect(before.map(\.isCurrent) == [true, false])
        let after = WalkHistory.walks(lines: [first, second], current: nil, now: at(5800 + 600))
        #expect(after.map(\.isCurrent) == [false, false])
    }

    @Test func aWalkEndedWithStopIsNotCurrent() {
        let stopped = line(from: 0, to: 1800, endedByStop: true)
        #expect(WalkHistory.walks(lines: [stopped], current: nil, now: at(1801)).map(\.isCurrent) == [false])
    }

    @Test func theCurrentWalkReplacesItsOlderLine() {
        let live = line(from: 4000, to: 5825)
        let walks = WalkHistory.walks(lines: [first, second], current: live, now: at(5826))
        #expect(walks.map(\.line) == [live, first])
        #expect(walks.map(\.isCurrent) == [true, false])
    }

    @Test func aLineWithAllOfTheCurrentWalkStays() {
        let logged = line(from: 4000, to: 5800, maxKmh: 4.5)
        let recalculated = line(from: 4000, to: 5800, maxKmh: 0)
        #expect(WalkHistory.walks(lines: [logged], current: recalculated, now: at(20_000)).map(\.line) == [logged])
    }

    @Test func aCurrentWalkShowsBeforeItsFirstLineInTheLog() {
        let live = line(from: 1900, to: 1920)
        let walks = WalkHistory.walks(lines: [first], current: live, now: at(1921))
        #expect(walks.map(\.line) == [live, first])
        #expect(walks.map(\.isCurrent) == [true, false])
    }

    @Test func aFinishedWalkThatTheLogDoesNotHaveIsNotShown() {
        let short = line(from: 1900, to: 1920, endedByStop: true)
        #expect(WalkHistory.walks(lines: [first], current: short, now: at(5000)).map(\.line) == [first])
    }
}

@Suite struct WalkDetailTests {
    @Test func theAverageSpeedIsDistanceOverBeltTime() {
        #expect(abs(line(from: 0, to: 1800, distanceKm: 2.01).averageKmh - 4.02) < 0.001)
    }

    @Test func theTopSpeedAndThePausesComeFromTheLine() {
        let walk = line(from: 0, to: 1800, maxKmh: 5.5, pauses: [62, 120])
        #expect(walk.maxKmh == 5.5)
        #expect(walk.pausesText == "2 (3:02)")
        #expect(line(from: 0, to: 1800).pausesText == "None")
    }

    @Test func aPushedWalkLinksToItsGarminActivity() {
        let pushed = line(from: 0, to: 1800, garmin: GarminRecord(activityId: 1_234_567_890, seconds: 1800))
        #expect(pushed.garmin?.url.absoluteString == "https://connect.garmin.com/app/activity/1234567890")
    }
}

@Suite struct SpeedPointTests {
    @Test func thePointsAreTheSpeedChangesAndTheEnd() {
        let events = [
            sample(60, 2.0), sample(61, 2.0), .command(at: at(119), name: "speed", kmh: 4.0),
            sample(120, 4.0), sample(180, 4.0),
        ]
        #expect(WalkHistory.speedPoints(events: events, from: at(0), to: at(180)) == [
            SpeedPoint(minutes: 1, kmh: 2.0), SpeedPoint(minutes: 2, kmh: 4.0), SpeedPoint(minutes: 3, kmh: 4.0),
        ])
    }

    @Test func aPauseIsAtZeroAndTheIdleTimeAfterTheWalkIsLeftOut() {
        let events = [sample(0, 3.0), sample(60, 0.0), sample(120, 3.0), sample(180, 0.0), sample(600, 0.0)]
        #expect(WalkHistory.speedPoints(events: events, from: at(0), to: at(180)) == [
            SpeedPoint(minutes: 0, kmh: 3.0), SpeedPoint(minutes: 1, kmh: 0.0),
            SpeedPoint(minutes: 2, kmh: 3.0), SpeedPoint(minutes: 3, kmh: 3.0),
        ])
    }

    @Test func aWalkWithNoSamplesHasNoPoints() {
        #expect(WalkHistory.speedPoints(events: [], from: at(0), to: at(180)) == [])
        #expect(WalkHistory.speedPoints(events: [sample(0, 3.0)], from: at(0), to: at(60)).count == 2)
    }
}

@Suite struct CurrentWalkTests {
    private func record(_ recorder: WalkRecorder, _ seconds: ClosedRange<Int>) {
        for second in seconds {
            let status = Status(
                beltState: 1, speedKmh: 3.0, mode: Mode.manual, seconds: second,
                distanceKm: Double(second / 10) / 100, steps: second * 2
            )
            recorder.record(status, frame: [0xF8, 0xA2], at: date(second))
        }
    }

    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appendingPathComponent("walks.jsonl"))
    }

    @Test func theRecorderGivesTheWalkBeforeTheLogHasIt() throws {
        try withFolder { path in
            let recorder = WalkRecorder(path: path, timeZone: zone)
            #expect(recorder.currentWalk == nil)
            record(recorder, 1...40)
            let walk = try #require(recorder.currentWalk)
            #expect(walk.startedAt == at(0))
            #expect(walk.seconds == 40)
            #expect(walk.distanceKm == 0.04)
            #expect(walk.steps == 80)
            #expect(walk.maxKmh == 3.0)
            #expect(WalkLine.read(path) == [])
            #expect(WalkHistory.speedPoints(events: recorder.events, from: walk.startedAt, to: walk.endedAt).last
                == SpeedPoint(minutes: 40.0 / 60, kmh: 3.0))
        }
    }

    @Test func theCurrentWalkIsAheadOfItsLineInTheLog() throws {
        try withFolder { path in
            let recorder = WalkRecorder(path: path, timeZone: zone)
            record(recorder, 1...75)
            #expect(WalkLine.read(path).map(\.seconds) == [60])
            #expect(recorder.currentWalk?.seconds == 75)
            recorder.flush()
            #expect(WalkLine.read(path) == [recorder.currentWalk])
        }
    }
}
