import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: Controller
    @State private var selection: String?
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                sidebar.frame(minWidth: 230, idealWidth: 255)
                if let row = controller.rows.first(where: { $0.id == selection }) {
                    editor(row).frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("选择一把键盘", systemImage: "keyboard",
                                           description: Text("连接的键盘会自动出现在左侧。"))
                        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 690, minHeight: 460)
        .onAppear(perform: selectIfNeeded)
        .onChange(of: controller.rows.map(\.id)) { _, _ in selectIfNeeded() }
        .onChange(of: selection) { _, _ in controller.cancelCapture() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                Image(nsImage: DebounceIcon.template)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 26, height: 26)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("键盘去抖").font(.title2.weight(.semibold))
                    if controller.ready {
                        Text("\(controller.authorization.summary) · \(activeKeyboardSummary)")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if let guidance = controller.authorization.guidance,
               let actionLabel = controller.authorization.actionLabel {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(controller.authorization.summary).font(.headline)
                            .accessibilityIdentifier("authorization-status")
                        Text(guidance).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("去抖暂未生效，按键直接通过。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(actionLabel, action: controller.resolveAuthorization)
                        .accessibilityIdentifier("grant-permission")
                }
                .padding(12)
                .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
    }

    private var activeKeyboardSummary: String {
        let active = controller.rows.filter { $0.connected && $0.profile.enabled }.count
        return active == 0 ? "当前没有键盘开启去抖" : "\(active) 把键盘已开启去抖"
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("键盘")
                .font(.headline)
                .padding(.horizontal, 15)
                .padding(.top, 12)
            List(selection: $selection) {
                ForEach(controller.rows) { row in
                    HStack(spacing: 9) {
                        Image(systemName: "keyboard")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.profile.name).lineLimit(1)
                            Text(connectionDescription(row))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5)
                    .tag(row.id)
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func connectionDescription(_ row: Controller.Row) -> String {
        guard row.connected else { return "离线 · 配置已保存" }
        guard row.profile.enabled else { return "已连接 · 关闭" }
        return controller.ready ? "已连接 · 去抖中" : "已连接 · 去抖未生效"
    }

    private func editor(_ row: Controller.Row) -> some View {
        let profile = row.profile
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name).font(.title2.weight(.semibold)).textSelection(.enabled)
                        Text(profile.detail).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("此键盘", isOn: Binding(
                        get: { profile.enabled },
                        set: { value in controller.change(profile.id) { $0.enabled = value } }
                    ))
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("keyboard-switch")
                }

                GroupBox {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("默认阈值").font(.headline)
                            Text("应用到这把键盘上没有单独设置的键。")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        thresholdField(profile.defaultThreshold, label: "默认阈值") { value in
                            controller.change(profile.id) { $0.defaultThreshold = value }
                        }
                    }
                    .padding(8)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("单键设置").font(.headline)
                            Spacer()
                            if controller.captureID == profile.id {
                                Button("取消", action: controller.cancelCapture)
                            } else {
                                Button("添加按键…") { controller.beginCapture(profile.id) }
                                    .disabled(!row.connected || !controller.ready)
                                    .accessibilityIdentifier("add-key")
                            }
                        }
                        if controller.captureID == profile.id {
                            Label("按下这把键盘上要设置的键", systemImage: "return")
                                .font(.callout).foregroundStyle(.tint)
                        } else if profile.keyThresholds.isEmpty {
                            Text("单键阈值优先。设为 0 ms 可让该键直接通过。")
                                .font(.callout).foregroundStyle(.secondary)
                        }

                        ForEach(profile.keyThresholds.keys.sorted(), id: \.self) { code in
                            HStack {
                                let label = KeyName.label(code)
                                Text(label).font(.system(.body, design: .monospaced))
                                Spacer()
                                thresholdField(profile.keyThresholds[code] ?? profile.defaultThreshold,
                                               label: "\(label) 阈值") { value in
                                    controller.change(profile.id) { $0.keyThresholds[code] = value }
                                }
                                Button {
                                    controller.change(profile.id) { $0.keyThresholds.removeValue(forKey: code) }
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .help("恢复默认阈值")
                                .accessibilityLabel("移除 \(label) 的单键设置")
                            }
                        }
                    }
                    .padding(8)
                }

                HStack(spacing: 12) {
                    Text("本次已过滤 \(controller.visibleCounts[profile.id, default: 0]) 次")
                        .monospacedDigit()
                    if controller.recentDeviceID == profile.id {
                        Label("最近输入", systemImage: "checkmark.circle")
                    }
                    Spacer()
                    if controller.preferences.profiles[profile.id] != nil {
                        Button(row.connected ? "恢复默认" : "移除离线配置") { confirmReset = true }
                            .confirmationDialog(row.connected ? "恢复这把键盘的默认设置？" : "移除这把键盘的配置？",
                                                isPresented: $confirmReset, titleVisibility: .visible) {
                                Button("确认", role: .destructive) { controller.resetProfile(profile.id) }
                            }
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .id(profile.id)
    }

    private func thresholdField(_ amount: Int, label: String, set: @escaping (Int) -> Void) -> some View {
        let binding = Binding(get: { amount }, set: { value in
            set(min(max(value, KeyboardProfile.thresholdRange.lowerBound), KeyboardProfile.thresholdRange.upperBound))
        })
        return HStack(spacing: 6) {
            TextField(label, value: binding, format: .number.grouping(.never))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 58)
            Text("ms").font(.callout).foregroundStyle(.secondary)
            Stepper(label, value: binding, in: KeyboardProfile.thresholdRange, step: 5)
                .labelsHidden()
        }
    }

    private func selectIfNeeded() {
        guard !controller.rows.contains(where: { $0.id == selection }) else { return }
        selection = controller.rows.first?.id
    }
}

enum KeyName {
    private static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 10: "ISO §", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O",
        32: "U", 33: "[", 34: "I", 35: "P", 36: "Return", 37: "L", 38: "J",
        39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 48: "Tab", 49: "空格", 50: "~", 51: "退格", 53: "Esc",
        64: "F17", 65: "小键盘 .", 67: "小键盘 *", 69: "小键盘 +", 71: "小键盘 Clear",
        75: "小键盘 /", 76: "小键盘 Enter", 78: "小键盘 -", 79: "F18", 80: "F19",
        81: "小键盘 =", 82: "小键盘 0", 83: "小键盘 1", 84: "小键盘 2", 85: "小键盘 3",
        86: "小键盘 4", 87: "小键盘 5", 88: "小键盘 6", 89: "小键盘 7", 90: "F20",
        91: "小键盘 8", 92: "小键盘 9", 96: "F5", 97: "F6", 98: "F7", 99: "F3",
        100: "F8", 101: "F9", 103: "F11", 105: "F13", 106: "F16", 107: "F14",
        109: "F10", 111: "F12", 113: "F15", 114: "Help", 115: "Home", 116: "Page Up",
        117: "Delete", 118: "F4", 119: "End", 120: "F2", 121: "Page Down", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    static func label(_ code: UInt16) -> String {
        names[code] ?? String(format: "键位 0x%02X", code)
    }
}
