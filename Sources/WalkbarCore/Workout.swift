import Foundation

/// How long a stage lasts: belt seconds or kilometres.
public enum StageLength: Equatable, Sendable {
    case seconds(Int)
    case distanceKm(Double)
}

/// One part of a workout. A value read from a file can break the checks: `kmh` is nil when it is
/// missing or not a number, and `length` is nil when the file sets both lengths or neither.
public struct Stage: Equatable, Sendable {
    public var kmh: Double?
    public var length: StageLength?

    public init(kmh: Double?, length: StageLength?) {
        self.kmh = kmh
        self.length = length
    }

    /// A distance stage takes its time from its speed. Zero for a stage that cannot say.
    public var plannedSeconds: Double {
        switch length {
        case .seconds(let seconds):
            return Double(max(0, seconds))
        case .distanceKm(let km):
            guard let kmh, kmh > 0, km > 0 else { return 0 }
            return km / kmh * 3600
        case nil:
            return 0
        }
    }

    /// The pad counts distance in hundredths of a kilometre.
    var hundredths: Int {
        if case .distanceKm(let km) = length { return Int((km * 100).rounded()) }
        return 0
    }
}

/// The field of the editor that a check names.
public enum StageField: Hashable, Sendable {
    case name
    case kmh(Int)
    case length(Int)
}

/// A named plan for a walk: an ordered list of stages.
public struct Workout: Equatable, Sendable {
    public var name: String
    public var stages: [Stage]

    public init(name: String, stages: [Stage]) {
        self.name = name
        self.stages = stages
    }

    /// The error text of each field that fails a check.
    public var problems: [StageField: String] {
        var problems: [StageField: String] = [:]
        if Workout.isBlank(name) {
            problems[.name] = "Missing name"
        }
        for (index, stage) in stages.enumerated() {
            let prefix = "Stage \(index + 1): "
            if let problem = Workout.kmhProblem(stage.kmh) {
                problems[.kmh(index)] = prefix + problem
            }
            if let problem = Workout.lengthProblem(stage.length) {
                problems[.length(index)] = prefix + problem
            }
        }
        return problems
    }

    /// The first failed check in the order of the file: the name, then each stage's speed and length.
    public var firstError: String? {
        let problems = problems
        let fields = [StageField.name] + stages.indices.flatMap { [StageField.kmh($0), .length($0)] }
        return fields.lazy.compactMap { problems[$0] }.first
    }

    static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func kmhProblem(_ kmh: Double?) -> String? {
        guard let kmh else { return "missing kmh" }
        guard kmh >= SpeedControl.minKmh, kmh <= SpeedControl.maxKmh else { return "speed must be 0.5–6.0 km/h" }
        // The pad takes speed in steps of 0.1 km/h.
        guard hasDecimals(kmh, atMost: 1) else { return "speed must have one decimal at most" }
        return nil
    }

    private static func lengthProblem(_ length: StageLength?) -> String? {
        switch length {
        case nil:
            return "set seconds or distance_km"
        case .seconds(let seconds):
            return seconds > 0 ? nil : "seconds must be a whole number above 0"
        case .distanceKm(let km):
            // The pad counts distance in hundredths, so a distance below one would end at once.
            let valid = (km * 100).rounded() >= 1 && hasDecimals(km, atMost: 2)
            return valid ? nil : "distance must be above 0 km, two decimals at most"
        }
    }

    private static func hasDecimals(_ value: Double, atMost places: Int) -> Bool {
        let scaled = value * pow(10, Double(places))
        return abs(scaled - scaled.rounded()) < 1e-6
    }
}

/// A workout file whose structure does not parse. `name` is the file's name when it has one.
public struct WorkoutError: Error, Equatable, Sendable {
    public let message: String
    public let name: String?

    public init(message: String, name: String?) {
        self.message = message
        self.name = name
    }
}

/// Reads and writes the JSON files of workouts.
public enum WorkoutFile {
    public static let fileExtension = "json"

