import Foundation

/// The texts of a stage's fields in the workout editor, and their values.
public enum StageInput {
    /// `m:ss` or `h:mm:ss`. A bare whole number counts as minutes. Nil for no time at all.
    public static func seconds(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        let digits = parts.allSatisfy { part in !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber } }
        guard (1...3).contains(parts.count), digits, let first = Int(parts[0])
        else { return nil }
        if parts.count == 1 {
            return first > 0 ? first * 60 : nil
        }
        // Every part after the first has two digits below 60.
        var seconds = first
        for part in parts.dropFirst() {
            guard part.count == 2, let value = Int(part), value < 60 else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds > 0 ? seconds : nil
    }

    /// `m:ss` below an hour, `h:mm:ss` from an hour.
    public static func text(seconds: Int) -> String {
        let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// Accepts a comma or a point as the decimal separator.
    public static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    /// One decimal at least, two at most.
    public static func text(km: Double) -> String {
        let text = String(format: "%.2f", km)
        return text.hasSuffix("0") ? String(text.dropLast()) : text
    }

    public static func text(kmh: Double) -> String {
        String(format: "%.1f", kmh)
    }
}
