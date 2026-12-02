import Foundation
import WalkbarCore

/// The setting that turns the push on. It holds the time it was turned on: only walks
/// that finish later are pushed.
enum GarminSetting {
    static let pushSinceKey = "garminPushSince"

    static var pushSince: Date? {
        UserDefaults.standard.object(forKey: pushSinceKey) as? Date
    }

    static func set(_ isOn: Bool) {
        if isOn {
            UserDefaults.standard.set(Date(), forKey: pushSinceKey)
        } else {
            UserDefaults.standard.removeObject(forKey: pushSinceKey)
        }
    }
}

/// Pushes finished walks of the log to Garmin Connect, one garmin-cli run at a time.
@MainActor
final class GarminSync {
    static let syncSeconds = 60.0
    static let retrySeconds = 15 * 60.0
    static let waitingMessage = "Set height and weight in Settings to push walks to Garmin."

    /// A change to a log line that could not be written. It is tried again on each sync, and
    /// counts as written meanwhile, so that a walk is never pushed twice.
    private struct Mark {
        let garmin: GarminRecord?
        let kcal: Int?
    }

    private let recorder: WalkRecorder
    private let logPath: URL
    private let show: (String?) -> Void
    private let notify: (GarminNotice) -> Void
    private var notices = GarminNotices()
    private var task: Task<Void, Never>?
    private var isSyncing = false
    private var failure: String?
    private var failedAt: [Instant: Date] = [:]
    private var unsaved: [Instant: Mark] = [:]

    init(
        recorder: WalkRecorder, logPath: URL, show: @escaping (String?) -> Void,
        notify: @escaping (GarminNotice) -> Void
    ) {
        self.recorder = recorder
        self.logPath = logPath
        self.show = show
        self.notify = notify
    }

    func start() {
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(for: .seconds(GarminSync.syncSeconds))
            }
        }
    }

    func sync() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        guard let pushSince = GarminSetting.pushSince else {
            failure = nil
            show(nil)
            return
        }
        for (startedAt, mark) in unsaved {
            try? save(startedAt, mark)
        }
        var lines = WalkLine.read(logPath)
        for index in lines.indices {
            if let mark = unsaved[lines[index].startedAt] {
                lines[index].garmin = mark.garmin
            }
        }
        let body = recorder.body
        let actions = GarminPush.plan(lines: lines, now: Instant(Date()), pushSince: Instant(pushSince), body: body)
        var garmin: URL?
        for action in actions where GarminSetting.pushSince != nil {
            guard let body else { break }
            let (walk, oldActivityId): (WalkLine, Int?)
            switch action {
            case .push(let line): (walk, oldActivityId) = (line, nil)
            case .replace(let line, let id): (walk, oldActivityId) = (line, id)
            case .waitForBody: continue
            }
            if let failed = failedAt[walk.startedAt], Date().timeIntervalSince(failed) < GarminSync.retrySeconds {
                continue
            }
            if garmin == nil {
                garmin = await GarminCLI.find()
            }
            guard let garmin else {
                failed(walk, message: "garmin-cli not found.")
                break
            }
            post(notices.sending(walk))
            do {
                try await push(walk, replacing: oldActivityId, body: body, garmin: garmin)
                failure = nil
                failedAt[walk.startedAt] = nil
                post(notices.received(walk))
            } catch {
                failed(walk, message: (error as? GarminFailure)?.message ?? error.localizedDescription)
                failedAt[walk.startedAt] = Date()
            }
        }
        show(failure ?? (actions.contains(.waitForBody) ? GarminSync.waitingMessage : nil))
    }

    private func failed(_ walk: WalkLine, message: String) {
        failure = "Garmin: " + message
        post(notices.failed(walk, message: message))
    }

    private func post(_ notice: GarminNotice?) {
        if let notice {
            notify(notice)
        }
    }

    /// Deletes the walk's earlier activity first, and pushes only when that worked, so that
    /// Garmin never holds two activities of one walk.
    private func push(_ walk: WalkLine, replacing oldActivityId: Int?, body: BodyMetrics, garmin: URL) async throws {
        if let oldActivityId {
            try await GarminCLI.delete(garmin: garmin, activityId: oldActivityId)
            try save(walk.startedAt, Mark(garmin: nil, kcal: nil))
        }
        let kcal = GarminPush.kcal(walk: walk, body: body, logFolder: logPath.deletingLastPathComponent())
        let id = try await GarminCLI.add(garmin: garmin, arguments: GarminPush.addArguments(walk: walk, kcal: kcal))
        try save(walk.startedAt, Mark(garmin: GarminRecord(activityId: id, seconds: walk.seconds), kcal: kcal))
    }

    private func save(_ startedAt: Instant, _ mark: Mark) throws {
        do {
            try recorder.markPushed(startedAt: startedAt, garmin: mark.garmin, kcal: mark.kcal)
            unsaved[startedAt] = nil
        } catch {
            unsaved[startedAt] = mark
            throw error
        }
    }
}
