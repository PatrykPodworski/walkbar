import AppKit
import SwiftUI
import WalkbarCore

/// The walks of the log with the walk in progress, newest first.
@MainActor
final class WalkLibrary: ObservableObject {
    /// What tells a changed log from the one read before.
    private struct Signature: Equatable {
        let modified: Date?
        let size: Int?
    }

    @Published private(set) var walks: [HistoryWalk] = []

    private var lines: [WalkLine] = []
    private var signature: Signature?

    func reload(current: WalkLine?) {
        // A new URL each time, because a URL keeps the resource values it has read.
        let log = URL(fileURLWithPath: Pad.logPath.path)
        let values = try? log.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let found = Signature(modified: values?.contentModificationDate, size: values?.fileSize)
        if found != signature {
            signature = found
            lines = WalkLine.read(log)
        }
        let walks = WalkHistory.walks(lines: lines, current: current, now: Instant(Date()))
        if walks != self.walks {
            self.walks = walks
        }
    }
}

/// Connects the history to the walk log and to the pad's current walk.
struct WalksWindow: View {
    static let id = "walks"
    private static let reloadSeconds = 1.0

    let pad: Pad
    @StateObject private var library = WalkLibrary()
    @State private var selection: Instant?
    @State private var chart: (walk: Instant, points: [SpeedPoint])?

    private var selected: WalkLine? {
        library.walks.first { $0.id == selection }?.line
    }

    var body: some View {
        WalkHistoryView(
            walks: library.walks, selection: $selection,
            points: chart.flatMap { $0.walk == selection ? $0.points : nil } ?? [],
            openLogFolder: {
                try? FileManager.default.createDirectory(at: Pad.logFolder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(Pad.logFolder)
            }
        )
        .frame(minWidth: 720, minHeight: 480)
        .task {
            while !Task.isCancelled {
                library.reload(current: pad.currentWalk)
                if selected == nil {
                    selection = library.walks.first?.id
                }
                try? await Task.sleep(for: .seconds(WalksWindow.reloadSeconds))
            }
        }
        .task(id: selected) {
            guard let walk = selected else { return }
            let points = await points(of: walk)
            if !Task.isCancelled {
                chart = (walk.startedAt, points)
            }
        }
    }

    /// The samples of an hour take long enough to parse to block a click, so they are read off the main thread.
    private func points(of walk: WalkLine) async -> [SpeedPoint] {
        let live = pad.currentWalk?.startedAt == walk.startedAt ? pad.walkEvents : nil
        let logFolder = Pad.logFolder
        return await Task.detached {
            WalkHistory.speedPoints(
                events: live ?? walk.events(logFolder: logFolder), from: walk.startedAt, to: walk.endedAt
            )
        }.value
    }
}
