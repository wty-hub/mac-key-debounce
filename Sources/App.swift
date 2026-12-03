import AppKit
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
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "KeyDebounce"
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "键盘去抖")
        item.button?.toolTip = "键盘去抖"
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

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(actionItem("设置…", action: #selector(showSettings), shortcut: ","))
        let overall = actionItem("总开关", action: #selector(toggleOverall))
        overall.state = controller.preferences.enabled ? .on : .off
        menu.addItem(overall)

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

    @objc private func toggleOverall() {
        controller.setEnabled(!controller.preferences.enabled)
    }

    @objc private func toggleKeyboard(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        controller.change(id) { $0.enabled.toggle() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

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
    }
}
