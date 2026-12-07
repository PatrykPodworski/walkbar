import AppKit
import SwiftUI
import WalkbarCore

struct PanelView: View {
    private static let presetsKmh = [2, 3, 4, 5, 6]
    private static let nudgeKmh = 0.5

    @ObservedObject var pad: Pad
    @State private var showsSettings = false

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
            HStack {
                Text("Walkbar").font(.headline)
                Spacer()
                Text(header.text).foregroundStyle(header.color)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(pad.status.map { String(format: "%.1f", $0.speedKmh) } ?? "–")
                    .font(.system(size: 64, weight: .bold).monospacedDigit())
                Text("km/h").foregroundStyle(.secondary)
            }

            HStack {
                stat("Time", pad.status.map { PanelView.time($0.seconds) })
                stat("Distance", pad.status.map { String(format: "%.2f km", $0.distanceKm) })
                stat("Steps", pad.status.map { String($0.steps) })
                stat("kcal", pad.kcal.map { String(Int($0.rounded())) })
            }

            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                mainButton(pad.mainButton(at: context.date))
            }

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

            if let message = pad.bluetoothMessage ?? pad.logMessage ?? pad.garminMessage {
                Text(message).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
            }

            Divider()

            HStack {
                Button("Open log folder") {
                    try? FileManager.default.createDirectory(at: Pad.logFolder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Pad.logFolder)
                }
                .pointerOnHover()
                .focusable(false)
                Button("Settings") { showsSettings = true }
                    .pointerOnHover()
                    .focusable(false)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .pointerOnHover()
                    .focusable(false)
            }
            .buttonStyle(.link)
        }
    }

    @ViewBuilder
    private func mainButton(_ state: MainButton) -> some View {
        switch state {
        case .pause(let enabled):
            capsule("Pause", color: .orange, action: pad.pause)
                .disabled(!enabled)
        case .starting(let secondsLeft):
            capsule(secondsLeft.map { "Starting \($0)" } ?? "Starting", color: .gray, action: pad.pause)
        case .start:
            capsule("Start", color: .green, action: pad.start)
        case .paused:
            HStack {
                capsule("Continue", color: .green, action: pad.start)
                capsule("Stop", color: .red, action: pad.end)
            }
        case .stopping:
            capsule("Stopping", color: .gray) {}
                .disabled(true)
        }
    }

    private func capsule(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(CapsuleButtonStyle(color: color))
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

    private func stat(_ title: String, _ value: String?) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "–").font(.title3.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }

    private static func time(_ seconds: Int) -> String {
        let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}

/// The bordered prominent style loses its tint in a menu bar panel, so the main button draws its own color.
private struct CapsuleButtonStyle: ButtonStyle {
    let color: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(color.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

private struct PointerOnHover: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.pointerStyle(isEnabled ? .link : nil)
    }
}

extension View {
    func pointerOnHover() -> some View {
        modifier(PointerOnHover())
    }
}