    /// Checks the structure only. The values of a parsed workout can still fail `Workout.problems`.
    public static func parse(data: Data) -> Result<Workout, WorkoutError> {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(WorkoutError(message: "Not a JSON object", name: nil))
        }
        guard let name = object["name"] as? String, !Workout.isBlank(name) else {
            return .failure(WorkoutError(message: "Missing name", name: nil))
        }
        guard let items = object["stages"] as? [Any], !items.isEmpty else {
            return .failure(WorkoutError(message: "No stages", name: name))
        }
        var stages: [Stage] = []
        for (index, item) in items.enumerated() {
            guard let fields = item as? [String: Any] else {
                return .failure(WorkoutError(message: "Stage \(index + 1): not an object", name: name))
            }
            stages.append(stage(fields))
        }
        return .success(Workout(name: name, stages: stages))
    }

    /// A value that breaks a check but has no place in `StageLength`, such as 1.5 seconds or a
    /// text, becomes 0, which fails the same check with the same error.
    private static func stage(_ fields: [String: Any]) -> Stage {
        let kmh = number(fields["kmh"])
        switch (fields["seconds"], fields["distance_km"]) {
        case (let seconds?, nil):
            let whole = number(seconds).flatMap { $0 == $0.rounded() && abs($0) < 1e9 ? Int($0) : nil }
            return Stage(kmh: kmh, length: .seconds(whole ?? 0))
        case (nil, let km?):
            return Stage(kmh: kmh, length: .distanceKm(number(km) ?? 0))
        default:
            return Stage(kmh: kmh, length: nil)
        }
    }

    /// JSONSerialization reads `true` and `false` as numbers too.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    /// One stage per line, so that a diff of an edit shows the changed stage alone.
    public static func encode(_ workout: Workout) -> String {
        let stages = workout.stages.map { stage -> String in
            var fields: [(String, JSON)] = []
            if let kmh = stage.kmh {
                fields.append(("kmh", .double(kmh)))
            }
            switch stage.length {
            case .seconds(let seconds): fields.append(("seconds", .int(seconds)))
            case .distanceKm(let km): fields.append(("distance_km", .double(km)))
            case nil: break
            }
            return "    " + JSON.object(fields).text
        }
        return "{\n  \"name\": \(JSON.string(workout.name).text),\n  \"stages\": [\n"
            + stages.joined(separator: ",\n") + "\n  ]\n}\n"
    }

    /// The file that a rename of the workout in `current` moves to, or nil when the file stays.
    /// A move that changes only the case is nil too: the Mac's file system ignores case.
    public static func renamedFile(current: String, name: String, taken: Set<String>) -> String? {
        let file = slug(name, taken: taken.subtracting([current]))
        return file.lowercased() == current.lowercased() ? nil : file
    }

    /// The file name for a new workout: the name folded to lower-case ASCII, with a number when taken.
    public static func slug(_ name: String, taken: Set<String>) -> String {
        let folded = (name.applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false) ?? name)
            .lowercased()
        var slug = ""
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if !slug.isEmpty, !slug.hasSuffix("-") {
                slug += "-"
            }
        }
        while slug.hasSuffix("-") {
            slug.removeLast()
        }
        let base = slug.isEmpty ? "workout" : slug
        // The Mac's file system ignores case.
        let taken = Set(taken.map { $0.lowercased() })
        var file = "\(base).\(fileExtension)"
        var number = 2
        while taken.contains(file) {
            file = "\(base)-\(number).\(fileExtension)"
            number += 1
        }
        return file
    }
}

/// One file of the workouts folder.
public struct WorkoutEntry: Equatable, Sendable, Identifiable {
    public let file: String
    public let result: Result<Workout, WorkoutError>

    public init(file: String, result: Result<Workout, WorkoutError>) {
        self.file = file
        self.result = result
    }

    public var id: String { file }

    /// The workout's name, or the file name when the file has none.
    public var title: String {
        switch result {
        case .success(let workout): Workout.isBlank(workout.name) ? file : workout.name
        case .failure(let error): error.name ?? file
        }
    }

    public var error: String? {
        switch result {
        case .success(let workout): workout.firstError
        case .failure(let error): error.message
        }
    }

    /// The workout when it passes every check.
    public var runnable: Workout? {
        guard case .success(let workout) = result, workout.firstError == nil else { return nil }
        return workout
    }

    /// By title without regard to case, then by file name.
    public static func sorted(_ entries: [WorkoutEntry]) -> [WorkoutEntry] {
        entries.sorted { left, right in
            let order = left.title.localizedCaseInsensitiveCompare(right.title)
            return order == .orderedSame ? left.file < right.file : order == .orderedAscending
        }
    }
}
