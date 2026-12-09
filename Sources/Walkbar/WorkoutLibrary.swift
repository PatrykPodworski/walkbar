import Foundation
import WalkbarCore

/// The workout files in the workouts folder. Agents can write them too, so the folder is
/// checked every 2 seconds.
@MainActor
final class WorkoutLibrary: ObservableObject {
    static let folder = Pad.logFolder.appendingPathComponent("workouts")
    // A poll also catches a file written in place, which a folder DispatchSource misses.
    private static let pollSeconds = 2.0

    /// What tells a changed file from the one read before.
    private struct Signature: Equatable {
        let modified: Date?
        let size: Int?
    }

    @Published private(set) var entries: [WorkoutEntry] = []
    @Published private(set) var message: String?

    private let folder: URL
    private var signatures: [String: Signature] = [:]
    private var pollTask: Task<Void, Never>?

    init(folder: URL = WorkoutLibrary.folder) {
        self.folder = folder
        reload()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(WorkoutLibrary.pollSeconds))
                self?.reload()
            }
        }
    }

    func createFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Writes the workout to its file, which also renames it when only the name changed.
    func save(_ workout: Workout, file: String) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(WorkoutFile.encode(workout).utf8).write(to: url(file), options: .atomic)
            message = nil
        } catch {
            message = "Workouts: \(error.localizedDescription)"
        }
        reload()
    }

    /// Moves the file to the slug of `name`. Returns the file it has now. A file that is gone, because
    /// it moved or went to the Trash, stays as it is.
    func rename(_ file: String, to name: String) -> String {
        // A file written since the last poll is taken too.
        reload()
        guard signatures[file] != nil,
              let target = WorkoutFile.renamedFile(current: file, name: name, taken: Set(signatures.keys)) else {
            return file
        }
        var moved = file
        do {
            try FileManager.default.moveItem(at: url(file), to: url(target))
            moved = target
            message = nil
        } catch {
            message = "Workouts: \(error.localizedDescription)"
        }
        reload()
        return moved
    }

    /// Returns the new file.
    func create() -> String {
        add(Workout(name: "New workout", stages: [Stage(kmh: 3.0, length: .seconds(600))]))
    }

    /// Returns the new file, or nil for a file that does not pass the checks.
    func duplicate(_ file: String) -> String? {
        guard let workout = entries.first(where: { $0.file == file })?.runnable else { return nil }
        return add(Workout(name: "\(workout.name) copy", stages: workout.stages))
    }

    /// The Trash is the undo, so there is no dialog.
    func delete(_ file: String) {
        do {
            try FileManager.default.trashItem(at: url(file), resultingItemURL: nil)
            message = nil
        } catch {
            message = "Workouts: \(error.localizedDescription)"
        }
        reload()
    }

    private func add(_ workout: Workout) -> String {
        // A file written since the last poll is taken too.
        reload()
        let file = WorkoutFile.slug(workout.name, taken: Set(signatures.keys))
        save(workout, file: file)
        return file
    }

    private func url(_ file: String) -> URL {
        folder.appendingPathComponent(file)
    }

    private func reload() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )) ?? []
        var found: [String: Signature] = [:]
        for url in urls where url.pathExtension.lowercased() == WorkoutFile.fileExtension {
            let values = try? url.resourceValues(forKeys: keys)
            found[url.lastPathComponent] = Signature(modified: values?.contentModificationDate, size: values?.fileSize)
        }
        guard found != signatures else { return }
        var byFile = Dictionary(uniqueKeysWithValues: entries.map { ($0.file, $0) })
        for (file, signature) in found where signatures[file] != signature {
            byFile[file] = WorkoutEntry(file: file, result: read(file))
        }
        signatures = found
        entries = WorkoutEntry.sorted(found.keys.compactMap { byFile[$0] })
    }

    private func read(_ file: String) -> Result<Workout, WorkoutError> {
        guard let data = try? Data(contentsOf: url(file)) else {
            return .failure(WorkoutError(message: "Not a JSON object", name: nil))
        }
        return WorkoutFile.parse(data: data)
    }
}
