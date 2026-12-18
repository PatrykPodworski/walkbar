import Foundation
import Testing
@testable import WalkbarCore

// The folders in `Golden` hold the files that the Python version of the walk log
// wrote for these scenarios. Both versions must write the same bytes.

private let zone = TimeZone(secondsFromGMT: 3600)!
// 2026-11-30T10:00:00+01:00
private let start = Date(timeIntervalSince1970: 1_796_029_200)
private let frame: [UInt8] = [0xF8, 0xA2]

private func at(_ second: Int) -> Date {
    start.addingTimeInterval(Double(second))
}

private func status(_ second: Int, stepsPerSecond: Int = 2) -> Status {
    Status(
        beltState: 1, speedKmh: 3.0, mode: Mode.manual, seconds: second,
        distanceKm: Double(second / 10) / 100, steps: second * stepsPerSecond
    )
}

private func walk(_ recorder: WalkRecorder, _ seconds: ClosedRange<Int>, offset: Int = 0, stepsPerSecond: Int = 2) {
    for second in seconds {
        recorder.record(status(second, stepsPerSecond: stepsPerSecond), frame: frame, at: at(offset + second))
    }
}

private func idle(_ recorder: WalkRecorder, counters second: Int, _ clock: ClosedRange<Int>) {
    for clockSecond in clock {
        recorder.record(status(second), frame: frame, at: at(clockSecond))
    }
}

private func files(in folder: URL) -> [String: [String]] {
    var result: [String: [String]] = [:]
    let base = folder.standardizedFileURL.path + "/"
    for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) ?? .init()
    where url.pathExtension == "jsonl" {
        let name = String(url.standardizedFileURL.path.dropFirst(base.count))
        result[name] = (try? String(contentsOf: url, encoding: .utf8))?.split(separator: "\n").map(String.init)
    }
    return result
}

private func expectGolden(_ name: String, _ scenario: (URL) -> Void, location: SourceLocation = #_sourceLocation) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    scenario(folder.appendingPathComponent("walks.jsonl"))
    let golden = try #require(Bundle.module.resourceURL).appendingPathComponent("Golden/\(name)")
    let expected = files(in: golden)
    let actual = files(in: folder)
    #expect(actual.keys.sorted() == expected.keys.sorted(), sourceLocation: location)
    for (file, expectedLines) in expected {
        let actualLines = actual[file] ?? []
        #expect(actualLines.count == expectedLines.count, "\(file)", sourceLocation: location)
        if let line = zip(actualLines, expectedLines).enumerated().first(where: { $0.element.0 != $0.element.1 }) {
            #expect(line.element.0 == line.element.1, "\(file) line \(line.offset + 1)", sourceLocation: location)
        }
    }
}

private func savedSeconds(_ path: URL) -> [Int] {
    let text = (try? String(contentsOf: path, encoding: .utf8)) ?? ""
    return text.split(separator: "\n").compactMap { JSON.parse(String($0))?["seconds"] as? Int }
}

private func recorder(_ path: URL) -> WalkRecorder {
    WalkRecorder(path: path, timeZone: zone)
}

@Suite struct WalkRecorderTests {
    @Test func aWalkIsLoggedOnlyAfterOneMinute() throws {
        try expectGolden("one_minute") { path in
            let recorder = recorder(path)
            walk(recorder, 1...59)
            recorder.flush()
            #expect(savedSeconds(path) == [])
            walk(recorder, 60...60)
        }
    }

