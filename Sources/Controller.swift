import AppKit
import ApplicationServices
import Combine

final class Controller: ObservableObject {
    struct Row: Identifiable, Equatable {
        let profile: KeyboardProfile
        let connected: Bool
        var id: String { profile.id }
    }

    @Published private(set) var preferences: Preferences
    @Published private(set) var rows: [Row] = []
    @Published private(set) var authorization = InputAuthorization.accessibilityRequired
    @Published private(set) var visibleCounts: [String: Int] = [:]
    @Published private(set) var captureID: String?
    @Published private(set) var recentDeviceID: String?

    var ready: Bool { authorization == .ready }
    weak var settingsWindow: NSWindow?
    let tap = InputTap()
    private let defaults: UserDefaults
    private let registryWatcher = KeyboardRegistryWatcher()
    private var authorizationTimer: Timer?
    private var authorizationRequestUntil: DispatchTime = .now()
    private var wakeObserver: NSObjectProtocol?
    private var keyboards: [UInt64: Keyboard] = [:]
    private var filter = KeyFilter()
    private var totals: [String: Int] = [:]
    private var latestDevice: String?
    private var activityUpdatePending = false
    private var captureDeadline: DispatchTime?

    private var settingsVisible: Bool {
        guard let window = settingsWindow else { return false }
        return window.isVisible && !window.isMiniaturized
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = Preferences.load(from: defaults)
        tap.onKey = { [weak self] in self?.handle($0, $1) ?? true }
        tap.onInterruption = { [weak self] in
            self?.filter = KeyFilter()
            DispatchQueue.main.async { [weak self] in self?.refreshAuthorization() }
        }
        registryWatcher.onChange = { [weak self] in self?.refreshKeyboards() }
    }

