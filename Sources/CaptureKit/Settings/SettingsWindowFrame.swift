import Foundation

enum SettingsWindowFrame {
    // Sits low enough to grow to `fullHeight` without moving the bottom edge, when the screen has the room.
    static func centered(_ size: NSSize, growingTo fullHeight: CGFloat, in visible: NSRect) -> NSRect {
        let x = (visible.midX - size.width / 2).rounded()
        let y = (visible.midY - size.height / 2).rounded()
        let highest = min(max(visible.maxY - fullHeight, visible.minY), visible.maxY - size.height)
        return NSRect(origin: NSPoint(x: x, y: min(y, highest)), size: size)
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

    // Switching tabs keeps the tabs under the pointer instead.
    static func resized(_ frame: NSRect, toHeight height: CGFloat, below top: CGFloat, in visible: NSRect) -> NSRect {
        let y = min(max(top - height, visible.minY), visible.maxY - height)
        return NSRect(x: frame.minX, y: y, width: frame.width, height: height)
    }
}
