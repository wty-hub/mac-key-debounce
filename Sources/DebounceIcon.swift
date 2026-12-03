import AppKit

enum DebounceIcon {
    static let template: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let keycap = NSBezierPath(
                roundedRect: NSRect(x: 1.8, y: 2.2, width: 14.4, height: 13.6),
                xRadius: 3.3, yRadius: 3.3
            )
            keycap.lineWidth = 1.4
            keycap.stroke()

            let pulse = NSBezierPath()
            pulse.move(to: NSPoint(x: 4.6, y: 7.5))
            pulse.line(to: NSPoint(x: 7.3, y: 7.5))
            pulse.line(to: NSPoint(x: 7.3, y: 10.8))
            pulse.line(to: NSPoint(x: 10.7, y: 10.8))
            pulse.line(to: NSPoint(x: 10.7, y: 7.5))
            pulse.line(to: NSPoint(x: 13.4, y: 7.5))
            pulse.lineWidth = 1.5
            pulse.lineCapStyle = .round
            pulse.lineJoinStyle = .round
            pulse.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "键盘去抖"
        return image
    }()

    static let warningTemplate: NSImage = {
        let image = NSImage(size: NSSize(width: 24, height: 18), flipped: false) { _ in
            template.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)

            NSColor.black.setStroke()
            let stem = NSBezierPath()
            stem.move(to: NSPoint(x: 20.5, y: 12.4))
            stem.line(to: NSPoint(x: 20.5, y: 8.2))
            stem.lineCapStyle = .round
            stem.lineWidth = 1.7
            stem.stroke()

            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 19.5, y: 4.2, width: 2, height: 2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
