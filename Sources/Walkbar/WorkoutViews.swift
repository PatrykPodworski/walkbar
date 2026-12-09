import Charts
import SwiftUI
import WalkbarCore

/// Speed over planned time, one step per stage, with an optional marker at now.
struct StageChart: View {
    private struct Step {
        let start: Double
        let end: Double
        let kmh: Double
    }

    let stages: [Stage]
    let markerMinutes: Double?

    private var steps: [Step] {
        var start = 0.0
        return stages.map { stage in
            let end = start + stage.plannedSeconds / 60
            defer { start = end }
            return Step(start: start, end: end, kmh: min(SpeedControl.maxKmh, max(0, stage.kmh ?? 0)))
        }
    }

    var body: some View {
        let steps = steps
        let total = max(1, steps.last?.end ?? 0)
        Chart {
            ForEach(steps.indices, id: \.self) { index in
                let step = steps[index]
                RectangleMark(
                    xStart: .value("Start", step.start), xEnd: .value("End", step.end),
                    yStart: .value("km/h", 0), yEnd: .value("km/h", step.kmh)
                )
                .foregroundStyle(Color.accentColor.opacity(0.25))
                RuleMark(xStart: .value("Start", step.start), xEnd: .value("End", step.end), y: .value("km/h", step.kmh))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let markerMinutes {
                RuleMark(x: .value("Now", markerMinutes))
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartXScale(domain: 0...total)
        .chartYScale(domain: 0...SpeedControl.maxKmh)
        .chartYAxis { AxisMarks(position: .leading, values: [0, 2, 4, 6]) }
        .chartXAxisLabel("min")
        .frame(height: 90)
    }
}

/// The workout part of the panel: the name, the chart, the current stage and the time left.
struct WorkoutLiveView: View {
    let progress: WorkoutProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(progress.name).font(.headline)
            StageChart(stages: progress.stages, markerMinutes: progress.markerMinutes)
            Text(progress.stageText).monospacedDigit()
            Text(progress.totalText).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EndWorkoutButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text("End workout").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .pointerOnHover()
            .focusable(false)
    }
}

/// The content of the Workouts window: the list of files on the left, the selected workout on the right.
struct WorkoutEditor: View {
    let entries: [WorkoutEntry]
    @Binding var selection: String?
    let message: String?
    let save: (Workout, String) -> Void
    /// Takes the file and the new name, and returns the file the workout has now.
    let rename: (String, String) -> String
    let create: () -> Void
    let duplicate: (String) -> Void
    let delete: (String) -> Void

    private var selected: WorkoutEntry? {
        entries.first { $0.file == selection }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                            if let error = entry.error {
                                Text(error).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tag(entry.file)
                    }
                }
                Divider()
                listButtons
            }
            .frame(width: 220)
            Divider()
            VStack(spacing: 0) {
                detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if let message {
                    Text(message).font(.caption).foregroundStyle(.red).padding(8)
                }
            }
        }
    }

    private var listButtons: some View {
        HStack(spacing: 12) {
            Button(action: create) { Image(systemName: "plus") }
                .accessibilityLabel("New workout")
            Button { selection.map(duplicate) } label: { Image(systemName: "plus.square.on.square") }
                .accessibilityLabel("Duplicate")
                .disabled(selected?.runnable == nil)
            Button { selection.map(delete) } label: { Image(systemName: "trash") }
                .accessibilityLabel("Delete")
                .disabled(selected == nil)
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(8)
    }

    @ViewBuilder
    private var detail: some View {
        if let entry = selected {
            switch entry.result {
            case .success(let workout):
                WorkoutForm(file: entry.file, workout: workout, save: save, rename: renameFile)
                    .id(entry.file)
            case .failure(let error):
                VStack(alignment: .leading, spacing: 10) {
                    Text(entry.file).font(.title3)
                    Text(error.message).foregroundStyle(.red)
                    Button("Delete") { delete(entry.file) }
                }
                .padding(16)
            }
        } else {
            Text(entries.isEmpty ? "No workouts. Press + to make one." : "No workout selected")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// A click on another workout can blur the name field after the selection has moved.
    private func renameFile(_ file: String, name: String) {
        let renamed = rename(file, name)
        if selection == file {
            selection = renamed
        }
    }
}

/// The texts of one stage row. `isDistance` is nil for a file that sets both lengths or neither.
private struct StageDraft: Identifiable, Equatable {
    let id = UUID()
    var kmh: String
    var isDistance: Bool?
    var length: String

    init(kmh: String, isDistance: Bool?, length: String) {
        self.kmh = kmh
        self.isDistance = isDistance
        self.length = length
    }

    /// Shows the file's own numbers, so that a value that breaks a check stays visible with its error.
    init(_ stage: Stage) {
        kmh = stage.kmh.map { "\($0)" } ?? ""
        switch stage.length {
        case .seconds(let seconds):
            isDistance = false
            length = seconds > 0 ? StageInput.text(seconds: seconds) : ""
        case .distanceKm(let km):
            isDistance = true
            length = km > 0 ? "\(km)" : ""
        case nil:
            isDistance = nil
            length = ""
        }
    }

    /// A text that is not a value fails the field's check, with the field's error.
    var stage: Stage {
        let length: StageLength? = switch isDistance {
        case false?: .seconds(StageInput.seconds(self.length) ?? 0)
        case true?: .distanceKm(StageInput.number(self.length) ?? 0)
        case nil: nil
        }
        return Stage(kmh: StageInput.number(kmh), length: length)
    }

    func copy() -> StageDraft {
        StageDraft(kmh: kmh, isDistance: isDistance, length: length)
    }

    /// A switch between time and distance keeps the planned time.
    mutating func switchLength(toDistance: Bool) {
        let kmh = StageInput.number(kmh) ?? 0
        if toDistance {
            let seconds = StageInput.seconds(length)
            length = seconds.flatMap { kmh > 0 ? StageInput.text(km: (Double($0) / 3600 * kmh * 100).rounded() / 100) : nil }
                ?? "1.0"
        } else {
            let km = StageInput.number(length)
            length = km.flatMap { kmh > 0 && $0 > 0 ? StageInput.text(seconds: Int(($0 / kmh * 3600).rounded())) : nil }
                ?? "10:00"
        }
        isDistance = toDistance
    }
}

/// The selected workout. Each change after which the whole workout passes the checks goes to its file at once.
private struct WorkoutForm: View {
    private enum Field: Hashable {
        case name
        case length(UUID)
    }

    let file: String
    let workout: Workout
    let save: (Workout, String) -> Void
    let rename: (String, String) -> Void

    @State private var name: String
    @State private var stages: [StageDraft]
    /// The workout in the file, as far as this form knows.
    @State private var stored: Workout
    @FocusState private var focus: Field?
    /// The name field has had focus since the last rename.
    @State private var editsName = false

    init(
        file: String, workout: Workout, save: @escaping (Workout, String) -> Void,
        rename: @escaping (String, String) -> Void
    ) {
        self.file = file
        self.workout = workout
        self.save = save
        self.rename = rename
        _name = State(initialValue: workout.name)
        _stages = State(initialValue: workout.stages.map(StageDraft.init))
        _stored = State(initialValue: workout)
    }

    private var draft: Workout {
        Workout(name: name, stages: stages.map(\.stage))
    }

    var body: some View {
        let problems = draft.problems
        VStack(alignment: .leading, spacing: 10) {
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .font(.title3)
                .focused($focus, equals: .name)
                .onSubmit(renameFile)
            problem(problems[.name])
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach($stages) { $stage in
                        stageRow($stage, index: stages.firstIndex { $0.id == stage.id } ?? 0, problems: problems)
                    }
                }
            }
            Button("Add stage") {
                if let last = stages.last {
                    stages.append(last.copy())
                }
            }
            StageChart(stages: draft.stages, markerMinutes: nil)
        }
        .padding(16)
        .onChange(of: draft) { _, edited in
            guard edited.firstError == nil, edited != stored else { return }
            stored = edited
            save(edited, file)
        }
        .onChange(of: workout) { _, onDisk in
            guard onDisk != stored else { return }
            stored = onDisk
            guard onDisk != draft else { return }
            name = onDisk.name
            stages = onDisk.stages.map(StageDraft.init)
        }
        .onChange(of: focus) { left, entered in
            if entered == .name {
                editsName = true
            }
            switch left {
            case .length(let id)?: formatLength(id)
            case .name?: renameFile()
            case nil: break
            }
        }
        // A click on another workout or a close of the window can remove the form before the focus
        // change reaches it.
        .onDisappear {
            if editsName {
                renameFile()
            }
        }
    }

    private func stageRow(_ stage: Binding<StageDraft>, index: Int, problems: [StageField: String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                TextField("km/h", text: stage.kmh)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 52)
                Text("km/h").foregroundStyle(.secondary)
                Picker("Length", selection: lengthKind(stage)) {
                    Text("Time").tag(Bool?.some(false))
                    Text("Distance").tag(Bool?.some(true))
                }
                .labelsHidden()
                .frame(width: 96)
                TextField(stage.wrappedValue.isDistance == true ? "km" : "m:ss", text: stage.length)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .focused($focus, equals: .length(stage.wrappedValue.id))
                    .onSubmit { formatLength(stage.wrappedValue.id) }
                Text(stage.wrappedValue.isDistance == true ? "km" : "")
                    .foregroundStyle(.secondary)
                    .frame(width: 20, alignment: .leading)
                Spacer()
                rowButton("chevron.up", "Move stage \(index + 1) up", disabled: index == 0) {
                    stages.swapAt(index, index - 1)
                }
                rowButton("chevron.down", "Move stage \(index + 1) down", disabled: index == stages.count - 1) {
                    stages.swapAt(index, index + 1)
                }
                rowButton("minus.circle", "Remove stage \(index + 1)", disabled: stages.count == 1) {
                    stages.remove(at: index)
                }
            }
            Group {
                problem(problems[.kmh(index)])
                problem(problems[.length(index)])
            }
            .padding(.leading, 24)
        }
    }

    private func lengthKind(_ stage: Binding<StageDraft>) -> Binding<Bool?> {
        Binding {
            stage.wrappedValue.isDistance
        } set: { kind in
            guard let kind, kind != stage.wrappedValue.isDistance else { return }
            stage.wrappedValue.switchLength(toDistance: kind)
        }
    }

    private func rowButton(_ symbol: String, _ label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .disabled(disabled)
            .accessibilityLabel(label)
    }

    @ViewBuilder
    private func problem(_ text: String?) -> some View {
        if let text {
            Text(text).font(.caption).foregroundStyle(.red)
        }
    }

    /// The file follows only a form that is all in the file, so that a rename, which builds the form
    /// again from the file, loses no typed value.
    private func renameFile() {
        guard draft == stored else { return }
        editsName = false
        rename(file, name)
    }

    /// A typed time shows as `m:ss` once the field is left.
    private func formatLength(_ id: UUID) {
        guard let index = stages.firstIndex(where: { $0.id == id }), stages[index].isDistance == false,
              let seconds = StageInput.seconds(stages[index].length)
        else { return }
        stages[index].length = StageInput.text(seconds: seconds)
    }
}
