import AppKit
import SwiftUI
import WalkbarCore

struct PanelView: View {
    private static let presetsKmh = [2, 3, 4, 5, 6]
    private static let nudgeKmh = 0.5

    @ObservedObject var pad: Pad
    @ObservedObject var library: WorkoutLibrary
    @State private var showsSettings = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if showsSettings {
                SettingsView { showsSettings = false }
            } else {
                controls
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            PanelHeader(text: header.text, color: header.color)

            if let workout = pad.workout {
                WorkoutLiveView(progress: workout.progress)
            }

            SpeedReadout(status: pad.status)

            WalkStats(
                seconds: pad.status?.seconds, distanceKm: pad.status?.distanceKm, steps: pad.status?.steps, kcal: pad.kcal
            )

            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                MainButtonView(state: pad.mainButton(at: context.date), start: pad.start, pause: pad.pause, end: pad.end)
            }

            if pad.workout != nil {
                EndWorkoutButton(action: pad.endWorkout)
            } else {
                speedButtons
            }

            if let message = pad.bluetoothMessage ?? pad.logMessage ?? pad.garminMessage {
                Text(message).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
            }

            Divider()

            HStack(spacing: 14) {
                Button("Walks") {
                    openWindow(id: WalksWindow.id)
                    NSApp.activate()
                }
                .pointerOnHover()
                .focusable(false)
                Button("Settings") { showsSettings = true }
                    .pointerOnHover()
                    .focusable(false)
                workoutsMenu
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .pointerOnHover()
                    .focusable(false)
            }
            .buttonStyle(.link)
        }
    }

    /// The presets, `− 0.5`, `+ 0.5` and the arrow keys. A workout sets the speed itself, so they hide during one.
    private var speedButtons: some View {
        VStack(spacing: 14) {
            HStack {
                Button { pad.nudge(-PanelView.nudgeKmh) } label: { Text("− 0.5").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.downArrow, modifiers: [])
                    .pointerOnHover()
                    .focusable(false)
                Button { pad.nudge(PanelView.nudgeKmh) } label: { Text("+ 0.5").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.upArrow, modifiers: [])
                    .pointerOnHover()
                    .focusable(false)
            }
            .controlSize(.large)
            .disabled(!isRunning)

            HStack {
                ForEach(PanelView.presetsKmh, id: \.self) { kmh in
                    Button { pad.setSpeed(Double(kmh)) } label: { Text("\(kmh)").frame(maxWidth: .infinity) }
                        .pointerOnHover()
                        .focusable(false)
                }
            }
            .controlSize(.large)
            .disabled(pad.status == nil)
        }
    }

    private var workoutsMenu: some View {
        let canStart = pad.canStartWorkout(at: Date())
        return Menu {
            if library.entries.isEmpty {
                Button("No workouts") {}
                    .disabled(true)
            }
            ForEach(library.entries) { entry in
                Button(entry.error.map { "\(entry.title) — \($0)" } ?? entry.title) {
                    if let workout = entry.runnable {
                        pad.startWorkout(workout, file: entry.file)
                    }
                }
                .disabled(entry.runnable == nil || !canStart)
            }
            Divider()
            Button("Edit workouts…") {
                library.createFolder()
                openWindow(id: WorkoutsWindow.id)
                NSApp.activate()
            }
        } label: {
            Text("Workouts").foregroundStyle(.link)
        }
        // A menu ignores the link button style and draws a grey button, so its label takes the link color.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .pointerOnHover()
        .focusable(false)
    }

    private var isRunning: Bool {
        pad.status?.isRunning ?? false
    }

    private var header: (text: String, color: Color) {
        if pad.endFailed(at: Date()) { return ("The pad did not go to standby.", .red) }
        return (stateLabel, isRunning ? .accentColor : .secondary)
    }

    private var stateLabel: String {
        guard let status = pad.status else { return "Not connected" }
        if status.isRunning { return "Running" }
        if case .starting = pad.mainButton(at: Date()) { return "Starting…" }
        return status.isPaused ? "Paused" : "Stopped"
    }
}
