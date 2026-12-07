import SwiftUI
import WalkbarCore

/// A body value in `UserDefaults.standard`. A stored value outside the range counts as not set.
struct BodyField {
    static let height = BodyField(
        title: "Height", key: "heightM", unit: "cm", input: .heightCm, rangeMessage: "Enter 100–250 cm"
    )
    static let weight = BodyField(
        title: "Weight", key: "weightKg", unit: "kg", input: .weightKg, rangeMessage: "Enter 30–300 kg"
    )

    let title: String
    let key: String
    let unit: String
    let input: BodyInput
    let rangeMessage: String

    var stored: Double? {
        guard let value = UserDefaults.standard.object(forKey: key) as? Double, input.holds(value) else { return nil }
        return value
    }

    func value(_ text: String) -> Double? {
        input.stored(text)
    }

    /// Removes the stored value for an empty text, and keeps it for a text out of the range.
    func save(_ text: String) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let value = value(text) {
            UserDefaults.standard.set(value, forKey: key)
        }
    }
}

extension BodyMetrics {
    static var stored: BodyMetrics? {
        guard let heightM = BodyField.height.stored, let weightKg = BodyField.weight.stored else { return nil }
        return BodyMetrics(heightM: heightM, weightKg: weightKg)
    }
}

struct SettingsView: View {
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.headline)

            BodyFieldRow(field: .height)
            BodyFieldRow(field: .weight)

            Text("Used for the calories estimate. Stored only on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            MenuBarSection()

            Divider()

            GarminSection()

            Divider()

            HStack {
                Spacer()
                Button("Done", action: done)
                    .pointerOnHover()
            }
        }
    }
}

/// The `UserDefaults.standard` keys of the menu bar toggles.
enum MenuBarKey {
    static let icon = "menuBarIcon"
    static let speed = "menuBarSpeed"
    static let duration = "menuBarDuration"
    static let distance = "menuBarDistance"
    static let calories = "menuBarCalories"
    static let steps = "menuBarSteps"
    static let stageLeft = "menuBarStageLeft"
    static let order = "menuBarOrder"
    static let units = "menuBarUnits"
}

private struct MenuBarSection: View {
    @AppStorage(MenuBarKey.icon) private var icon = MenuBarItem().icon
    @AppStorage(MenuBarKey.speed) private var speed = MenuBarItem().speed
    @AppStorage(MenuBarKey.duration) private var duration = MenuBarItem().duration
    @AppStorage(MenuBarKey.distance) private var distance = MenuBarItem().distance
    @AppStorage(MenuBarKey.calories) private var calories = MenuBarItem().calories
    @AppStorage(MenuBarKey.steps) private var steps = MenuBarItem().steps
    @AppStorage(MenuBarKey.stageLeft) private var stageLeft = MenuBarItem().stageLeft
    @AppStorage(MenuBarKey.order) private var storedOrder = MenuBarItem.stored(order: MenuBarItem().order)
    @AppStorage(MenuBarKey.units) private var units = MenuBarItem().units

    private var order: [MenuBarPart] { MenuBarItem.order(stored: storedOrder) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Menu bar").font(.subheadline.weight(.semibold))
            Toggle("Icon", isOn: $icon).pointerOnHover()
            ForEach(order, id: \.self) { part in
                HStack {
                    Toggle(part.title, isOn: isOn(part)).pointerOnHover()
                    Spacer()
                    moveButton(part, by: -1)
                    moveButton(part, by: 1)
                }
            }
            Toggle("Units", isOn: $units).pointerOnHover()
            Text(
                "The numbers show while the belt runs. The icon shows when no number does. The arrows change the order. Stage left shows only during a workout."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func isOn(_ part: MenuBarPart) -> Binding<Bool> {
        switch part {
        case .speed: $speed
        case .duration: $duration
        case .distance: $distance
        case .calories: $calories
        case .steps: $steps
        case .stageLeft: $stageLeft
        }
    }

    private func moveButton(_ part: MenuBarPart, by offset: Int) -> some View {
        let moved = MenuBarItem.moved(part, by: offset, in: order)
        let direction = offset < 0 ? "up" : "down"
        return Button {
            storedOrder = MenuBarItem.stored(order: moved)
        } label: {
            Image(systemName: "chevron.\(direction)")
        }
        .buttonStyle(.borderless)
        .pointerOnHover()
        .disabled(moved == order)
        .accessibilityLabel("Move \(part.title) \(direction)")
    }
}

private extension MenuBarPart {
    var title: String {
        switch self {
        case .speed: "Speed"
        case .duration: "Duration"
        case .distance: "Distance"
        case .calories: "Calories"
        case .steps: "Steps"
        case .stageLeft: "Stage left"
        }
    }
}

private struct GarminSection: View {
    static let installMessage =
        "garmin-cli not found. Install it: uv tool install git+https://github.com/PatrykPodworski/garmin-cli"

    @State private var isOn = GarminSetting.pushSince != nil
    @State private var isLooking = true
    @State private var garmin: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Garmin Connect").font(.subheadline.weight(.semibold))
            Toggle("Push finished walks to Garmin Connect", isOn: $isOn)
                .pointerOnHover()
            if !isLooking {
                Text(garmin?.path ?? GarminSection.installMessage)
                    .font(.caption)
                    .foregroundStyle(garmin == nil ? .red : .secondary)
                    .textSelection(.enabled)
            }
        }
        .onChange(of: isOn) { GarminSetting.set(isOn) }
        .task {
            garmin = await GarminCLI.find()
            isLooking = false
        }
    }
}

private struct BodyFieldRow: View {
    let field: BodyField
    @State private var text: String

    init(field: BodyField) {
        self.field = field
        _text = State(initialValue: field.stored.map(field.input.text) ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(field.title).frame(width: 56, alignment: .leading)
                TextField(field.title, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                Text(field.unit).foregroundStyle(.secondary).frame(width: 26, alignment: .leading)
            }
            if !text.trimmingCharacters(in: .whitespaces).isEmpty, field.value(text) == nil {
                Text(field.rangeMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.leading, 64)
            }
        }
        .onChange(of: text) { field.save(text) }
    }
}