    @Test func theLineOfARunningWalkIsRewrittenEveryThirtySeconds() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("walks.jsonl")
        let recorder = recorder(path)
        walk(recorder, 1...89)
        #expect(savedSeconds(path) == [60])
        walk(recorder, 90...90)
        #expect(savedSeconds(path) == [90])
    }

    @Test func aStoppedBeltSavesTheLastSecondsAtOnce() throws {
        try expectGolden("stopped_belt") { path in
            let recorder = recorder(path)
            walk(recorder, 1...75)
            idle(recorder, counters: 75, 76...76)
        }
    }

    @Test func countersThatResetToZeroSaveTheWalkAndTheNextWalkGetsANewLine() throws {
        try expectGolden("reset_to_zero") { path in
            let recorder = recorder(path)
            walk(recorder, 1...75)
            recorder.record(status(0), frame: frame, at: at(80))
            #expect(savedSeconds(path) == [75])
            walk(recorder, 1...61, offset: 100)
            recorder.flush()
        }
    }

    @Test func countersThatDropWithoutAZeroStartANewLine() throws {
        try expectGolden("drop_without_zero") { path in
            let recorder = recorder(path)
            walk(recorder, 1...75)
            walk(recorder, 3...61, offset: 100)
            recorder.flush()
        }
    }

    @Test func aWrongStepCountInOneSampleDoesNotStartANewLine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("walks.jsonl")
        let recorder = recorder(path)
        walk(recorder, 1...75)
        recorder.record(status(75, stepsPerSecond: 4), frame: frame, at: at(80))
        walk(recorder, 75...120, offset: 6)
        recorder.flush()
        let lines = WalkLine.read(path)
        #expect(lines.map(\.startedAt) == [Instant(at(0))])
        #expect(lines.map(\.seconds) == [120])
        #expect(lines.map(\.steps) == [240])
    }

    @Test func aWrongStepCountBeforeALostLinkDoesNotStartANewLine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("walks.jsonl")
        let first = recorder(path)
        walk(first, 1...75)
        first.record(status(75, stepsPerSecond: 4), frame: frame, at: at(76))
        first.linkLost(at: at(77))
        let restarted = recorder(path)
        walk(restarted, 80...120, offset: 10)
        restarted.flush()
        let lines = WalkLine.read(path)
        #expect(lines.map(\.startedAt) == [Instant(at(0))])
        #expect(lines.map(\.seconds) == [120])
        #expect(lines.map(\.steps) == [240])
    }

    @Test func aPauseLongerThanTheWalkStaysOnOneLine() throws {
        try expectGolden("long_pause") { path in
            let recorder = recorder(path)
            walk(recorder, 1...70)
            idle(recorder, counters: 70, 71...399)
            walk(recorder, 71...100, offset: 330)
            recorder.flush()
        }
    }

    @Test func aRestartWhileThePadStillShowsTheOldCountersAddsNothing() throws {
        try expectGolden("restart_idle") { path in
            let first = recorder(path)
            walk(first, 1...75)
            first.linkLost(at: at(76))
            let restarted = recorder(path)
            idle(restarted, counters: 75, 7200...7200)
            restarted.flush()
        }
    }

    @Test func aRestartDuringAWalkContinuesTheSameLineWithItsHistory() throws {
        try expectGolden("restart_history") { path in
            let first = recorder(path)
            walk(first, 1...75)
            first.linkLost(at: at(76))
            let restarted = recorder(path)
            walk(restarted, 90...120)
            restarted.flush()
        }
    }

    @Test func aRestartDuringALaterLongerWalkAddsANewLine() throws {
        try expectGolden("restart_later_walk") { path in
            let first = recorder(path)
            walk(first, 1...75)
            first.linkLost(at: at(76))
            walk(recorder(path), 200...230, offset: 5000)
        }
    }

    @Test func aLostLinkSavesTheWalkAndANewLinkContinuesIt() throws {
        try expectGolden("lost_link") { path in
            let recorder = recorder(path)
            walk(recorder, 1...75)
            recorder.linkLost(at: at(76))
            #expect(savedSeconds(path) == [75])
            walk(recorder, 80...95)
            recorder.linkLost(at: at(96))
        }
    }

    @Test func theSamplesFileHoldsEachChangedSampleOnce() throws {
        try expectGolden("samples_dedupe") { path in
            let recorder = recorder(path)
            walk(recorder, 1...75)
            idle(recorder, counters: 75, 76...79)
        }
    }

    @Test func aCommandShortlyBeforeTheWalkBelongsToItAndAnOldOneDoesNot() throws {
        try expectGolden("commands") { path in
            let recorder = recorder(path)
            recorder.command(at: at(-100), name: "stop", kmh: 0)
            recorder.command(at: at(-4), name: "speed", kmh: 3.0)
            walk(recorder, 1...30)
            recorder.command(at: at(30), name: "nudge", kmh: 3.5)
            walk(recorder, 31...60)
        }
    }

    @Test func theDeviceInformationIsPartOfTheLine() throws {
        try expectGolden("device") { path in
            let recorder = recorder(path)
            recorder.setDevice([("manufacturer", "Wi-linktech"), ("model", "WLT6200")])
            walk(recorder, 1...60)
        }
    }

    @Test func aWalkWithoutStepsHasNoStrideLength() throws {
        try expectGolden("zero_steps") { path in
            walk(recorder(path), 1...60, stepsPerSecond: 0)
        }
    }

    @Test func theLineHasTheCaloriesAfterTheStrideOnlyWithBodyMetrics() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("walks.jsonl")
        let recorder = recorder(path)
        walk(recorder, 1...60)
        #expect(try String(contentsOf: path, encoding: .utf8).contains(#""stride_m": 0.5, "max_kmh": 3.0"#))
        recorder.body = BodyMetrics(heightM: 1.75, weightKg: 70)
        walk(recorder, 61...90)
        #expect(try String(contentsOf: path, encoding: .utf8).contains(#""stride_m": 0.5, "kcal": 5, "max_kmh": 3.0"#))
    }

    @Test func theCurrentCaloriesNeedBodyMetricsAndAWalk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(folder.appendingPathComponent("walks.jsonl"))
        recorder.body = BodyMetrics(heightM: 1.75, weightKg: 70)
        #expect(recorder.currentKcal() == nil)
        walk(recorder, 1...60)
        let kcal = try #require(recorder.currentKcal())
        #expect(abs(kcal - 3.4017) <= 0.0001)
        recorder.body = nil
        #expect(recorder.currentKcal() == nil)
        recorder.body = BodyMetrics(heightM: 1.75, weightKg: 70)
        recorder.record(status(0), frame: frame, at: at(70))
        #expect(recorder.currentKcal() == nil)
    }
}

