import Foundation

/// The text of a body field in Settings, and the value the app stores for it.
public struct BodyInput: Sendable {
    public static let heightCm = BodyInput(range: 100...250, perStoredUnit: 100)
    public static let weightKg = BodyInput(range: 30...300, perStoredUnit: 1)

    /// In the unit the user types.
    public let range: ClosedRange<Double>
    /// Typed units per stored unit.
    public let perStoredUnit: Double

    /// Accepts a comma or a point as the decimal separator.
    public func stored(_ text: String) -> Double? {
        let typed = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        guard let typed, range.contains(typed) else { return nil }
        return typed / perStoredUnit
    }

    /// One decimal at most, a point as the separator, and no grouping.
    public func text(_ stored: Double) -> String {
        let tenths = (stored * perStoredUnit * 10).rounded()
        return tenths.truncatingRemainder(dividingBy: 10) == 0 ? String(Int(tenths / 10)) : String(tenths / 10)
    }

    public func holds(_ stored: Double) -> Bool {
        let typed = stored * perStoredUnit
        return typed >= range.lowerBound - 1e-9 && typed <= range.upperBound + 1e-9
    }
}
