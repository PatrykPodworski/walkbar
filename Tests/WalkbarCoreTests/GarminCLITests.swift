import Foundation
import Testing
@testable import WalkbarCore

/// A fake `garmin` script in a new temporary folder. The real garmin-cli never runs in tests.
private struct FakeGarmin {
    let folder: URL
    let script: URL

    var arguments: [String] {
        let text = (try? String(contentsOf: folder.appendingPathComponent("arguments"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    init(_ body: String) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("walkbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        script = folder.appendingPathComponent("garmin")
        let text = "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(folder.path)/arguments'\n\(body)\n"
        try text.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite struct GarminCLITests {
    @Test func anAddReturnsTheIdFromStdout() async throws {
        let garmin = try FakeGarmin("""
            echo 'garmin: Created activity "Walking pad" (ID 1001).' >&2
            echo '{"id": 1001, "name": "Walking pad", "type": "walking"}'
            """)
        defer { garmin.remove() }
        let id = try await GarminCLI.add(garmin: garmin.script, arguments: ["activity", "create", "--name", "Walking pad"])
        #expect(id == 1001)
        #expect(garmin.arguments == ["activity", "create", "--name", "Walking pad"])
    }

    @Test func aFailedRunGivesTheFirstLineOfStderr() async throws {
        let garmin = try FakeGarmin("""
            echo "garmin: Not logged in. Run 'garmin auth login'." >&2
            echo "second line" >&2
            exit 1
            """)
        defer { garmin.remove() }
        await #expect(throws: GarminFailure("Not logged in. Run 'garmin auth login'.")) {
            try await GarminCLI.add(garmin: garmin.script, arguments: [])
        }
    }

    @Test func aFailedReadBackAfterTheConfirmationStillGivesTheId() async throws {
        let garmin = try FakeGarmin("""
            echo 'garmin: Created activity "Walking pad" (ID 1002).' >&2
            echo 'garmin: Could not reach Garmin Connect (timeout).' >&2
            exit 1
            """)
        defer { garmin.remove() }
        #expect(try await GarminCLI.add(garmin: garmin.script, arguments: []) == 1002)
    }

    @Test func anAddWithoutAnIdFails() async throws {
        let garmin = try FakeGarmin("echo '{}'")
        defer { garmin.remove() }
        await #expect(throws: GarminFailure("garmin-cli printed no activity ID.")) {
            try await GarminCLI.add(garmin: garmin.script, arguments: [])
        }
    }

    @Test func aFailureWithoutStderrGivesTheExitStatus() async throws {
        let garmin = try FakeGarmin("exit 3")
        defer { garmin.remove() }
        await #expect(throws: GarminFailure("garmin-cli exited with status 3.")) {
            try await GarminCLI.add(garmin: garmin.script, arguments: [])
        }
    }

    @Test func aDeleteRunsActivityDelete() async throws {
        let garmin = try FakeGarmin("echo '{\"deleted\": 1001}'")
        defer { garmin.remove() }
        try await GarminCLI.delete(garmin: garmin.script, activityId: 1001)
        #expect(garmin.arguments == ["activity", "delete", "1001"])
    }

    @Test func aDeleteOfAMissingActivitySucceeds() async throws {
        let garmin = try FakeGarmin("""
            echo "garmin: No activity with ID 1001. Run 'garmin activity list' to list recent IDs." >&2
            exit 1
            """)
        defer { garmin.remove() }
        try await GarminCLI.delete(garmin: garmin.script, activityId: 1001)
    }

    @Test func anyOtherDeleteFailureFails() async throws {
        let garmin = try FakeGarmin("""
            echo "garmin: Garmin is rate-limiting logins." >&2
            exit 1
            """)
        defer { garmin.remove() }
        await #expect(throws: GarminFailure("Garmin is rate-limiting logins.")) {
            try await GarminCLI.delete(garmin: garmin.script, activityId: 1001)
        }
    }

    @Test func aRunThatTakesTooLongIsStopped() async throws {
        let garmin = try FakeGarmin("exec sleep 5")
        defer { garmin.remove() }
        let started = Date()
        await #expect(throws: GarminFailure("garmin-cli did not answer within 0.3 seconds.")) {
            try await GarminCLI.add(garmin: garmin.script, arguments: [], timeoutSeconds: 0.3)
        }
        #expect(Date().timeIntervalSince(started) < 3)
    }

    @Test func findReturnsTheFirstExecutableCandidate() async throws {
        let garmin = try FakeGarmin("exit 0")
        defer { garmin.remove() }
        let notExecutable = garmin.folder.appendingPathComponent("plain")
        try "".write(to: notExecutable, atomically: true, encoding: .utf8)
        let missing = garmin.folder.appendingPathComponent("missing").path
        let found = await GarminCLI.find(candidates: [missing, notExecutable.path, garmin.script.path], askShell: false)
        #expect(found == garmin.script)
        #expect(await GarminCLI.find(candidates: [missing], askShell: false) == nil)
    }
}
