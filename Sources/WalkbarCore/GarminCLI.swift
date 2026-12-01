import Foundation

/// A failed garmin-cli run, with a message for the panel.
public struct GarminFailure: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

/// Finds and runs garmin-cli (https://github.com/PatrykPodworski/garmin-cli).
public enum GarminCLI {
    public static let defaultTimeoutSeconds = 90.0

    public static var defaultCandidates: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/garmin", "/opt/homebrew/bin/garmin", "/usr/local/bin/garmin"]
    }

    /// The first executable among the candidates, or else the one the login shell finds.
    /// A menu bar app gets no PATH from the user's shell profile.
    public static func find(candidates: [String] = defaultCandidates, askShell: Bool = true) async -> URL? {
        let files = FileManager.default
        if let path = candidates.first(where: files.isExecutableFile(atPath:)) {
            return URL(fileURLWithPath: path)
        }
        guard askShell else { return nil }
        let shell = await run(URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v garmin"], timeoutSeconds: 10)
        guard shell.status == 0, let path = shell.stdout.split(separator: "\n").last.map(String.init),
              path.hasPrefix("/"), files.isExecutableFile(atPath: path)
        else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// Creates a manual activity and returns its ID.
    public static func add(
        garmin: URL, arguments: [String], timeoutSeconds: Double = defaultTimeoutSeconds
    ) async throws(GarminFailure) -> Int {
        let output = await run(garmin, arguments, timeoutSeconds: timeoutSeconds)
        if output.status == 0 {
            let printed = (try? JSONSerialization.jsonObject(with: Data(output.stdout.utf8))) as? [String: Any]
            guard let id = printed?["id"] as? Int else { throw GarminFailure("garmin-cli printed no activity ID.") }
            return id
        }
        // garmin-cli confirms a created activity on stderr before it reads the activity back,
        // so a failed read-back still names the new activity.
        if let id = createdId(output.stderr) {
            return id
        }
        throw failure(output, timeoutSeconds: timeoutSeconds)
    }

    /// Deletes an activity. An activity that no longer exists counts as deleted.
    public static func delete(
        garmin: URL, activityId: Int, timeoutSeconds: Double = defaultTimeoutSeconds
    ) async throws(GarminFailure) {
        let output = await run(garmin, ["activity", "delete", String(activityId)], timeoutSeconds: timeoutSeconds)
        guard output.status != 0, !output.stderr.contains("No activity with ID") else { return }
        throw failure(output, timeoutSeconds: timeoutSeconds)
    }

    struct Output: Sendable {
        var status: Int32 = -1
        var stdout = ""
        var stderr = ""
        var timedOut = false
        var launchError: String?
    }

    private static func createdId(_ stderr: String) -> Int? {
        for line in stderr.split(separator: "\n") where line.hasPrefix("garmin: Created activity ") {
            guard let open = line.range(of: "(ID ", options: .backwards),
                  let close = line.range(of: ")", range: open.upperBound..<line.endIndex)
            else { continue }
            return Int(line[open.upperBound..<close.lowerBound])
        }
        return nil
    }

    private static func failure(_ output: Output, timeoutSeconds: Double) -> GarminFailure {
        if output.timedOut {
            return GarminFailure("garmin-cli did not answer within \(String(format: "%g", timeoutSeconds)) seconds.")
        }
        if let launchError = output.launchError {
            return GarminFailure("garmin-cli did not start: \(launchError)")
        }
        let line = output.stderr.split(separator: "\n").first.map(String.init) ?? ""
        let message = line.hasPrefix("garmin: ") ? String(line.dropFirst("garmin: ".count)) : line
        return GarminFailure(message.isEmpty ? "garmin-cli exited with status \(output.status)." : message)
    }

    /// Runs a program with the app's environment and stops it after the timeout.
    static func run(_ executable: URL, _ arguments: [String], timeoutSeconds: Double) async -> Output {
        await withCheckedContinuation { continuation in
            let run = Run(continuation)
            let process = Process()
            let stdout = Pipe()
            let stderr = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = stdout
            process.standardError = stderr
            let finished = DispatchGroup()
            finished.enter()
            process.terminationHandler = { _ in finished.leave() }
            do {
                try process.run()
            } catch {
                run.finish { $0.launchError = error.localizedDescription }
                return
            }
            for (pipe, keyPath) in [(stdout, \Output.stdout), (stderr, \Output.stderr)] {
                finished.enter()
                DispatchQueue.global().async {
                    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    run.update { $0[keyPath: keyPath] = text }
                    finished.leave()
                }
            }
            finished.notify(queue: .global()) {
                run.finish { $0.status = process.terminationStatus }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds) {
                guard run.finish({ $0.timedOut = true }) else { return }
                process.terminate()
            }
        }
    }
}

/// Collects the output of one run and resumes its continuation once, from whichever
/// thread finishes first: the end of the process or the timeout.
private final class Run: @unchecked Sendable {
    private let lock = NSLock()
    private var output = GarminCLI.Output()
    private var continuation: CheckedContinuation<GarminCLI.Output, Never>?

    init(_ continuation: CheckedContinuation<GarminCLI.Output, Never>) {
        self.continuation = continuation
    }

    func update(_ change: (inout GarminCLI.Output) -> Void) {
        lock.withLock { change(&output) }
    }

    @discardableResult
    func finish(_ change: (inout GarminCLI.Output) -> Void) -> Bool {
        let resume = lock.withLock { () -> (CheckedContinuation<GarminCLI.Output, Never>, GarminCLI.Output)? in
            guard let continuation else { return nil }
            self.continuation = nil
            change(&output)
            return (continuation, output)
        }
        guard let (continuation, output) = resume else { return false }
        continuation.resume(returning: output)
        return true
    }
}
