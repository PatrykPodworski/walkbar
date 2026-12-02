import Foundation
import Testing
@testable import WalkbarCore

private let zone = TimeZone(secondsFromGMT: 3600)!
// 2026-11-30T10:00:00+01:00
private let start = Instant(milliseconds: 1_796_029_200_000)

/// A log line of a walk that starts `from` seconds after 10:00.
private func walk(from: Int = 0, seconds: Int = 4339, distanceKm: Double = 5.77) -> WalkLine {
    let timestamps = Timestamps(timeZone: zone)
    let fields: [(String, JSON)] = [
        ("started_at", .string(timestamps.text(start.adding(seconds: from)))),
        ("ended_at", .string(timestamps.text(start.adding(seconds: from + seconds)))),
        ("seconds", .int(seconds)),
        ("distance_km", .double(distanceKm)),
        ("steps", .int(7480)),
    ]
    return WalkLine(line: JSON.object(fields).text)!
}

@Suite struct GarminNoticeTextTests {
    @Test func sendingShowsTheDistanceAndTheGarminMinutes() {
        let notice = GarminNotice.sending(walk())
        #expect(notice.title == "Sending walk to Garmin")
        #expect(notice.body == "5.77 km, 73 min")
    }

    @Test func receivedShowsTheDistanceAndTheGarminMinutes() {
        let notice = GarminNotice.received(walk())
        #expect(notice.title == "Garmin received the walk")
        #expect(notice.body == "5.77 km, 73 min")
    }

    @Test func failedShowsTheMessage() {
        let notice = GarminNotice.failed(message: "Not logged in")
        #expect(notice.title == "Garmin push failed")
        #expect(notice.body == "Not logged in")
    }

    @Test(arguments: [(1800, 30), (1801, 31)])
    func theMinutesAreTheBeltSecondsRoundedUp(seconds: Int, minutes: Int) {
        let line = walk(seconds: seconds)
        #expect(GarminPush.minutes(line) == minutes)
        #expect(GarminPush.addArguments(walk: line, kcal: 250, timeZone: zone)[9] == String(minutes))
        #expect(GarminNotice.sending(line).body == "5.77 km, \(minutes) min")
    }
}

@Suite struct GarminNoticesTests {
    @Test func aFirstAttemptAndItsSuccessAreNotified() {
        var notices = GarminNotices()
        #expect(notices.sending(walk()) == .sending(walk()))
        #expect(notices.received(walk()) == .received(walk()))
    }

    @Test func onlyTheFirstFailureOfAWalkIsNotified() {
        var notices = GarminNotices()
        #expect(notices.sending(walk()) == .sending(walk()))
        #expect(notices.failed(walk(), message: "Not logged in") == .failed(message: "Not logged in"))
        #expect(notices.sending(walk()) == nil)
        #expect(notices.failed(walk(), message: "Not logged in") == nil)
    }

    @Test func aSuccessAfterAFailureIsNotifiedAndTheWalkCountsAsNewAgain() {
        var notices = GarminNotices()
        _ = notices.failed(walk(), message: "Not logged in")
        #expect(notices.sending(walk()) == nil)
        #expect(notices.received(walk()) == .received(walk()))
        #expect(notices.sending(walk()) == .sending(walk()))
        #expect(notices.failed(walk(), message: "Timed out") == .failed(message: "Timed out"))
    }

    @Test func aFailureOfOneWalkDoesNotSilenceAnother() {
        var notices = GarminNotices()
        let other = walk(from: 7200, seconds: 1800, distanceKm: 2.4)
        _ = notices.failed(walk(), message: "Not logged in")
        #expect(notices.sending(other) == .sending(other))
        #expect(notices.failed(other, message: "Not logged in") == .failed(message: "Not logged in"))
    }
}
