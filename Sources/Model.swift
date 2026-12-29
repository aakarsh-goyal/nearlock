import AppKit
import CoreBluetooth
import Observation
import ServiceManagement
import UserNotifications

struct Activity: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var text: String
    var symbol: String
}

struct SignalPoint: Identifiable {
    let id: Int
    let value: Int
}

enum Page: String, CaseIterable, Identifiable {
    case home = "Home", device = "My Device", distance = "Distance & Timing", behaviour = "Behaviour",
         activity = "Activity", setup = "Setup & Help"
    var id: Self { self }  // must match the sidebar selection type, or rows cannot be clicked
    var symbol: String {
        switch self {
        case .home: "house"
        case .device: "iphone.radiowaves.left.and.right"
        case .distance: "ruler"
        case .behaviour: "slider.horizontal.3"
        case .activity: "clock.arrow.circlepath"
        case .setup: "checklist"
        }
    }
}

@MainActor @Observable
final class Model {
    static let shared = Model()

    // Settings
    var deviceID: UUID? { didSet { save("device", deviceID?.uuidString); engine.reset(); signal = nil; points = []; radio.monitor(deviceID) } }
    var deviceName: String { didSet { save("deviceName", deviceName) } }
    var unlockRSSI: Int { didSet { save("unlockRSSI", unlockRSSI); configure() } }
    var lockRSSI: Int { didSet { save("lockRSSI", lockRSSI); configure() } }
    var autoLock: Bool { didSet { save("autoLock", autoLock); configure() } }
    var autoUnlock: Bool { didSet { save("autoUnlock", autoUnlock); configure() } }
    var lockDelay: Int { didSet { save("lockDelay", lockDelay); configure() } }
    var signalTimeout: Int { didSet { save("timeout", signalTimeout); configure() } }
    var wakeOnApproach: Bool { didSet { save("wakeOnProximity", wakeOnApproach) } }
    var pauseMedia: Bool { didSet { save("pauseItunes", pauseMedia) } }
    var useScreensaver: Bool { didSet { save("screensaver", useScreensaver) } }
    var displayOff: Bool { didSet { save("sleepDisplay", displayOff) } }
    var stayOpenOnCalls: Bool { didSet { save("stayOpenOnCalls", stayOpenOnCalls) } }
    var notify: Bool { didSet { save("notify", notify); if notify { askNotifications() } } }
    var passiveMode: Bool { didSet { save("passiveMode", passiveMode); radio.passive = passiveMode } }
    var practice: Bool { didSet { save("practice", practice) } }

    // Live state
    var presence: ProximityEngine.Presence = .unknown
    var signal: Int?
    var points: [SignalPoint] = []
    var devices: [FoundDevice] = []
    var bluetooth: CBManagerState = .unknown
    var activity: [Activity] = []
    var pausedUntil: Date?
    var hasPassword = false
    var canType = false
    var page: Page = .home

    @ObservationIgnored private var engine = ProximityEngine()
    @ObservationIgnored let radio = BluetoothMonitor()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var displayAsleep = false
    @ObservationIgnored private var systemAsleep = false
    @ObservationIgnored private var screensaver = false
    @ObservationIgnored private var manualLock = false
    @ObservationIgnored private var unlockTried = false
    @ObservationIgnored private var resumeMedia = false
    @ObservationIgnored private var pointID = 0
    @ObservationIgnored private let prefs = UserDefaults.standard

