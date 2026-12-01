import SwiftUI
import WalkbarCore

/// A body value in `UserDefaults.standard`. A stored value outside the range counts as not set.
struct BodyField {
    static let height = BodyField(
        title: "Height", key: "heightM", unit: "m", range: 1.0...2.5, rangeMessage: "Enter 1.00–2.50 m"
    )
    static let weight = BodyField(
        title: "Weight", key: "weightKg", unit: "kg", range: 30...300, rangeMessage: "Enter 30–300 kg"
    )

    let title: String
    let key: String
    let unit: String
    let range: ClosedRange<Double>
    let rangeMessage: String

    var stored: Double? {
        guard let value = UserDefaults.standard.object(forKey: key) as? Double, range.contains(value) else { return nil }
        return value
    }

    /// Accepts a comma or a point as the decimal separator.
    func value(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
            .flatMap { range.contains($0) ? $0 : nil }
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
        _text = State(initialValue: field.stored.map { $0.formatted(.number.grouping(.never)) } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(field.title).frame(width: 56, alignment: .leading)
                TextField(field.title, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                Text(field.unit).foregroundStyle(.secondary).frame(width: 20, alignment: .leading)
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
