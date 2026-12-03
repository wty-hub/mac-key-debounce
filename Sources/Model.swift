import Foundation

struct KeyboardProfile: Codable, Equatable {
    static let defaultThreshold = 35
    static let thresholdRange = 0...500

    let id: String
    var name: String
    var detail: String
    var enabled = false
    var defaultThreshold = Self.defaultThreshold
    var keyThresholds: [UInt16: Int] = [:]

    func threshold(for key: UInt16) -> Int {
        guard enabled else { return 0 }
        return min(max(keyThresholds[key] ?? defaultThreshold, 0), Self.thresholdRange.upperBound)
    }
}

struct Preferences: Codable, Equatable {
    static let storageKey = "KeyboardDebounce.settings.v1"
    var profiles: [String: KeyboardProfile] = [:]

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: storageKey) else { return Self() }
        let decoder = JSONDecoder()
        if let legacy = try? decoder.decode(LegacyPreferences.self, from: data) {
            return Self(profiles: legacy.profiles.mapValues { profile in
                var updated = profile
                updated.enabled = legacy.enabled && profile.enabled
                return updated
            })
        }
        return (try? decoder.decode(Self.self, from: data)) ?? Self()
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private struct LegacyPreferences: Decodable {
        let enabled: Bool
        let profiles: [String: KeyboardProfile]
    }
}

struct KeyFilter {
    struct Key: Hashable {
        let sender: UInt64
        let code: UInt16
    }

    enum Decision: Equatable {
        case forward
        case block
        case blockNewPress
    }

    private enum Press {
        case forwarded
        case suppressed
    }

    private var held: [Key: Press] = [:]
    private var release: [Key: UInt64] = [:]

    mutating func down(_ key: Key, at timestamp: UInt64, threshold: Int, repeat isRepeat: Bool) -> Decision {
        if let press = held[key] {
            if press == .suppressed { return .block }
            return isRepeat ? .forward : .blockNewPress
        }
        guard !isRepeat, threshold > 0 else { return .forward }

        if let last = release[key], timestamp >= last,
           timestamp - last < UInt64(threshold) * 1_000_000 {
            held[key] = .suppressed
            return .blockNewPress
        }
        held[key] = .forwarded
        return .forward
    }

    mutating func up(_ key: Key, at timestamp: UInt64, threshold: Int) -> Decision {
        switch held.removeValue(forKey: key) {
        case .suppressed:
            return .block
        case .forwarded:
            release[key] = threshold > 0 ? timestamp : nil
        case nil:
            break
        }
        return .forward
    }

    mutating func capture(_ key: Key) -> Bool {
        guard held[key] == nil else { return false }
        held[key] = .suppressed
        return true
    }

    mutating func clearHistory(for senders: Set<UInt64>) {
        release = release.filter { !senders.contains($0.key.sender) }
    }

    mutating func keepSenders(_ senders: Set<UInt64>) {
        held = held.filter { senders.contains($0.key.sender) }
        release = release.filter { senders.contains($0.key.sender) }
    }
}