    func start() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshKeyboards()
            self?.refreshAuthorization()
        }
        registryWatcher.start()
        refreshKeyboards()
        refreshAuthorization()
    }

    func stop() {
        authorizationTimer?.invalidate()
        authorizationTimer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        registryWatcher.stop()
        cancelCapture()
        tap.stop()
    }

    func settingsShown() {
        publishActivity()
        refreshAuthorization()
    }

    func resolveAuthorization() {
        let current = authorization
        authorizationRequestUntil = DispatchTime.now() + 60
        switch current {
        case .accessibilityRequired:
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        case .inputMonitoringRequired:
            CGRequestListenEventAccess()
        case .listenerUnavailable, .ready:
            break
        }
        refreshAuthorization()
        if authorization == current, let url = current.settingsURL {
            NSWorkspace.shared.open(url)
        }
    }

    func change(_ id: String, _ edit: (inout KeyboardProfile) -> Void) {
        guard var profile = rows.first(where: { $0.id == id })?.profile else { return }
        edit(&profile)
        preferences.profiles[id] = profile
        saveProfile(id)
        rebuildRows()
    }

    func resetProfile(_ id: String) {
        preferences.profiles.removeValue(forKey: id)
        saveProfile(id)
        rebuildRows()
    }

    func beginCapture(_ id: String) {
        guard ready, rows.contains(where: { $0.id == id && $0.connected }) else { return }
        let deadline = DispatchTime.now() + 12
        captureDeadline = deadline
        captureID = id
        DispatchQueue.main.asyncAfter(deadline: deadline) { [weak self] in
            if self?.captureDeadline == deadline { self?.cancelCapture() }
        }
    }

    func cancelCapture() {
        captureDeadline = nil
        if captureID != nil { captureID = nil }
    }

    private func saveProfile(_ id: String) {
        preferences.save(to: defaults)
        let senders = keyboards.compactMap { sender, keyboard in keyboard.id == id ? sender : nil }
        filter.clearHistory(for: Set(senders))
    }

    private func refreshKeyboards() {
        if let discovered = KeyboardRegistry.keyboardsBySender(), discovered != keyboards {
            filter.keepSenders(Set(discovered.keys.filter { discovered[$0]?.id == keyboards[$0]?.id }))
            keyboards = discovered
            rebuildRows()
        } else if rows.isEmpty && !preferences.profiles.isEmpty {
            rebuildRows()
        }
    }

    func refreshAuthorization() {
        guard wakeObserver != nil else { return }
        let trusted = AXIsProcessTrusted()
        if trusted && !tap.running {
            filter = KeyFilter()
            _ = tap.start()
        } else if !trusted && tap.running {
            tap.stop()
            filter = KeyFilter()
        }
        let updated = InputAuthorization.current(accessibility: trusted, listening: tap.running,
                                                 inputMonitoring: CGPreflightListenEventAccess())
        if authorization != updated { authorization = updated }
        if !ready { cancelCapture() }

        let waitingForPermission = !ready && (settingsVisible || DispatchTime.now() < authorizationRequestUntil)
        let interval: TimeInterval = waitingForPermission ? 1 : 30
        guard authorizationTimer?.timeInterval != interval else { return }
        authorizationTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            if !self.registryWatcher.isWatching { self.refreshKeyboards() }
            self.refreshAuthorization()
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        authorizationTimer = timer
    }

    private func scheduleActivityUpdate() {
        guard settingsVisible, !activityUpdatePending else { return }
        activityUpdatePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
            guard let self else { return }
            self.activityUpdatePending = false
            if self.settingsVisible { self.publishActivity() }
        }
    }

    private func publishActivity() {
        if visibleCounts != totals { visibleCounts = totals }
        if recentDeviceID != latestDevice { recentDeviceID = latestDevice }
    }

    private func rebuildRows() {
        var updated = preferences.profiles.mapValues { Row(profile: $0, connected: false) }
        for keyboard in keyboards.values {
            var profile = preferences.profiles[keyboard.id] ?? keyboard.defaultProfile
            profile.name = keyboard.name
            profile.detail = keyboard.detail
            updated[keyboard.id] = Row(profile: profile, connected: true)
        }
        let sorted = updated.values.sorted {
            if $0.connected != $1.connected { return $0.connected }
            let first = $0.profile.name + $0.profile.detail
            let second = $1.profile.name + $1.profile.detail
            return first == second ? $0.id < $1.id : first.localizedStandardCompare(second) == .orderedAscending
        }
        if rows != sorted { rows = sorted }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard let senderField = InputTap.senderField,
              let code = UInt16(exactly: event.getIntegerValueField(.keyboardEventKeycode)) else { return true }
        let sender = UInt64(bitPattern: event.getIntegerValueField(senderField))
        guard let keyboard = keyboards[sender] else { return true }

        let key = KeyFilter.Key(sender: sender, code: code)
        let profile = preferences.profiles[keyboard.id] ?? keyboard.defaultProfile
        let threshold = profile.threshold(for: code)
        if type == .keyUp {
            return filter.up(key, at: event.timestamp, threshold: threshold) == .forward
        }
        guard type == .keyDown else { return true }

        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if !isRepeat {
            if latestDevice != keyboard.id {
                latestDevice = keyboard.id
                scheduleActivityUpdate()
            }
            if captureID == keyboard.id, settingsWindow?.isKeyWindow == true,
               let deadline = captureDeadline, DispatchTime.now() < deadline, filter.capture(key) {
                captureDeadline = nil
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.captureID == keyboard.id, self.captureDeadline == nil else { return }
                    self.change(keyboard.id) { profile in
                        if profile.keyThresholds[code] == nil {
                            profile.keyThresholds[code] = profile.defaultThreshold
                        }
                    }
                    self.cancelCapture()
                }
                return false
            }
        }

        let decision = filter.down(key, at: event.timestamp, threshold: threshold, repeat: isRepeat)
        if decision == .blockNewPress {
            totals[keyboard.id, default: 0] += 1
            scheduleActivityUpdate()
        }
        return decision == .forward
    }
}
