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