@Suite struct GarminKeyTests {
    private let record = GarminRecord(activityId: 1001, seconds: 75)
    private let suffix = #", "garmin": {"activity_id": 1001, "seconds": 75}}"#

    private func lines(_ path: URL) throws -> [String] {
        try String(contentsOf: path, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    /// Three walks of 75 seconds, which start at 10:00:00, 10:01:40 and 10:03:20.
    private func threeWalks(_ path: URL) -> WalkRecorder {
        let recorder = recorder(path)
        for offset in [0, 100, 200] {
            walk(recorder, 1...75, offset: offset)
            recorder.record(status(0), frame: frame, at: at(offset + 80))
        }
        return recorder
    }

    private func temporaryLog() -> (folder: URL, path: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        return (folder, folder.appendingPathComponent("walks.jsonl"))
    }

    @Test func markPushedSetsAndRemovesTheKeyOfAMiddleLine() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = threeWalks(path)
        let before = try lines(path)
        try recorder.markPushed(startedAt: Instant(at(100)), garmin: record)
        let after = try lines(path)
        #expect(after[0] == before[0])
        #expect(after[1] == before[1].dropLast() + suffix)
        #expect(after[2] == before[2])
        try recorder.markPushed(startedAt: Instant(at(100)), garmin: nil)
        #expect(try lines(path) == before)
    }

    @Test func markPushedSetsAndRemovesTheKeyOfTheLastLine() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = threeWalks(path)
        let before = try lines(path)
        try recorder.markPushed(startedAt: Instant(at(200)), garmin: record)
        #expect(try lines(path) == before.dropLast() + [before[2].dropLast() + suffix])
        try recorder.markPushed(startedAt: Instant(at(200)), garmin: GarminRecord(activityId: 1002, seconds: 75))
        #expect(try lines(path)[2] == before[2].dropLast() + #", "garmin": {"activity_id": 1002, "seconds": 75}}"#)
        try recorder.markPushed(startedAt: Instant(at(200)), garmin: nil)
        #expect(try lines(path) == before)
    }

