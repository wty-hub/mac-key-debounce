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
    private var timer: Timer?
    private var keyboards: [UInt64: Keyboard] = [:]
    private var filter = KeyFilter()
    private var totals: [String: Int] = [:]
    private var latestDevice: String?
    private var captureExpiry: UInt64 = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = Preferences.load(from: defaults)
        tap.onKey = { [weak self] in self?.handle($0, $1) ?? true }
        tap.onInterruption = { [weak self] in self?.filter = KeyFilter() }
    }

    func start() {
        refresh()
        timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        tap.stop()
    }

    func resolveAuthorization() {
        let current = authorization
        switch current {
        case .accessibilityRequired:
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        case .inputMonitoringRequired:
            CGRequestListenEventAccess()
        case .listenerUnavailable, .ready:
            break
        }
        refresh()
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
        captureExpiry = DispatchTime.now().uptimeNanoseconds + 12_000_000_000
        captureID = id
    }

    func cancelCapture() {
        captureID = nil
    }

    private func saveProfile(_ id: String) {
        preferences.save(to: defaults)
        let senders = keyboards.compactMap { sender, keyboard in keyboard.id == id ? sender : nil }
        filter.clearHistory(for: Set(senders))
    }

    private func refresh() {
        if let discovered = KeyboardRegistry.keyboardsBySender(), discovered != keyboards {
            filter.keepSenders(Set(discovered.keys.filter { discovered[$0]?.id == keyboards[$0]?.id }))
            keyboards = discovered
            rebuildRows()
        } else if rows.isEmpty && !preferences.profiles.isEmpty {
            rebuildRows()
        }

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
        if visibleCounts != totals { visibleCounts = totals }
        if recentDeviceID != latestDevice { recentDeviceID = latestDevice }
        if captureID != nil && (!ready || DispatchTime.now().uptimeNanoseconds >= captureExpiry
            || settingsWindow?.isKeyWindow != true) {
            cancelCapture()
        }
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
            latestDevice = keyboard.id
            if captureID == keyboard.id, settingsWindow?.isKeyWindow == true,
               DispatchTime.now().uptimeNanoseconds < captureExpiry, filter.capture(key) {
                captureExpiry = 0
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.captureID == keyboard.id else { return }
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
        if decision == .blockNewPress { totals[keyboard.id, default: 0] += 1 }
        return decision == .forward
    }
}
