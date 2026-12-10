import Charts
import SwiftUI
import WalkbarCore

/// The content of the Walks window: the list of walks on the left, the selected walk on the right.
struct WalkHistoryView: View {
    let walks: [HistoryWalk]
    @Binding var selection: Instant?
    /// The speed over time of the selected walk.
    let points: [SpeedPoint]
    let openLogFolder: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(walks, selection: $selection) { walk in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(walk.isCurrent ? "Now" : day(walk.line)), \(time(walk.line.startedAt))")
                        Text("\(StageInput.text(seconds: walk.line.seconds)) · \(String(format: "%.2f km", walk.line.distanceKm))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                }
                Divider()
                moreMenu
            }
            .frame(width: 220)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var moreMenu: some View {
        HStack {
            Menu {
                Button("Open log folder", action: openLogFolder)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More")
            Spacer()
        }
        .padding(8)
    }

    @ViewBuilder
    private var detail: some View {
        if let walk = walks.first(where: { $0.id == selection }) {
            WalkDetail(walk: walk, points: points)
        } else {
            Text(walks.isEmpty ? "No walks yet." : "No walk selected")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func day(_ walk: WalkLine) -> String {
        walk.startedAt.date.formatted(dateStyle.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// The app's texts are in English, so a date is too: `Thu 10 Dec`.
private let dateStyle = Date.FormatStyle(locale: Locale(identifier: "en_GB"))

private func time(_ instant: Instant) -> String {
    instant.date.formatted(.dateTime.hour().minute())
}

private struct WalkDetail: View {
    let walk: HistoryWalk
    let points: [SpeedPoint]

    private var line: WalkLine { walk.line }

    private var period: String {
        walk.isCurrent
            ? "Started at \(time(line.startedAt)), in progress"
            : "\(time(line.startedAt))–\(time(line.endedAt))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.startedAt.date.formatted(dateStyle.weekday(.wide).day().month(.wide).year()))
                    .font(.title2.bold())
                Text(period).foregroundStyle(.secondary).monospacedDigit()
            }
            WalkStats(
                seconds: line.seconds, distanceKm: line.distanceKm, steps: line.steps, kcal: line.kcal.map(Double.init)
            )
            SpeedChart(points: points, minutes: line.endedAt.seconds(since: line.startedAt) / 60)
            VStack(spacing: 6) {
                fact("Average speed") { Text(String(format: "%.1f km/h", line.averageKmh)) }
                fact("Top speed") { Text(line.maxKmh.map { String(format: "%.1f km/h", $0) } ?? "–") }
                fact("Pauses") { Text(line.pausesText) }
                fact("Workout") { Text(line.workout?.name ?? "None") }
                fact("Garmin Connect") {
                    if let garmin = line.garmin {
                        Link("Open activity", destination: garmin.url).pointerOnHover()
                    } else {
                        Text("Not sent")
                    }
                }
            }
            .monospacedDigit()
        }
        .padding(16)
    }

    private func fact(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        VStack(spacing: 6) {
            Divider()
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                value()
            }
        }
    }
}

/// The measured speed over the clock time of a walk. The speed holds from one point to the next.
private struct SpeedChart: View {
    let points: [SpeedPoint]
    let minutes: Double

    var body: some View {
        // Two speed changes can fall in one second, so the time of a point does not identify it.
        Chart(points.indices, id: \.self) { index in
            let point = points[index]
            AreaMark(
                x: .value("Minutes", point.minutes), yStart: .value("km/h", 0), yEnd: .value("km/h", point.kmh)
            )
                .interpolationMethod(.stepEnd)
                .foregroundStyle(Color.accentColor.opacity(0.25))
            LineMark(x: .value("Minutes", point.minutes), y: .value("km/h", point.kmh))
                .interpolationMethod(.stepEnd)
                .foregroundStyle(Color.accentColor)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartXScale(domain: 0...max(1, minutes))
        .chartYScale(domain: 0...SpeedControl.maxKmh)
        .chartYAxis { AxisMarks(position: .leading, values: [0, 2, 4, 6]) }
        .chartXAxisLabel("min")
        .frame(minHeight: 90, maxHeight: 200)
    }
}
