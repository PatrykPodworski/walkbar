import SwiftUI
import WalkbarCore

/// The panel's header: the app name and the state label.
struct PanelHeader: View {
    let text: String
    let color: Color

    var body: some View {
        HStack {
            Text("Walkbar").font(.headline)
            Spacer()
            Text(text).foregroundStyle(color)
        }
    }
}

/// The reported speed in big digits.
struct SpeedReadout: View {
    let status: Status?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(status.map { StageInput.text(kmh: $0.speedKmh) } ?? "–")
                .font(.system(size: 64, weight: .bold).monospacedDigit())
            Text("km/h").foregroundStyle(.secondary)
        }
    }
}

/// Time, distance, steps and calories of the walk.
struct WalkStats: View {
    let seconds: Int?
    let distanceKm: Double?
    let steps: Int?
    let kcal: Double?

    var body: some View {
        HStack {
            stat("Time", seconds.map(StageInput.text(seconds:)))
            stat("Distance", distanceKm.map { String(format: "%.2f km", $0) })
            stat("Steps", steps.map(String.init))
            stat("kcal", kcal.map { String(Int($0.rounded())) })
        }
    }

    private func stat(_ title: String, _ value: String?) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "–").font(.title3.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }
}

/// Pause, the countdown of a start, Start, Continue and Stop, or the wait for a Stop.
struct MainButtonView: View {
    let state: MainButton
    let start: () -> Void
    let pause: () -> Void
    let end: () -> Void

    var body: some View {
        switch state {
        case .pause(let enabled):
            capsule("Pause", color: .orange, action: pause)
                .disabled(!enabled)
        case .starting(let secondsLeft):
            capsule(secondsLeft.map { "Starting \($0)" } ?? "Starting", color: .gray, action: pause)
        case .start:
            capsule("Start", color: .green, action: start)
        case .paused:
            HStack {
                capsule("Continue", color: .green, action: start)
                capsule("Stop", color: .red, action: end)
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
}