    @Test func markPushedAddsTheCaloriesToALineWithoutThem() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = threeWalks(path)
        try recorder.markPushed(startedAt: Instant(at(0)), garmin: record, kcal: 5)
        #expect(try lines(path)[0].contains(#""stride_m": 0.47, "kcal": 5, "max_kmh": 3.0"#))
        #expect(try lines(path)[0].hasSuffix(suffix))
        try recorder.markPushed(startedAt: Instant(at(0)), garmin: record, kcal: 7)
        #expect(try lines(path)[0].contains(#""stride_m": 0.47, "kcal": 5, "max_kmh": 3.0"#))
    }

    @Test func aLaterFlushOfTheCurrentWalkKeepsTheKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        walk(recorder, 1...75)
        try recorder.markPushed(startedAt: Instant(at(0)), garmin: record)
        walk(recorder, 76...110)
        recorder.flush()
        let line = try #require(try lines(path).last)
        #expect(line.contains(#""seconds": 110"#))
        #expect(line.hasSuffix(suffix))
    }

    @Test func aRestartedRecorderKeepsTheKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = recorder(path)
        walk(first, 1...75)
        first.linkLost(at: at(76))
        try first.markPushed(startedAt: Instant(at(0)), garmin: record)
        let restarted = recorder(path)
        walk(restarted, 90...120)
        restarted.flush()
        let lines = try lines(path)
        #expect(lines.count == 1)
        #expect(lines[0].contains(#""seconds": 120"#))
        #expect(lines[0].hasSuffix(suffix))
    }

    @Test func aNewWalkHasNoKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        walk(recorder, 1...75)
        try recorder.markPushed(startedAt: Instant(at(0)), garmin: record)
        recorder.record(status(0), frame: frame, at: at(80))
        walk(recorder, 1...61, offset: 100)
        recorder.flush()
        let lines = try lines(path)
        #expect(lines.count == 2)
        #expect(lines[0].hasSuffix(suffix))
        #expect(!lines[1].contains("garmin"))
        #expect(lines[1].contains(#""seconds": 61"#))
    }

    @Test func theLineReadsBackWithItsKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = threeWalks(path)
        try recorder.markPushed(startedAt: Instant(at(100)), garmin: record)
        let read = WalkLine.read(path)
        #expect(read.map(\.garmin) == [nil, record, nil])
        #expect(read.map(\.startedAt) == [Instant(at(0)), Instant(at(100)), Instant(at(200))])
        #expect(read[1].samplesFile == "sessions/20261130-100140.jsonl")
        #expect(read[1].events(logFolder: folder).count == 75)
    }
}

@Suite struct EndedByStopTests {
    private func line(endedAt: Int, commands: [(second: Int, name: String)]?) -> WalkLine? {
        let timestamps = Timestamps(timeZone: zone)
        var fields: [(String, JSON)] = [
            ("started_at", .string(timestamps.text(Instant(at(0))))),
            ("ended_at", .string(timestamps.text(Instant(at(endedAt))))),
            ("seconds", .int(endedAt)),
            ("distance_km", .double(0.5)),
            ("steps", .int(600)),
        ]
        if let commands {
            fields.append(("commands", .array(commands.map {
                .object([
                    ("at", .string(timestamps.text(Instant(at($0.second))))),
                    ("command", .string($0.name)), ("kmh", .double(0)),
                ])
            })))
        }
        return WalkLine(line: JSON.object(fields).text)
    }

