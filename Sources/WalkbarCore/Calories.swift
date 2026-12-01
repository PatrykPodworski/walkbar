public struct BodyMetrics: Equatable, Sendable {
    public let heightM: Double
    public let weightKg: Double

    public init(heightM: Double, weightKg: Double) {
        self.heightM = heightM
        self.weightKg = weightKg
    }
}

/// Estimates the gross energy of a walk with the height-weight-speed (HWS) equation
/// of Ludlow & Weyand 2016, J Appl Physiol 120(5):481.
public enum Calories {
    static let restingVO2 = 3.5
    static let kcalPerLitreO2 = 5.0

    /// Weighs the pad's belt seconds between two samples with the speed of the
    /// earlier one, so a stopped belt adds nothing and a link gap adds the belt
    /// time the pad counted during it.
    public static func kcal(events: [Event], body: BodyMetrics) -> Double {
        var total = 0.0
        var previous: Status?
        for case .sample(_, let status, _) in events {
            let seconds = max(0, status.seconds - (previous?.seconds ?? 0))
            total += Double(seconds) * kcalPerSecond(kmh: (previous ?? status).speedKmh, body: body)
            previous = status
        }
        return total
    }

    private static func kcalPerSecond(kmh: Double, body: BodyMetrics) -> Double {
        let metresPerSecond = kmh / 3.6
        let vo2 = restingVO2 + 3.85 + 5.97 * metresPerSecond * metresPerSecond / body.heightM
        return vo2 * body.weightKg / 1000 * kcalPerLitreO2 / 60
    }
}
