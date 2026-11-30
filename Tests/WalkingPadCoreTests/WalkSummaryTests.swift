import Testing
@testable import WalkingPadCore

// 2026-11-30T10:00:00+01:00
private let start = Instant(milliseconds: 1_796_029_200_000)

private func at(_ second: Int) -> Instant {
    Instant(milliseconds: start.milliseconds + second * 1000 + 250)
}

private func whole(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func sample(_ second: Int, _ kmh: Double) -> Event {
    let status = Status(beltState: 1, speedKmh: kmh, mode: Mode.manual, seconds: second, distanceKm: 0, steps: 0)
    return .sample(at: at(second), status: status, frame: "")
}

private func samples(_ seconds: ClosedRange<Int>, _ kmh: Double) -> [Event] {
    seconds.map { sample($0, kmh) }
}

@Suite struct WalkSummaryTests {
    @Test func aWalkWithARampAPauseAndAnIdleEnd() {
        let events: [Event] =
            [.command(at: at(0), name: "speed", kmh: 2.0)]
            + samples(1...10, 2.0)
            + [sample(11, 2.5), sample(12, 3.0), .command(at: at(12), name: "nudge", kmh: 3.5)]
            + samples(13...19, 3.5)
            + [.link(at: at(20), lost: true), .link(at: at(25), lost: false)]
            + samples(25...40, 3.5)
            + [.command(at: at(40), name: "stop", kmh: 0), sample(41, 1.5), sample(42, 0.0), sample(100, 0.0), sample(104, 0.8)]
            + samples(105...130, 3.0)
            + [sample(131, 0.0), sample(200, 0.0)]
        let summary = WalkSummary(events: events)
        #expect(summary.maxKmh == 3.5)
        #expect(summary.segments == [
            Segment(from: whole(1), to: whole(11), kmh: 2.0),
            Segment(from: whole(13), to: whole(41), kmh: 3.5),
            Segment(from: whole(105), to: whole(131), kmh: 3.0),
        ])
        #expect(summary.pauses == [Span(from: whole(42), to: whole(104))])
        #expect(summary.pauses.map(\.seconds) == [62])
        #expect(summary.commands == [
            CommandRecord(at: whole(0), name: "speed", kmh: 2.0),
            CommandRecord(at: whole(12), name: "nudge", kmh: 3.5),
            CommandRecord(at: whole(40), name: "stop", kmh: 0),
        ])
        #expect(summary.linkGaps == [Span(from: whole(20), to: whole(25))])
    }

    @Test func aWalkWithoutEventsHasAnEmptySummary() {
        let summary = WalkSummary(events: [])
        #expect(summary.maxKmh == 0.0)
        #expect(summary.segments == [])
        #expect(summary.pauses == [])
        #expect(summary.commands == [])
        #expect(summary.linkGaps == [])
        #expect(WalkSummary(events: samples(1...10, 2.0)).maxKmh == 2.0)
    }

    @Test func aLostLinkThatNeverCameBackIsNotAGap() {
        let summary = WalkSummary(events: samples(1...10, 2.0) + [.link(at: at(11), lost: true)])
        #expect(summary.linkGaps == [])
        #expect(summary.segments == [Segment(from: whole(1), to: whole(10), kmh: 2.0)])
    }
}