    @Test func anEndAtOrAfterTheWalksEndMeansItEndedWithStop() {
        #expect(line(endedAt: 600, commands: [(598, "stop"), (600, "end")])?.endedByStop == true)
        #expect(line(endedAt: 600, commands: [(598, "stop"), (605, "end")])?.endedByStop == true)
    }

    @Test func anEndBeforeTheWalksEndDoesNotCount() {
        #expect(line(endedAt: 600, commands: [(300, "end"), (310, "start")])?.endedByStop == false)
        #expect(line(endedAt: 600, commands: [(605, "stop")])?.endedByStop == false)
    }

    @Test func aLineWithoutCommandsDidNotEndWithStop() {
        #expect(line(endedAt: 600, commands: nil)?.endedByStop == false)
        #expect(line(endedAt: 600, commands: [])?.endedByStop == false)
    }

    @Test func theEndCommandAndTheStandbySampleReachTheLine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("walks.jsonl")
        let recorder = recorder(path)
        walk(recorder, 1...75)
        idle(recorder, counters: 75, 76...79)
        recorder.command(at: at(80), name: "end", kmh: 0)
        let standby = Status(
            beltState: 4, speedKmh: 0, mode: Mode.standby, seconds: 75, distanceKm: 0.07, steps: 150
        )
        recorder.record(standby, frame: frame, at: at(81))
        let read = WalkLine.read(path)
        #expect(read.map(\.endedByStop) == [true])
    }
}

@Suite struct WorkoutKeyTests {
    private let running = WorkoutRecord(
        name: "Hill intervals", file: "hill-intervals.json", stagesDone: 1, stages: 3, ended: .endedEarly
    )
    private let completed = WorkoutRecord(
        name: "Hill intervals", file: "hill-intervals.json", stagesDone: 3, stages: 3, ended: .completed
    )
    private let runningKey = #""samples_file": "sessions/20261130-100000.jsonl", "workout": {"name": "Hill intervals", "file": "hill-intervals.json", "stages_done": 1, "stages": 3, "ended": "ended_early"}"#

    private func lines(_ path: URL) throws -> [String] {
        try String(contentsOf: path, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    private func temporaryLog() -> (folder: URL, path: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        return (folder, folder.appendingPathComponent("walks.jsonl"))
    }

    @Test func theKeyFollowsTheSamplesFileAndTheGarminKeyStaysLast() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        walk(recorder, 1...10)
        recorder.workout = running
        walk(recorder, 11...75)
        #expect(try lines(path)[0].hasSuffix(runningKey + "}"))
        try recorder.markPushed(startedAt: Instant(at(0)), garmin: GarminRecord(activityId: 1001, seconds: 75))
        #expect(try lines(path)[0].hasSuffix(runningKey + #", "garmin": {"activity_id": 1001, "seconds": 75}}"#))
        walk(recorder, 76...110)
        recorder.flush()
        let line = try lines(path)[0]
        #expect(line.contains(#""seconds": 110"#))
        #expect(line.hasSuffix(runningKey + #", "garmin": {"activity_id": 1001, "seconds": 75}}"#))
    }

    @Test func aChangedKeyIsWrittenWhileTheBeltIsPaused() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        walk(recorder, 1...10)
        recorder.workout = running
        walk(recorder, 11...75)
        idle(recorder, counters: 75, 76...79)
        recorder.workout = completed
        recorder.flush()
        let line = try lines(path)[0]
        #expect(line.contains(#""stages_done": 3, "stages": 3, "ended": "completed"}"#))
        #expect(line.contains(#""seconds": 75"#))
    }

