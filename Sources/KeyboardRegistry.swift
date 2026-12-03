import CryptoKit
import Foundation
import IOKit

struct Keyboard: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String

    var defaultProfile: KeyboardProfile {
        KeyboardProfile(id: id, name: name, detail: detail)
    }
}

enum KeyboardRegistry {
    static let serviceClass = "IOHIDEventService"

    private struct Service {
        let sender: UInt64
        let model: String
        let name: String
        let transport: String
        let builtIn: Bool
        let serial: String?
        let location: UInt32

        var connector: String? {
            guard transport.caseInsensitiveCompare("USB") == .orderedSame, location != 0 else { return nil }
            return String(format: "USB %08X", location)
        }

        func keyboard(sharedSerial: Bool) -> Keyboard {
            let identity: [String]
            let detail: String
            if builtIn {
                identity = ["built-in"]
                detail = "内置键盘"
            } else if let serial, !sharedSerial {
                identity = ["serial", model, serial]
                detail = connector ?? (transport.isEmpty ? "外接键盘" : transport)
            } else if let connector {
                identity = ["port", model, connector]
                detail = "\(connector) · 按连接位置记忆"
            } else {
                identity = ["connection", model, String(sender)]
                detail = transport.isEmpty ? "仅本次连接" : "\(transport) · 仅本次连接"
            }
            let fingerprint = (try? JSONEncoder().encode(identity)) ?? Data()
            let id = SHA256.hash(data: fingerprint).map { String(format: "%02x", $0) }.joined()
            return Keyboard(id: id, name: name, detail: detail)
        }
    }

    static func keyboardsBySender() -> [UInt64: Keyboard]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(serviceClass), &iterator)
                == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var services: [Service] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            if let service = keyboardService(entry) { services.append(service) }
        }

        let connectors = Dictionary(grouping: services.filter { $0.serial != nil && $0.connector != nil }) {
            [$0.model, $0.serial ?? ""]
        }
        return Dictionary(uniqueKeysWithValues: services.map { service in
            let sameSerial = connectors[[service.model, service.serial ?? ""]] ?? []
            let sharedSerial = Set(sameSerial.compactMap(\.connector)).count > 1
            return (service.sender, service.keyboard(sharedSerial: sharedSerial))
        })
    }

    private static func keyboardService(_ entry: io_registry_entry_t) -> Service? {
        func property(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }

        let page = (property("PrimaryUsagePage") as? NSNumber)?.intValue
        let usage = (property("PrimaryUsage") as? NSNumber)?.intValue
        guard page == 1, usage == 6 || usage == 7 else { return nil }

        var sender: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(entry, &sender) == KERN_SUCCESS, sender != 0 else { return nil }
        let name = (property("Product") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = name.flatMap { $0.isEmpty ? nil : $0 } ?? "键盘"
        let vendor = (property("VendorID") as? NSNumber)?.uint32Value ?? 0
        let product = (property("ProductID") as? NSNumber)?.uint32Value ?? 0
        let transport = (property("Transport") as? String) ?? ""
        let builtIn = (property("Built-In") as? NSNumber)?.boolValue ?? false
        let location = (property("LocationID") as? NSNumber)?.uint32Value ?? 0
        let serialText = (property("SerialNumber") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let serial = serialText.flatMap { $0.isEmpty || $0.allSatisfy { $0 == "0" } ? nil : $0 }
        return Service(sender: sender, model: "\(vendor):\(product):\(displayName)", name: displayName,
                       transport: transport, builtIn: builtIn, serial: serial, location: location)
    }
}

final class KeyboardRegistryWatcher {
    var onChange: (() -> Void)?
    private var port: IONotificationPortRef?
    private var source: CFRunLoopSource?
    private var iterators: [io_iterator_t] = []

    var isWatching: Bool { port != nil }

    func start() {
        guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, notification, IOServiceMatching(KeyboardRegistry.serviceClass),
                { context, iterator in
                    guard let context else { return }
                    let watcher = Unmanaged<KeyboardRegistryWatcher>.fromOpaque(context).takeUnretainedValue()
                    KeyboardRegistryWatcher.drain(iterator)
                    watcher.onChange?()
                },
                Unmanaged.passUnretained(self).toOpaque(), &iterator
            )
            guard result == KERN_SUCCESS else { stop(); return }
            iterators.append(iterator)
            Self.drain(iterator)
        }
        guard let source = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue() else { stop(); return }
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        for iterator in iterators { IOObjectRelease(iterator) }
        iterators.removeAll()
        if let port { IONotificationPortDestroy(port) }
        source = nil
        port = nil
    }

    private static func drain(_ iterator: io_iterator_t) {
        // Emptying the iterator arms the next notification.
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            IOObjectRelease(entry)
        }
    }

    deinit { stop() }
}
