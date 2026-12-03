import Foundation

enum InputAuthorization: Equatable {
    case accessibilityRequired
    case inputMonitoringRequired
    case listenerUnavailable
    case ready

    static func current(accessibility: Bool, listening: Bool, inputMonitoring: @autoclosure () -> Bool) -> Self {
        guard accessibility else { return .accessibilityRequired }
        if listening { return .ready }
        return inputMonitoring() ? .listenerUnavailable : .inputMonitoringRequired
    }

    static func accessibilityPaneName(majorVersion: Int) -> String {
        majorVersion >= 27 ? "设备控制和数据访问" : "无障碍"
    }

    private var paneName: String? {
        switch self {
        case .accessibilityRequired:
            Self.accessibilityPaneName(majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        case .inputMonitoringRequired:
            "输入监控"
        case .listenerUnavailable, .ready:
            nil
        }
    }

    var summary: String {
        switch self {
        case .accessibilityRequired, .inputMonitoringRequired:
            "授权未就绪 · \(paneName ?? "系统权限")"
        case .listenerUnavailable:
            "授权已就绪 · 监听未启动"
        case .ready:
            "授权已就绪"
        }
    }

    var guidance: String? {
        if let paneName {
            return "在「系统设置 → 隐私与安全 → \(paneName)」打开「键盘去抖」的开关。找不到时，点「+」并选择「应用程序」里的键盘去抖。"
        }
        return self == .listenerUnavailable ? "系统暂未启动键盘监听。点「重试监听」，重新连接键盘事件。" : nil
    }

    var actionLabel: String? {
        if let paneName { return "打开「\(paneName)」…" }
        return self == .listenerUnavailable ? "重试监听" : nil
    }

    var settingsURL: URL? {
        let section: String
        switch self {
        case .accessibilityRequired: section = "Privacy_Accessibility"
        case .inputMonitoringRequired: section = "Privacy_ListenEvent"
        case .listenerUnavailable, .ready: return nil
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(section)")
    }
}