    private init() {
        let p = UserDefaults.standard
        Model.importBLEUnlock(into: p)
        p.register(defaults: ["unlockRSSI": -60, "lockRSSI": -80, "autoLock": true, "autoUnlock": true, "lockDelay": 5,
                              "timeout": 60, "wakeOnProximity": true])
        deviceID = p.string(forKey: "device").flatMap(UUID.init)
        deviceName = p.string(forKey: "deviceName") ?? ""
        unlockRSSI = p.integer(forKey: "unlockRSSI"); lockRSSI = p.integer(forKey: "lockRSSI")
        autoLock = p.bool(forKey: "autoLock"); autoUnlock = p.bool(forKey: "autoUnlock")
        lockDelay = p.integer(forKey: "lockDelay"); signalTimeout = p.integer(forKey: "timeout")
        wakeOnApproach = p.bool(forKey: "wakeOnProximity"); pauseMedia = p.bool(forKey: "pauseItunes")
        useScreensaver = p.bool(forKey: "screensaver"); displayOff = p.bool(forKey: "sleepDisplay")
        stayOpenOnCalls = p.bool(forKey: "stayOpenOnCalls"); notify = p.bool(forKey: "notify")
        passiveMode = p.bool(forKey: "passiveMode"); practice = p.bool(forKey: "practice")
        if let data = p.data(forKey: "activity"), let list = try? JSONDecoder().decode([Activity].self, from: data) { activity = list }
    }

    /// One-time copy of the old app's choices, so nothing has to be set up twice.
    private static func importBLEUnlock(into p: UserDefaults) {
        guard !p.bool(forKey: "imported") else { return }
        p.set(true, forKey: "imported")
        guard let old = UserDefaults.standard.persistentDomain(forName: "jp.sone.BLEUnlock") else { return }
        for key in ["device", "lockRSSI", "unlockRSSI", "lockDelay", "timeout", "wakeOnProximity", "pauseItunes",
                    "screensaver", "sleepDisplay", "passiveMode"] {
            if let value = old[key] { p.set(value, forKey: key) }
        }
        if let v = old["lockRSSI"] as? Int, v == -100 { p.set(false, forKey: "autoLock"); p.set(-80, forKey: "lockRSSI") }
        if let v = old["unlockRSSI"] as? Int, v == 1 { p.set(false, forKey: "autoUnlock"); p.set(-60, forKey: "unlockRSSI") }
    }

    private func save(_ key: String, _ value: Any?) { prefs.set(value, forKey: key) }

    private func configure() {
        engine.unlockRSSI = unlockRSSI; engine.lockRSSI = lockRSSI
        engine.unlockEnabled = autoUnlock; engine.lockEnabled = autoLock
        engine.lockDelay = TimeInterval(lockDelay); engine.signalTimeout = TimeInterval(signalTimeout)
    }

