import Foundation

/// A point in time in whole milliseconds. An integer, so that a value read back
/// from a log file equals the value that was written.
public struct Instant: Equatable, Comparable, Hashable, Sendable {
    public let milliseconds: Int

    public init(milliseconds: Int) {
        self.milliseconds = milliseconds
    }

    public init(_ date: Date) {
        milliseconds = Int((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    public var date: Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    public var wholeSecond: Instant {
        Instant(milliseconds: milliseconds - millisecondOfSecond)
    }

    var millisecondOfSecond: Int {
        (milliseconds % 1000 + 1000) % 1000
    }

    public func adding(seconds: Int) -> Instant {
        Instant(milliseconds: milliseconds + seconds * 1000)
    }

    public func seconds(since earlier: Instant) -> Double {
        Double(milliseconds - earlier.milliseconds) / 1000
    }

    public static func < (left: Instant, right: Instant) -> Bool {
        left.milliseconds < right.milliseconds
    }
}

/// Writes and reads the ISO 8601 form used in the log files, such as
/// `2026-11-30T10:00:01.000+01:00`.
struct Timestamps {
    let timeZone: TimeZone

    func text(_ instant: Instant, withMilliseconds: Bool = false) -> String {
        let (parts, offset) = fields(instant)
        let fraction = withMilliseconds ? String(format: ".%03d", instant.millisecondOfSecond) : ""
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d", parts[0], parts[1], parts[2], parts[3], parts[4], parts[5])
            + fraction
            + (offset < 0 ? "-" : "+")
            + String(format: "%02d:%02d", abs(offset) / 3600, abs(offset) % 3600 / 60)
    }

    func fileName(_ instant: Instant) -> String {
        let (parts, _) = fields(instant)
        return String(format: "%04d%02d%02d-%02d%02d%02d", parts[0], parts[1], parts[2], parts[3], parts[4], parts[5])
    }

    static func parse(_ text: String) -> Instant? {
        let bytes = Array(text.utf8)
        func number(_ start: Int, _ length: Int) -> Int? {
            guard start + length <= bytes.count else { return nil }
            return Int(String(decoding: bytes[start..<start + length], as: UTF8.self))
        }
        guard let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2)
        else { return nil }
        var index = 19
        var millisecond = 0
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            guard let fraction = number(20, 3) else { return nil }
            millisecond = fraction
            index = 23
        }
        guard index < bytes.count, let offsetHours = number(index + 1, 2), let offsetMinutes = number(index + 4, 2)
        else { return nil }
        let sign = bytes[index] == UInt8(ascii: "-") ? -1 : 1
        guard let zone = TimeZone(secondsFromGMT: sign * (offsetHours * 3600 + offsetMinutes * 60)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let date = calendar.date(from: parts) else { return nil }
        return Instant(milliseconds: Int(date.timeIntervalSince1970) * 1000 + millisecond)
    }

    private func fields(_ instant: Instant) -> ([Int], Int) {
        let date = Date(timeIntervalSince1970: Double(instant.wholeSecond.milliseconds / 1000))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let values = [parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second].map { $0 ?? 0 }
        return (values, timeZone.secondsFromGMT(for: date))
    }
}
