import AppKit
import CoreBluetooth
import WalkbarCore

/// The Bluetooth link to the pad, its last status and the commands of the panel.
@MainActor
final class Pad: NSObject, ObservableObject {
    static let logFolder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Walkbar")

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
    @Published private(set) var isStarting = false
    @Published private(set) var bluetoothMessage: String?
    @Published private(set) var logMessage: String?
    @Published private(set) var kcal: Double?
    @Published private(set) var garminMessage: String?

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
    private var device: [String: String] = [:]
    private var activity: NSObjectProtocol?
    private var garminSync: GarminSync!
    private var linkNotices = LinkNotices()
    private var noticeTask: Task<Void, Never>?
    private let notifier = Notifier()

    override init() {
        moveMessage = Pad.moveFormerLogFolder().map { "Walk log: \($0.localizedDescription)" }
        let logPath = Pad.logFolder.appendingPathComponent("walks.jsonl")
        recorder = WalkRecorder(path: logPath)
        recorder.body = BodyMetrics.stored
        super.init()
        logMessage = moveMessage
        garminSync = GarminSync(
            recorder: recorder, logPath: logPath,
            show: { [weak self] in self?.garminMessage = $0 },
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

    func setSpeed(_ kmh: Double) {
        command("speed", kmh)
    }

    /// Start, or Continue of a paused walk.
    func start() {
        let button = mainButton(at: Date())
        guard button == .start || button == .paused else { return }
        command("start", SpeedControl.startKmh)
    }

    func mainButton(at date: Date) -> MainButton {
        control.mainButton(status: status, now: Instant(date))
    }

    func endFailed(at date: Date) -> Bool {
        control.endFailed(now: Instant(date))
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
    }

    func nudge(_ delta: Double) {
        let now = Date()
        guard let status, let nudge = control.nudge(delta, status: status, now: Instant(now)) else { return }
        recorder.command(at: now, name: "nudge", kmh: nudge.kmh)
        nudge.frames.forEach(send)
    }

    private func command(_ name: String, _ kmh: Double) {
        guard let status else { return }
        let now = Date()
        let frames = control.setSpeed(kmh, status: status, now: Instant(now))
        recorder.command(at: now, name: name, kmh: kmh)
        frames.forEach(send)
        isStarting = control.isStarting(now: Instant(now))
    }

    private func received(_ frame: [UInt8]) {
        guard let status = Status(frame: frame) else { return }
        let now = Date()
        self.status = status
        recorder.record(status, frame: frame, at: now)
        kcal = recorder.currentKcal()
        control.statusReceived(status, now: Instant(now)).forEach(send)
        isStarting = control.isStarting(now: Instant(now))
        logMessage = recorder.lastError.map { "Walk log: \($0.localizedDescription)" } ?? moveMessage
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
        isStarting = false
        control.linkLost()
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
