import AppKit
import CoreBluetooth
import WalkbarCore

/// The Bluetooth link to the pad, its last status and the commands of the panel.
@MainActor
final class Pad: NSObject, ObservableObject {
    static let logFolder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Walkbar")
    static let logPath = logFolder.appendingPathComponent("walks.jsonl")

    /// Moves the log folder of the app's former name to `logFolder`, so the walk log stays.
    /// Returns the error of a failed move.
    static func moveFormerLogFolder() -> Error? {
        let files = FileManager.default
        let former = logFolder.deletingLastPathComponent().appendingPathComponent("WalkingPad")
        guard files.fileExists(atPath: former.path), !files.fileExists(atPath: logFolder.path) else { return nil }
        do {
            try files.moveItem(at: former, to: logFolder)
            return nil
        } catch {
            return error
        }
    }

    @Published private(set) var status: Status?
    @Published private(set) var button = MainButton.pause(enabled: false)
    @Published private(set) var endFailed = false
    @Published private(set) var bluetoothMessage: String?
    @Published private(set) var logMessage: String?
    @Published private(set) var kcal: Double?
    @Published private(set) var garminMessage: String?
    @Published private(set) var workout: WorkoutRun?

    private static let service = CBUUID(string: "FE00")
    private static let notifyCharacteristic = CBUUID(string: "FE01")
    private static let writeCharacteristic = CBUUID(string: "FE02")
    private static let deviceInformationService = CBUUID(string: "180A")
    private static let deviceInformation: [(name: String, uuid: CBUUID)] = [
        ("manufacturer", CBUUID(string: "2A29")),
        ("model", CBUUID(string: "2A24")),
        ("hardware", CBUUID(string: "2A27")),
        ("software", CBUUID(string: "2A28")),
    ]
    /// The pad drops a command that arrives sooner than this after the previous one.
    private static let commandGapSeconds = 0.69
    private static let pollSeconds = 1.0

    private let recorder: WalkRecorder
    private let moveMessage: String?
    private var control = SpeedControl()
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writer: CBCharacteristic?
    private var queue: [[UInt8]] = []
    private var lastWrite = Date.distantPast
    private var writeTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var buttonTask: Task<Void, Never>?
    private var device: [String: String] = [:]
    private var activity: NSObjectProtocol?
    private var garminSync: GarminSync!
    private var linkNotices = LinkNotices()
    private var noticeTask: Task<Void, Never>?
    private let notifier = Notifier()