    func start() {
        configure()
        #if DEMO
        Demo.load(self)  // screenshot build: sample data, no Bluetooth, never locks
        return
        #endif
        refreshPermissions()
        radio.onSample = { [weak self] rssi, _ in MainActor.assumeIsolated { self?.received(rssi) } }
        radio.onDevices = { [weak self] list in MainActor.assumeIsolated { self?.devices = list } }
        radio.onState = { [weak self] state in MainActor.assumeIsolated {
            self?.bluetooth = state
            // Bluetooth being off says nothing about distance, so never lock because of it.
            if state != .poweredOn { self?.engine.reset(); self?.presence = .unknown; self?.signal = nil }
        } }
        radio.passive = passiveMode
        radio.monitor(deviceID)
        radio.start()

        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.displayAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.displayAsleep = false; $0.scheduleUnlock() }
        observe(workspace, NSWorkspace.willSleepNotification) {
            $0.systemAsleep = true
            // Bluetooth scanning only comes back after sleep for a regular app (same workaround as BLEUnlock).
            NSApp.setActivationPolicy(.regular)
        }
        observe(workspace, NSWorkspace.didWakeNotification) { model in
            model.after(1) {
                if !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) { NSApp.setActivationPolicy(.accessory) }
                model.systemAsleep = false; model.displayAsleep = false
                model.engine.resume(at: Date()); model.radio.restartScan(); model.scheduleUnlock()
            }
        }
        let system = DistributedNotificationCenter.default()
        observe(system, .init("com.apple.screenIsLocked")) { $0.unlockTried = false }
        observe(system, .init("com.apple.screenIsUnlocked")) { model in
            model.manualLock = false; model.unlockTried = false
            model.after(1) { model.resumePlayback() }
        }
        observe(system, .init("com.apple.screensaver.didstart")) { $0.screensaver = true }
        observe(system, .init("com.apple.screensaver.didstop")) { $0.screensaver = false }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor (Model) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
    }

    private func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(body) }
    }

    private func received(_ rssi: Int) {
        guard !systemAsleep else { return }
        let event = engine.sample(rssi, at: Date())
        // Publish at most twice a second to keep the interface light.
        if signal == nil || Date().timeIntervalSince(lastPoint) >= 0.5 {
            lastPoint = Date(); signal = engine.smoothed ?? rssi
            pointID += 1
            points.append(SignalPoint(id: pointID, value: signal!))
            if points.count > 80 { points.removeFirst() }
        }
        handle(event)
    }
    @ObservationIgnored private var lastPoint = Date.distantPast

    private func tick() {
        if let until = pausedUntil, until < Date() { pausedUntil = nil }
        guard !systemAsleep, bluetooth == .poweredOn else { return }
        handle(engine.tick(at: Date()))
    }

    private func handle(_ event: ProximityEngine.Event?) {
        if presence != engine.presence { presence = engine.presence }
        switch event {
        case .arrived:
            if wakeOnApproach && displayAsleep && autoUnlock && pausedUntil == nil {
                if practice { log("Practice: would wake the screen", "sun.max") } else { Mac.wakeDisplay() }
            }
            log("\(label) is nearby", "figure.walk.arrival")
            scheduleUnlock()
        case .leftFar, .lostSignal:
            manualLock = false
            signal = engine.smoothed
            autoLockNow(event == .leftFar ? "\(label) moved away" : "Lost the signal from \(label)")
        case nil: break
        }
    }

    var label: String { deviceName.isEmpty ? "Your device" : deviceName }

    private func autoLockNow(_ reason: String) {
        guard pausedUntil == nil else { return }
        if stayOpenOnCalls && Mac.onCall { log("Stayed unlocked: microphone in use", "mic"); return }
        if practice { log("Practice: would lock (\(reason))", "lock"); post("Practice mode", "Nearlock would lock now. \(reason)."); return }
        guard !Mac.screenLocked else { return }
        performLock()
        log("Locked: \(reason)", "lock.fill")
        post("Mac locked", reason)
        runScript(reason.hasPrefix("Lost") ? "lost" : "away")
    }

    private func performLock() {
        if pauseMedia && Mac.mediaPlaying { Mac.pressPlayPause(); resumeMedia = true }
        let locked: Bool
        if useScreensaver { Mac.startScreensaver(); locked = true } else { locked = Mac.lockScreen() }
        if !locked { log("macOS did not lock the screen", "exclamationmark.triangle") }
        if displayOff && !useScreensaver { after(0.5) { Mac.sleepDisplay() } }
    }

    func lockNow() {
        #if DEMO
        return
        #endif
        guard !Mac.screenLocked else { return }
        manualLock = true
        performLock()
        log("Locked by you", "lock.fill")
    }

    private func scheduleUnlock() {
        guard autoUnlock, !practice else {
            if practice && autoUnlock && presence == .near { log("Practice: would unlock if locked", "lock.open") }
            return
        }
        after(0.3) { [weak self] in
            guard let self, self.mayUnlock else { return }
            if self.screensaver { Mac.pressEscape() }
            self.after(0.6) {
                guard self.mayUnlock, Mac.screenLocked else { return }
                guard let password = Password.load() else { self.log("Cannot unlock: password not saved", "exclamationmark.triangle"); return }
                // One attempt per lock, so a changed password can never cause repeated failures.
                self.unlockTried = true
                if Mac.typeAtLockScreen(password) {
                    self.log("Unlocked for you", "lock.open.fill")
                    self.runScript("unlocked")
                }
            }
        }
    }

    private var mayUnlock: Bool {
        autoUnlock && !practice && presence == .near && pausedUntil == nil && !manualLock && !unlockTried
            && !displayAsleep && !systemAsleep && Mac.canType
    }

    private func resumePlayback() {
        guard resumeMedia else { return }
        resumeMedia = false
        if !Mac.mediaPlaying { Mac.pressPlayPause() }
    }

    func pause(hours: Double?) {
        pausedUntil = hours.map { Date().addingTimeInterval($0 * 3600) }
        log(hours == nil ? "Resumed" : "Paused automatic lock and unlock", hours == nil ? "play" : "pause")
    }

    func choose(_ device: FoundDevice) {
        deviceName = device.named ? device.name : "My device"
        deviceID = device.id
        log("Now watching \(deviceName)", "checkmark.circle")
    }

    func refreshPermissions() {
        #if DEMO
        canType = true; hasPassword = true; return
        #endif
        let typing = Mac.canType, stored = Password.exists
        if typing != canType { canType = typing }
        if stored != hasPassword { hasPassword = stored }
    }

    var setupComplete: Bool { deviceID != nil && (!autoUnlock || (hasPassword && canType)) }

    func log(_ text: String, _ symbol: String) {
        if activity.first?.text == text && Date().timeIntervalSince(activity[0].date) < 30 { return }
        activity.insert(Activity(text: text, symbol: symbol), at: 0)
        if activity.count > 100 { activity.removeLast() }
        save("activity", try? JSONEncoder().encode(activity))
    }

    func clearActivity() { activity = []; save("activity", nil) }

    private func askNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func post(_ title: String, _ body: String) {
        guard notify else { return }
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        UNUserNotificationCenter.current().add(.init(identifier: "nearlock", content: content, trigger: nil))
    }

    /// Optional power-user hook: ~/Library/Application Scripts/<app id>/event
    private func runScript(_ argument: String) {
        guard let folder = FileManager.default.urls(for: .applicationScriptsDirectory, in: .userDomainMask).first else { return }
        let process = Process()
        process.executableURL = folder.appendingPathComponent("event")
        process.arguments = [argument] + (signal.map { [String($0)] } ?? [])
        try? process.run()
    }

    var opensAtLogin: Bool {
        get { access(keyPath: \.opensAtLogin); return SMAppService.mainApp.status == .enabled }
        set {
            withMutation(keyPath: \.opensAtLogin) {
                do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                catch { log("Could not change Open at Login", "exclamationmark.triangle") }
            }
        }
    }

    // MARK: Plain-language status

    var headline: String {
        if bluetooth == .poweredOff { return "Bluetooth is off" }
        if bluetooth == .unauthorized { return "Bluetooth access needed" }
        if deviceID == nil { return "Choose your device" }
        if pausedUntil != nil { return "Paused" }
        return switch presence {
        case .near: "You're here"
        case .away: "You're away"
        case .unknown: "Looking for \(deviceName.isEmpty ? "your device" : deviceName)"
        }
    }

    var detail: String {
        if bluetooth == .poweredOff { return "Turn Bluetooth on to continue." }
        if bluetooth == .unauthorized { return "Allow Nearlock in Privacy & Security, then Bluetooth." }
        if deviceID == nil { return "Pick the iPhone, Apple Watch or tag you carry with you." }
        if let until = pausedUntil { return "Nothing happens until \(until.formatted(date: .omitted, time: .shortened))." }
        if practice { return "Practice mode: your Mac will not really lock or unlock." }
        return switch presence {
        case .near: autoLock ? "\(label) is close. Your Mac locks when it leaves." : "\(label) is close."
        case .away: autoUnlock ? "Your Mac unlocks when \(label) comes back." : "\(label) is far away."
        case .unknown: "Bring \(label) near your Mac."
        }
    }

    var statusSymbol: String {
        if bluetooth == .poweredOff || bluetooth == .unauthorized { return "exclamationmark.triangle" }
        if pausedUntil != nil { return "pause.circle" }
        return switch presence {
        case .near: "lock.open"
        case .away: "lock"
        case .unknown: "lock.badge.clock"
        }
    }
}

/// Signal strength (dBm) in everyday words.
enum Distance {
    static func words(_ rssi: Int) -> String {
        switch rssi {
        case (-50)...: "Touching distance"
        case (-60)...: "At the desk"
        case (-70)...: "A few steps away"
        case (-80)...: "Across the room"
        default: "Next room"
        }
    }
    static func strength(_ rssi: Int) -> Double { min(max(Double(rssi + 100) / 70, 0), 1) }
}
