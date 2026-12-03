import AppKit
import Combine
import SwiftUI

@main
enum AppEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let controller = Controller()
    private var statusItem: NSStatusItem?
    private var authorizationObservation: AnyCancellable?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "KeyDebounce"
        authorizationObservation = controller.$authorization.sink { [weak item] authorization in
            guard let button = item?.button else { return }
            button.image = authorization == .ready ? DebounceIcon.template : DebounceIcon.warningTemplate
            let label = "键盘去抖 · \(authorization.summary)"
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        showSettings()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    func windowDidResignKey(_ notification: Notification) {
        controller.cancelCapture()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        controller.settingsShown()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        controller.refreshAuthorization()
        menu.removeAllItems()
        let authorization = controller.authorization
        menu.addItem(NSMenuItem(title: authorization.summary, action: nil, keyEquivalent: ""))
        if let label = authorization.actionLabel {
            menu.addItem(actionItem(label, action: #selector(resolveAuthorization)))
        }
        menu.addItem(.separator())
        menu.addItem(actionItem("设置…", action: #selector(showSettings), shortcut: ","))

        let connected = controller.rows.filter(\.connected)
        if !connected.isEmpty {
            menu.addItem(.separator())
            for row in connected {
                let item = actionItem(row.profile.name, action: #selector(toggleKeyboard(_:)))
                item.representedObject = row.id
                item.state = row.profile.enabled ? .on : .off
                item.toolTip = row.profile.detail
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(actionItem("退出键盘去抖", action: #selector(quit), shortcut: "q"))
    }

    private func actionItem(_ title: String, action: Selector, shortcut: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: shortcut)
        item.target = self
        return item
    }

    @objc private func toggleKeyboard(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        controller.change(id) { $0.enabled.toggle() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func resolveAuthorization() { controller.resolveAuthorization() }

    @objc private func showSettings() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(controller: controller))
            let panel = NSWindow(contentViewController: host)
            panel.title = "键盘去抖"
            panel.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            panel.setContentSize(NSSize(width: 750, height: 490))
            panel.contentMinSize = NSSize(width: 690, height: 460)
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.center()
            controller.settingsWindow = panel
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        controller.settingsShown()
    }
}
