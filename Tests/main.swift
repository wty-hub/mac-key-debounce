import Foundation

func expect<T: Equatable>(_ received: T, _ expected: T, _ description: String) {
    guard received == expected else { fatalError("\(description): expected \(expected), got \(received)") }
}

func ms(_ value: UInt64) -> UInt64 { value * 1_000_000 }

let first = KeyFilter.Key(sender: 1, code: 0)
let second = KeyFilter.Key(sender: 2, code: 0)
let anotherKey = KeyFilter.Key(sender: 1, code: 1)
var filter = KeyFilter()

expect(filter.down(first, at: ms(100), threshold: 35, repeat: false), .forward, "First press is immediate")
expect(filter.down(first, at: ms(101), threshold: 35, repeat: true), .forward, "Accepted hold repeats")
expect(filter.up(first, at: ms(120), threshold: 35), .forward, "Accepted release")
expect(filter.down(second, at: ms(121), threshold: 90, repeat: false), .forward, "Other keyboard has its own clock")
expect(filter.down(anotherKey, at: ms(122), threshold: 35, repeat: false), .forward, "Other key has its own clock")
expect(filter.down(first, at: ms(130), threshold: 35, repeat: false), .blockNewPress, "Chattering press")
expect(filter.down(first, at: ms(131), threshold: 35, repeat: true), .block, "Suppressed hold cannot repeat")
expect(filter.up(first, at: ms(140), threshold: 35), .block, "Suppressed release")
expect(filter.down(first, at: ms(155), threshold: 35, repeat: false), .forward, "Exact threshold; blocked pair did not extend window")
expect(filter.up(first, at: ms(160), threshold: 35), .forward, "Release after threshold")
expect(filter.down(first, at: ms(170), threshold: 35, repeat: false), .blockNewPress, "Second chatter")
filter.clearHistory(for: [first.sender])
expect(filter.up(first, at: ms(171), threshold: 0), .block, "Pausing does not leak a suppressed release")
expect(filter.down(first, at: ms(172), threshold: 0, repeat: false), .forward, "Paused key passes")
expect(filter.up(first, at: ms(175), threshold: 35), .forward, "Enabling mid-press passes unmatched release")
expect(filter.down(first, at: ms(176), threshold: 35, repeat: false), .forward, "No false positive immediately after enabling")
expect(filter.down(first, at: ms(177), threshold: 35, repeat: false), .blockNewPress, "Duplicate down without a release")
expect(filter.up(first, at: ms(182), threshold: 35), .forward, "Original press still receives its release")
expect(filter.capture(first), true, "Capture takes ownership of a fresh press")
expect(filter.up(first, at: ms(188), threshold: 0), .block, "Captured press does not leak its release")
filter.keepSenders([2])
expect(filter.down(first, at: ms(190), threshold: 35, repeat: false), .forward, "Unplugging discards old device history")

let defaultsName = "KeyDebounceTests-\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: defaultsName)!
defer { defaults.removePersistentDomain(forName: defaultsName) }
var preferences = Preferences.load(from: defaults)
expect(preferences.profiles, [:], "Fresh preferences have no enabled keyboard")
var a = KeyboardProfile(id: "a", name: "A", detail: "USB")
expect(a.enabled, false, "New keyboards default to off")
expect(a.threshold(for: 0), 0, "New keyboards do not filter")
a.enabled = true
expect(a.threshold(for: 0), 35, "Unconfigured keys inherit the keyboard default")
a.defaultThreshold = 25
a.keyThresholds = [0: 70, 1: 0]
var b = KeyboardProfile(id: "b", name: "B", detail: "USB")
b.defaultThreshold = 45
b.enabled = false
preferences.profiles = [a.id: a, b.id: b]
preferences.save(to: defaults)
let restored = Preferences.load(from: defaults)
expect(restored, preferences, "Both keyboards persist independently")
expect(restored.profiles["a"]?.threshold(for: 0), 70, "Faulty key override")
expect(restored.profiles["a"]?.threshold(for: 1), 0, "Single-key filtering off")
expect(restored.profiles["a"]?.threshold(for: 2), 25, "Other keys keep keyboard default")
expect(restored.profiles["b"]?.threshold(for: 0), 0, "Device switch wins over per-key settings")
b.enabled = true
expect(b.threshold(for: 0), 45, "Re-enabling a keyboard restores its own default value")

struct LegacySettings: Encodable {
    let enabled: Bool
    let profiles: [String: KeyboardProfile]
}

for wasEnabled in [false, true] {
    let old = LegacySettings(enabled: wasEnabled, profiles: preferences.profiles)
    defaults.set(try JSONEncoder().encode(old), forKey: Preferences.storageKey)
    let migrated = Preferences.load(from: defaults)
    expect(migrated.profiles["a"]?.enabled, wasEnabled, "Migration preserves the first keyboard's effective state")
    expect(migrated.profiles["b"]?.enabled, false, "Migration keeps the second keyboard off")
    expect(migrated.profiles["a"]?.keyThresholds[0], 70, "Migration preserves single-key thresholds")
}

expect(InputAuthorization.current(accessibility: false, listening: true, inputMonitoring: true),
       .accessibilityRequired, "Missing permission takes precedence over tap state")
expect(InputAuthorization.current(accessibility: true, listening: false, inputMonitoring: false),
       .inputMonitoringRequired, "Input Monitoring is requested only if the tap could not start")
expect(InputAuthorization.current(accessibility: true, listening: false, inputMonitoring: true),
       .listenerUnavailable, "Authorized listener failures are separate from missing permissions")
expect(InputAuthorization.current(accessibility: true, listening: true, inputMonitoring: false),
       .ready, "An active tap is ready without another permission prompt")
expect(InputAuthorization.accessibilityPaneName(majorVersion: 26), "无障碍", "Earlier Privacy & Security label")
expect(InputAuthorization.accessibilityPaneName(majorVersion: 27), "设备控制和数据访问", "macOS 27 permission label")

print("KeyDebounce tests passed.")
