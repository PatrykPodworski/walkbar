public struct Span: Equatable, Sendable {
    public let from: Instant
    public let to: Instant

    public var seconds: Int { Int(to.seconds(since: from).rounded()) }
}

public struct Segment: Equatable, Sendable {
    public let from: Instant
    public let to: Instant
    public let kmh: Double

    public var seconds: Int { Span(from: from, to: to).seconds }
}

public struct CommandRecord: Equatable, Sendable {
    public let at: Instant
    public let name: String
    public let kmh: Double
}

/// The speed timeline of a walk, calculated from its events.
public struct WalkSummary: Equatable, Sendable {
    /// Shorter runs of one speed are steps of a ramp between two held speeds.
    static let minSegmentSeconds = 5.0

    public let maxKmh: Double
    public let segments: [Segment]
    public let pauses: [Span]
    public let commands: [CommandRecord]
    public let linkGaps: [Span]

    public init(events: [Event]) {
        var commands: [CommandRecord] = []
        var linkGaps: [Span] = []
        var lostAt: Instant?
        for event in events {
            switch event {
            case .sample:
                break
            case .command(let at, let name, let kmh):
                commands.append(CommandRecord(at: at.wholeSecond, name: name, kmh: kmh))
            case .link(let at, lost: true):
                lostAt = at.wholeSecond
            case .link(let at, lost: false):
                if let lost = lostAt {
                    linkGaps.append(Span(from: lost, to: at.wholeSecond))
                    lostAt = nil
                }
            }
        }
        let samples = WalkSummary.speeds(events)
        let runs = WalkSummary.speedRuns(samples)
        let moving = runs.indices.filter { runs[$0].kmh > 0 }
        maxKmh = samples.map(\.kmh).max() ?? 0.0
        segments = runs.filter { $0.kmh > 0 && $0.to.seconds(since: $0.from) >= WalkSummary.minSegmentSeconds }
        pauses = runs.indices
            .filter { index in
                guard let first = moving.first, let last = moving.last else { return false }
                return runs[index].kmh == 0 && first < index && index < last
            }
            .map { Span(from: runs[$0].from, to: runs[$0].to) }
        self.commands = commands
        self.linkGaps = linkGaps
    }

    static func speeds(_ events: [Event]) -> [(at: Instant, kmh: Double)] {
        events.compactMap { event in
            guard case .sample(let at, let status, _) = event else { return nil }
            return (at.wholeSecond, status.speedKmh)
        }
    }

    /// Groups samples into runs of one speed. A run ends where the next run starts.
    static func speedRuns(_ samples: [(at: Instant, kmh: Double)]) -> [Segment] {
        guard let last = samples.last else { return [] }
        let starts = samples.indices
            .filter { $0 == 0 || samples[$0].kmh != samples[$0 - 1].kmh }
            .map { samples[$0] }
        let ends = starts.dropFirst().map(\.at) + [last.at]
        return zip(starts, ends).map { Segment(from: $0.at, to: $1, kmh: $0.kmh) }
    }

    func json(_ timestamps: Timestamps) -> [(String, JSON)] {
        func span(_ from: Instant, _ to: Instant) -> [(String, JSON)] {
            [("from", .string(timestamps.text(from))), ("to", .string(timestamps.text(to)))]
        }
        return [
            ("max_kmh", .double(maxKmh)),
            ("segments", .array(segments.map {
                .object(span($0.from, $0.to) + [("kmh", .double($0.kmh)), ("seconds", .int($0.seconds))])
            })),
            ("pauses", .array(pauses.map { .object(span($0.from, $0.to) + [("seconds", .int($0.seconds))]) })),
            ("commands", .array(commands.map {
                .object([("at", .string(timestamps.text($0.at))), ("command", .string($0.name)), ("kmh", .double($0.kmh))])
            })),
            ("link_gaps", .array(linkGaps.map { .object(span($0.from, $0.to) + [("seconds", .int($0.seconds))]) })),
        ]
    }
}
