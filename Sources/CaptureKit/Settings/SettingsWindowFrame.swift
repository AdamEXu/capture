import Foundation

enum SettingsWindowFrame {
    static func centered(_ size: NSSize, in visible: NSRect) -> NSRect {
        let x = (visible.midX - size.width / 2).rounded()
        let y = (visible.midY - size.height / 2).rounded()
        return NSRect(origin: NSPoint(x: x, y: min(y, visible.maxY - size.height)), size: size)
    }

    // The bottom edge stays put so the control that caused the change does not move under the pointer.
    static func resized(_ frame: NSRect, toHeight height: CGFloat, in visible: NSRect) -> NSRect {
        var resized = frame
        resized.size.height = height
        if height > frame.height {
            resized.origin.y = min(frame.minY, visible.maxY - height)
        }
        return resized
    }
}