    override init() {
        moveMessage = Pad.moveFormerLogFolder().map { "Walk log: \($0.localizedDescription)" }
        recorder = WalkRecorder(path: Pad.logPath)
        recorder.body = BodyMetrics.stored
        super.init()
        logMessage = moveMessage
        garminSync = GarminSync(
            recorder: recorder, logPath: Pad.logPath,
            show: { [weak self] in self?.publish(\.garminMessage, $0) },
            notify: { [weak self] in self?.notifier.post($0) }
        )
        garminSync.start()
        central = CBCentralManager(delegate: self, queue: .main)
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.recorder.flush() }
        }
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
    }

    var currentWalk: WalkLine? { recorder.currentWalk }

    var walkEvents: [Event] { recorder.events }

    func setSpeed(_ kmh: Double) {
        command("speed", kmh)
    }

    /// Start, or Continue of a paused walk. Under a workout, the belt starts at the stage's speed.
    func start() {
        let button = mainButton(at: Date())
        guard button == .start || button == .paused else { return }
        command("start", workout?.currentKmh ?? SpeedControl.startKmh)
    }

    /// The safety rules of Start: no start during a countdown, a pending start, a Stop or the settle time.
    func canStartWorkout(at date: Date) -> Bool {
        guard workout == nil, let status else { return false }
        let button = mainButton(at: date)
        return (status.isRunning && !control.isStarting(now: Instant(date))) || button == .start || button == .paused
    }

    /// Stage 1 starts now on a running belt, or with the start of the belt.
    func startWorkout(_ picked: Workout, file: String) {
        guard canStartWorkout(at: Date()), let status else { return }
        let run = WorkoutRun(workout: picked, file: file, status: status)
        workout = run
        command(status.isRunning ? "stage" : "start", run.currentKmh)
    }

    /// The editor renamed a workout's file. The running workout takes the new name and file, so that
    /// the walk's log line names them.
    func workoutRenamed(file: String, to renamed: String, name: String) {
        guard var run = workout, run.file == file else { return }
        run.rename(name: name, file: renamed)
        workout = run
        recorder.update(workout: run)
    }

    /// Ends the workout and leaves the belt as it is.
    func endWorkout() {
        guard var run = workout else { return }
        run.end()
        finish(run)
    }

    private func mainButton(at date: Date) -> MainButton {
        control.mainButton(status: status, now: Instant(date))
    }

    /// Publishes the button's state now, and again when it changes with time alone.
    private func refreshButton() {
        let now = Date()
        publish(\.button, mainButton(at: now))
        publish(\.endFailed, control.endFailed(now: Instant(now)))
        buttonTask?.cancel()
        buttonTask = control.nextButtonChange(after: Instant(now)).map { next in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(next.date.timeIntervalSince(now)))
                guard !Task.isCancelled else { return }
                self?.refreshButton()
            }
        }
    }

    /// A `@Published` value redraws the views on every write, also of an equal value.
    private func publish<Value: Equatable>(_ property: ReferenceWritableKeyPath<Pad, Value>, _ value: Value) {
        if self[keyPath: property] != value {
            self[keyPath: property] = value
        }
    }

    func pause() {
        queue.removeAll()
        command("stop", 0)
    }

    /// Switches the pad to standby, so that its next start resets the counters.
    func end() {
        guard let status else { return }
        let now = Date()
        let frames = control.end(status: status, now: Instant(now))
        guard !frames.isEmpty else { return }
        recorder.command(at: now, name: "end", kmh: 0)
        frames.forEach(send)
        refreshButton()
        endWorkout()
    }

    func nudge(_ delta: Double) {
        let now = Date()
        guard let status, let nudge = control.nudge(delta, status: status, now: Instant(now)) else { return }
        recorder.command(at: now, name: "nudge", kmh: nudge.kmh)
        workout?.commandSent(now: Instant(now))
        nudge.frames.forEach(send)
        refreshButton()
    }

    private func command(_ name: String, _ kmh: Double) {
        guard let status else { return }
        let now = Date()
        let frames = control.setSpeed(kmh, status: status, now: Instant(now))
        recorder.command(at: now, name: name, kmh: kmh)
        workout?.commandSent(now: Instant(now))
        frames.forEach(send)
        refreshButton()
    }

    private func received(_ frame: [UInt8]) {
        guard let status = Status(frame: frame) else { return }
        let now = Date()
        publish(\.status, status)
        recorder.record(status, frame: frame, at: now)
        publish(\.kcal, recorder.currentKcal())
        let frames = control.statusReceived(status, now: Instant(now))
        if !frames.isEmpty {
            workout?.commandSent(now: Instant(now))
        }
        frames.forEach(send)
        refreshButton()
        // After `recorder.record`, which clears the workout key when a new walk starts.
        runWorkout(status, at: now)
        publish(\.logMessage, recorder.lastError.map { "Walk log: \($0.localizedDescription)" } ?? moveMessage)
    }

    private func runWorkout(_ status: Status, at now: Date) {
        guard var run = workout else { return }
        let actions = run.statusReceived(status, now: Instant(now))
        workout = run
        for action in actions {
            switch action {
            case .setSpeed(let kmh, let name): command(name, kmh)
            case .pause: pause()
            case .notify(let notice): notifier.post(notice)
            case .ended: break
            }
        }
        recorder.update(workout: run)
        if run.ended != nil {
            workout = nil
        }
    }

    private func finish(_ run: WorkoutRun) {
        recorder.update(workout: run)
        workout = nil
    }

    private func settingsChanged() {
        let body = BodyMetrics.stored
        if body != recorder.body {
            recorder.body = body
            kcal = recorder.currentKcal()
        }
        Task { await garminSync.sync() }
    }

    private func linkReady() {
        linkChanged(up: true)
        // Without an activity, App Nap delays the timers of an app that has no window.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Polls the pad every second"
        )
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(for: .seconds(Pad.pollSeconds))
            }
        }
    }

    private func linkLost() {
        linkChanged(up: false)
        pollTask?.cancel()
        pollTask = nil
        writeTask?.cancel()
        writeTask = nil
        queue.removeAll()
        writer = nil
        status = nil
        kcal = nil
        control.linkLost()
        refreshButton()
        recorder.linkLost(at: Date())
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    private func linkChanged(up: Bool) {
        guard linkNotices.linkChanged(up: up, now: Instant(Date())) else { return }
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(LinkNotices.settleSeconds))
            guard !Task.isCancelled, let self, let notice = self.linkNotices.due(now: Instant(Date())) else { return }
            self.notifier.post(notice)
        }
    }

    private func poll() {
        if queue.isEmpty {
            send(Frame.askStatus)
        }
    }

    private func send(_ frame: [UInt8]) {
        queue.append(frame)
        guard writeTask == nil else { return }
        writeTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.queue.isEmpty {
                let wait = Pad.commandGapSeconds - Date().timeIntervalSince(self.lastWrite)
                if wait > 0 {
                    try? await Task.sleep(for: .seconds(wait))
                }
                guard !Task.isCancelled, let peripheral = self.peripheral, let writer = self.writer,
                      !self.queue.isEmpty
                else { break }
                peripheral.writeValue(Data(self.queue.removeFirst()), for: writer, type: .withoutResponse)
                self.lastWrite = Date()
            }
            if !Task.isCancelled {
                self?.writeTask = nil
            }
        }
    }
}

extension Pad: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            bluetoothMessage = nil
            central.scanForPeripherals(withServices: [Pad.service])
            return
        }
        switch central.state {
        case .unauthorized: bluetoothMessage = "Bluetooth is not allowed for Walkbar. Allow it in System Settings > Privacy & Security > Bluetooth."
        case .poweredOff: bluetoothMessage = "Bluetooth is off."
        case .unsupported: bluetoothMessage = "This Mac has no Bluetooth Low Energy."
        default: bluetoothMessage = nil
        }
        peripheral = nil
        linkLost()
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        guard self.peripheral == nil else { return }
        self.peripheral = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Pad.service, Pad.deviceInformationService])
    }

    // A connect request has no timeout, so it waits until the pad is in range again.
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        linkLost()
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        linkLost()
        central.connect(peripheral)
    }
}

extension Pad: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == Pad.notifyCharacteristic {
                peripheral.setNotifyValue(true, for: characteristic)
            } else if characteristic.uuid == Pad.writeCharacteristic {
                writer = characteristic
                linkReady()
            } else if Pad.deviceInformation.contains(where: { $0.uuid == characteristic.uuid }) {
                peripheral.readValue(for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let value = characteristic.value else { return }
        if characteristic.uuid == Pad.notifyCharacteristic {
            received([UInt8](value))
        } else if let entry = Pad.deviceInformation.first(where: { $0.uuid == characteristic.uuid }) {
            device[entry.name] = String(decoding: value, as: UTF8.self).trimmingCharacters(in: ["\0", " "])
            recorder.setDevice(Pad.deviceInformation.compactMap { entry in
                device[entry.name].map { (entry.name, $0) }
            })
        }
    }
}