    @Test func aNewWalkHasNoKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        walk(recorder, 1...10)
        recorder.workout = running
        walk(recorder, 11...75)
        recorder.record(status(0), frame: frame, at: at(80))
        walk(recorder, 1...61, offset: 100)
        recorder.flush()
        let lines = try lines(path)
        #expect(lines.count == 2)
        #expect(lines[0].contains(#""workout": {"#))
        #expect(!lines[1].contains("workout"))
        #expect(recorder.workout == nil)
    }

    @Test func aRestartedRecorderKeepsTheKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = recorder(path)
        walk(first, 1...10)
        first.workout = running
        walk(first, 11...75)
        first.linkLost(at: at(76))
        let restarted = recorder(path)
        #expect(restarted.workout == running)
        walk(restarted, 90...120)
        restarted.flush()
        let lines = try lines(path)
        #expect(lines.count == 1)
        #expect(lines[0].contains(#""seconds": 120"#))
        #expect(lines[0].hasSuffix(runningKey + "}"))
        #expect(WalkLine.read(path).map(\.workout) == [running])
    }
}

/// The order of `Pad.received`: the recorder, then the run, then the key.
@Suite struct WorkoutKeySyncTests {
    private let hill = Workout(name: "Hill intervals", stages: [
        Stage(kmh: 3.0, length: .seconds(600)), Stage(kmh: 3.0, length: .seconds(300)),
    ])

    private func received(_ status: Status, second: Int, _ recorder: WalkRecorder, _ run: inout WorkoutRun) {
        recorder.record(status, frame: frame, at: at(second))
        _ = run.statusReceived(status, now: Instant(at(second)))
        recorder.update(workout: run)
    }

    private func belt(_ state: Int, seconds: Int, mode: Int = Mode.manual) -> Status {
        Status(
            beltState: state, speedKmh: state == 1 ? 3.0 : 0, mode: mode, seconds: seconds,
            distanceKm: Double(seconds / 10) / 100, steps: seconds * 2
        )
    }

    private func temporaryLog() -> (folder: URL, path: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        return (folder, folder.appendingPathComponent("walks.jsonl"))
    }

    private let key = #""workout": {"name": "Hill intervals", "file": "hill-intervals.json", "stages_done": 0, "stages": 2, "ended": "ended_early"}"#

    @Test func aStartFromZeroSecondsPutsTheKeyOnTheNewWalk() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        let new = belt(0, seconds: 0)
        recorder.record(new, frame: frame, at: at(0))
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: new)
        for second in 0...75 {
            received(belt(1, seconds: second), second: second + 1, recorder, &run)
        }
        received(belt(4, seconds: 75, mode: Mode.standby), second: 80, recorder, &run)
        #expect(run.ended == .endedEarly)
        let lines = WalkRecorder.lines(of: path)
        #expect(lines.count == 1)
        #expect(lines[0].contains(key))
    }

    @Test func aStartFromStandbyLeavesTheOldWalkWithoutTheKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        walk(recorder, 1...75)
        let standby = belt(4, seconds: 75, mode: Mode.standby)
        recorder.record(standby, frame: frame, at: at(80))
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: standby)
        for second in 0...70 {
            received(belt(1, seconds: second), second: second + 100, recorder, &run)
        }
        recorder.flush()
        let lines = WalkRecorder.lines(of: path)
        #expect(lines.count == 2)
        #expect(!lines[0].contains("workout"))
        #expect(lines[1].contains(key))
    }

    @Test func countersThatDropToANewWalkLeaveItWithoutTheKey() throws {
        let (folder, path) = temporaryLog()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = recorder(path)
        let new = belt(0, seconds: 0)
        recorder.record(new, frame: frame, at: at(0))
        var run = WorkoutRun(workout: hill, file: "hill-intervals.json", status: new)
        for second in 1...75 {
            received(belt(1, seconds: second), second: second, recorder, &run)
        }
        for second in 3...70 {
            received(belt(1, seconds: second), second: second + 100, recorder, &run)
        }
        recorder.flush()
        #expect(run.ended == .endedEarly)
        let lines = WalkRecorder.lines(of: path)
        #expect(lines.count == 2)
        #expect(lines[0].contains(key))
        #expect(!lines[1].contains("workout"))
    }
}
