import Foundation
import Testing
@testable import WalkbarCore

private func parse(_ text: String) -> Result<Workout, WorkoutError> {
    WorkoutFile.parse(data: Data(text.utf8))
}

/// The error of a file: the structure's, or else the first value check's.
private func error(_ text: String) -> String? {
    switch parse(text) {
    case .success(let workout): workout.firstError
    case .failure(let error): error.message
    }
}

private func stages(_ stages: String) -> String {
    #"{"name": "Hill intervals", "stages": [\#(stages)]}"#
}

private let hill = Workout(name: "Hill intervals", stages: [
    Stage(kmh: 3.0, length: .seconds(600)),
    Stage(kmh: 5.0, length: .distanceKm(1.0)),
    Stage(kmh: 3.0, length: .seconds(300)),
])

@Suite struct WorkoutCheckTests {
    @Test func aValidFileParses() throws {
        let text = #"""
        {"name": "Hill intervals",
         "stages": [{"kmh": 3.0, "seconds": 600},
                    {"kmh": 5.0, "distance_km": 1.0},
                    {"kmh": 3.0, "seconds": 300}]}
        """#
        #expect(try parse(text).get() == hill)
        #expect(hill.firstError == nil)
    }

    @Test func unknownKeysAreIgnored() throws {
        let text = #"{"name": "Hill intervals", "author": "agent", "stages": [{"kmh": 3.0, "seconds": 600, "note": "warm"}]}"#
        #expect(try parse(text).get() == Workout(name: "Hill intervals", stages: [Stage(kmh: 3.0, length: .seconds(600))]))
    }

    @Test func aFileThatIsNotAJSONObjectFails() {
        #expect(error("not json") == "Not a JSON object")
        #expect(error("[1, 2]") == "Not a JSON object")
    }

    @Test func aMissingOrBlankNameFails() {
        #expect(error(#"{"stages": [{"kmh": 3.0, "seconds": 600}]}"#) == "Missing name")
        #expect(error(#"{"name": 5, "stages": [{"kmh": 3.0, "seconds": 600}]}"#) == "Missing name")
        #expect(error(#"{"name": "  ", "stages": [{"kmh": 3.0, "seconds": 600}]}"#) == "Missing name")
    }

    @Test func missingOrEmptyStagesFail() {
        #expect(error(#"{"name": "Hill intervals"}"#) == "No stages")
        #expect(error(#"{"name": "Hill intervals", "stages": {}}"#) == "No stages")
        #expect(error(stages("")) == "No stages")
    }

    @Test func aStageThatIsNotAnObjectFailsTheStructure() {
        let result = parse(stages(#"{"kmh": 3.0, "seconds": 600}, 5"#))
        #expect(result == .failure(WorkoutError(message: "Stage 2: not an object", name: "Hill intervals")))
    }

    @Test func aMissingSpeedFails() {
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"seconds": 600}"#)) == "Stage 2: missing kmh")
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": "5", "seconds": 600}"#)) == "Stage 2: missing kmh")
    }

    @Test func aBooleanIsNotANumber() {
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": true, "seconds": 600}"#)) == "Stage 2: missing kmh")
        #expect(error(stages(#"{"kmh": 3.0, "seconds": true}"#)) == "Stage 1: seconds must be a whole number above 0")
    }

    @Test func aSpeedOutsideTheRangeFails() {
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 7, "seconds": 600}"#))
            == "Stage 2: speed must be 0.5–6.0 km/h")
        #expect(error(stages(#"{"kmh": 0.4, "seconds": 600}"#)) == "Stage 1: speed must be 0.5–6.0 km/h")
        #expect(error(stages(#"{"kmh": 0.5, "seconds": 600}, {"kmh": 6, "seconds": 600}"#)) == nil)
    }

    @Test func aSpeedWithTwoDecimalsFails() {
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.25, "seconds": 600}"#))
            == "Stage 2: speed must have one decimal at most")
        #expect(error(stages(#"{"kmh": 3.3, "seconds": 600}"#)) == nil)
    }

    @Test func aStageNeedsExactlyOneLength() {
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0}"#)) == "Stage 2: set seconds or distance_km")
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "seconds": 600, "distance_km": 1.0}"#))
            == "Stage 2: set seconds or distance_km")
    }

    @Test func secondsMustBeAWholeNumberAboveZero() {
        let expected = "Stage 2: seconds must be a whole number above 0"
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "seconds": 0}"#)) == expected)
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "seconds": -5}"#)) == expected)
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "seconds": 1.5}"#)) == expected)
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "seconds": "600"}"#)) == expected)
    }

    @Test func aDistanceMustBeAboveZeroWithTwoDecimalsAtMost() {
        let expected = "Stage 2: distance must be above 0 km, two decimals at most"
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "distance_km": 0}"#)) == expected)
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "distance_km": 0.255}"#)) == expected)
        #expect(error(stages(#"{"kmh": 3.0, "seconds": 600}, {"kmh": 3.0, "distance_km": 0.29}"#)) == nil)
    }

    @Test func theFirstFailureWins() {
        #expect(error(stages(#"{"kmh": 7, "seconds": 0}, {"kmh": 3.25, "seconds": 600}"#))
            == "Stage 1: speed must be 0.5–6.0 km/h")
    }

    @Test func theProblemsNameTheirFields() {
        let workout = Workout(name: " ", stages: [
            Stage(kmh: 7, length: .seconds(0)),
            Stage(kmh: 3.0, length: .seconds(600)),
            Stage(kmh: nil, length: nil),
        ])
        #expect(workout.problems == [
            .name: "Missing name",
            .kmh(0): "Stage 1: speed must be 0.5–6.0 km/h",
            .length(0): "Stage 1: seconds must be a whole number above 0",
            .kmh(2): "Stage 3: missing kmh",
            .length(2): "Stage 3: set seconds or distance_km",
        ])
        #expect(workout.firstError == "Missing name")
    }

    @Test func thePlannedTimeOfADistanceStageComesFromItsSpeed() {
        #expect(hill.stages.map(\.plannedSeconds) == [600, 720, 300])
    }
}

@Suite struct WorkoutFileTests {
    @Test func theEncodedFileHasOneStagePerLine() {
        let expected = """
        {
          "name": "Hill intervals",
          "stages": [
            {"kmh": 3.0, "seconds": 600},
            {"kmh": 5.0, "distance_km": 1.0},
            {"kmh": 3.0, "seconds": 300}
          ]
        }

        """
        #expect(WorkoutFile.encode(hill) == expected)
    }

    @Test func anEncodedWorkoutParsesBackTheSame() throws {
        let workout = Workout(name: "Ząb \"quoted\"", stages: [Stage(kmh: 0.5, length: .distanceKm(0.25))])
        #expect(try WorkoutFile.parse(data: Data(WorkoutFile.encode(workout).utf8)).get() == workout)
        #expect(try WorkoutFile.parse(data: Data(WorkoutFile.encode(hill).utf8)).get() == hill)
    }

    @Test func theSlugIsTheFoldedLowerCaseName() {
        #expect(WorkoutFile.slug("Hill intervals", taken: []) == "hill-intervals.json")
        #expect(WorkoutFile.slug("Spacer pod górę", taken: []) == "spacer-pod-gore.json")
        #expect(WorkoutFile.slug("Łódź", taken: []) == "lodz.json")
        #expect(WorkoutFile.slug("  5 km -- fast!  ", taken: []) == "5-km-fast.json")
    }

    @Test func aNameWithoutLettersGetsTheDefaultSlug() {
        #expect(WorkoutFile.slug("!!!", taken: []) == "workout.json")
        #expect(WorkoutFile.slug("", taken: []) == "workout.json")
    }

    @Test func aTakenSlugGetsANumber() {
        #expect(WorkoutFile.slug("Hill intervals", taken: ["hill-intervals.json"]) == "hill-intervals-2.json")
        #expect(WorkoutFile.slug("Hill intervals", taken: ["hill-intervals.json", "hill-intervals-2.json"])
            == "hill-intervals-3.json")
        #expect(WorkoutFile.slug("Hill intervals", taken: ["Hill-Intervals.json"]) == "hill-intervals-2.json")
    }

    @Test func aRenameMovesTheFileToTheSlugOfTheNewName() {
        #expect(WorkoutFile.renamedFile(current: "new-workout.json", name: "3-5x3min piramid", taken: ["new-workout.json"])
            == "3-5x3min-piramid.json")
    }

    @Test func aRenameToTheSameSlugKeepsTheFile() {
        #expect(WorkoutFile.renamedFile(current: "hill.json", name: "Hill!", taken: ["hill.json"]) == nil)
        #expect(WorkoutFile.renamedFile(current: "hill.json", name: "Hill.", taken: ["hill.json"]) == nil)
        #expect(WorkoutFile.renamedFile(current: "hill.json", name: "Hill 2", taken: ["hill.json"]) == "hill-2.json")
    }

    @Test func aRenameToASlugOfAnotherFileGetsANumber() {
        #expect(WorkoutFile.renamedFile(current: "flat.json", name: "Hill", taken: ["flat.json", "hill.json"])
            == "hill-2.json")
    }

    @Test func theFilesOwnNameIsNotTaken() {
        #expect(WorkoutFile.renamedFile(current: "hill-2.json", name: "Hill", taken: ["hill.json", "hill-2.json"]) == nil)
        #expect(WorkoutFile.renamedFile(current: "hill-2.json", name: "Hill", taken: ["hill-2.json"]) == "hill.json")
    }

    @Test func aRenameThatDiffersOnlyInCaseKeepsTheFile() {
        #expect(WorkoutFile.renamedFile(current: "Hill.json", name: "Hill", taken: ["Hill.json"]) == nil)
        #expect(WorkoutFile.renamedFile(current: "Hill.json", name: "Hills", taken: ["Hill.json"]) == "hills.json")
    }
}

@Suite struct WorkoutEntryTests {
    private func entry(_ file: String, _ name: String?) -> WorkoutEntry {
        guard let name else {
            return WorkoutEntry(file: file, result: .failure(WorkoutError(message: "Not a JSON object", name: nil)))
        }
        return WorkoutEntry(file: file, result: .success(Workout(name: name, stages: [Stage(kmh: 3.0, length: .seconds(60))])))
    }

    @Test func theListIsSortedByNameThenByFile() {
        let entries = [entry("b.json", "beta"), entry("z.json", nil), entry("a2.json", "Alpha"), entry("a1.json", "alpha")]
        #expect(WorkoutEntry.sorted(entries).map(\.file) == ["a1.json", "a2.json", "b.json", "z.json"])
    }

    @Test func anInvalidEntryShowsItsFileAndError() {
        let broken = entry("walk-test.json", nil)
        #expect(broken.title == "walk-test.json")
        #expect(broken.error == "Not a JSON object")
        #expect(broken.runnable == nil)

        let tooFast = WorkoutEntry(file: "fast.json", result: .success(Workout(
            name: "Fast", stages: [Stage(kmh: 7, length: .seconds(60))]
        )))
        #expect(tooFast.title == "Fast")
        #expect(tooFast.error == "Stage 1: speed must be 0.5–6.0 km/h")
        #expect(tooFast.runnable == nil)
        #expect(entry("ok.json", "Ok").runnable?.name == "Ok")
    }
}

@Suite struct WorkoutDistanceFloorTests {
    @Test func aDistanceBelowOneHundredthFails() {
        #expect(Workout(name: "Tiny", stages: [Stage(kmh: 3.0, length: .distanceKm(0.000000001))]).firstError
            == "Stage 1: distance must be above 0 km, two decimals at most")
        #expect(Workout(name: "Tiny", stages: [Stage(kmh: 3.0, length: .distanceKm(0.01))]).firstError == nil)
    }
}
