/// A notification about a running workout.
public enum WorkoutNotice: Equatable, Sendable {
    /// The start of a stage, from stage 2 on.
    case stage(number: Int, of: Int, stage: Stage)
    /// The workout ended after its last stage.
    case done(name: String)

    public var title: String {
        switch self {
        case .stage(let number, let count, let stage):
            "Stage \(number)/\(count): \(StageInput.text(kmh: stage.kmh ?? 0)) km/h for \(WorkoutNotice.length(stage.length))"
        case .done(let name):
            "Workout done: \(name)"
        }
    }

    private static func length(_ length: StageLength?) -> String {
        switch length {
        case .seconds(let seconds): seconds % 60 == 0 ? "\(seconds / 60) min" : StageInput.text(seconds: seconds)
        case .distanceKm(let km): "\(StageInput.text(km: km)) km"
        case nil: ""
        }
    }
}
