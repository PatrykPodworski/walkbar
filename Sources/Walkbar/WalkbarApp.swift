import SwiftUI
import WalkbarCore

@main
struct WalkbarApp: App {
    @StateObject private var pad = Pad()
    @StateObject private var library = WorkoutLibrary()
    @AppStorage(MenuBarKey.icon) private var icon = MenuBarItem().icon
    @AppStorage(MenuBarKey.speed) private var speed = MenuBarItem().speed
    @AppStorage(MenuBarKey.duration) private var duration = MenuBarItem().duration
    @AppStorage(MenuBarKey.distance) private var distance = MenuBarItem().distance
    @AppStorage(MenuBarKey.calories) private var calories = MenuBarItem().calories
    @AppStorage(MenuBarKey.steps) private var steps = MenuBarItem().steps
    @AppStorage(MenuBarKey.stageLeft) private var stageLeft = MenuBarItem().stageLeft
    @AppStorage(MenuBarKey.order) private var order = MenuBarItem.stored(order: MenuBarItem().order)
    @AppStorage(MenuBarKey.units) private var units = MenuBarItem().units

    private var item: MenuBarItem {
        MenuBarItem(
            icon: icon, speed: speed, duration: duration, distance: distance, calories: calories, steps: steps,
            stageLeft: stageLeft, order: MenuBarItem.order(stored: order), units: units
        )
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad, library: library)
        } label: {
            let stageSecondsLeft = pad.workout?.progress.stageSecondsLeft
            if item.showsIcon(status: pad.status, kcal: pad.kcal, stageSecondsLeft: stageSecondsLeft) {
                Image(systemName: "figure.walk")
            }
            if let text = item.text(status: pad.status, kcal: pad.kcal, stageSecondsLeft: stageSecondsLeft) {
                Text(text).monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)

        Window("Workouts", id: WorkoutsWindow.id) {
            WorkoutsWindow(library: library, pad: pad)
        }
        .defaultSize(width: 720, height: 480)
        .defaultLaunchBehavior(.suppressed)

        Window("Walks", id: WalksWindow.id) {
            WalksWindow(pad: pad)
        }
        .defaultSize(width: 800, height: 560)
        .defaultLaunchBehavior(.suppressed)
    }
}

/// Connects the editor to the files of the workouts folder.
struct WorkoutsWindow: View {
    static let id = "workouts"

    @ObservedObject var library: WorkoutLibrary
    let pad: Pad
    @State private var selection: String?

    var body: some View {
        WorkoutEditor(
            entries: library.entries, selection: $selection, message: library.message,
            save: { library.save($0, file: $1) },
            rename: { file, name in
                let renamed = library.rename(file, to: name)
                pad.workoutRenamed(file: file, to: renamed, name: name)
                return renamed
            },
            create: { selection = library.create() },
            duplicate: { file in library.duplicate(file).map { selection = $0 } },
            delete: { library.delete($0) }
        )
        .frame(minWidth: 720, minHeight: 480)
        .onAppear { library.createFolder() }
    }
}
