import AppKit

// Drawn instead of an SF Symbol: loading the symbol catalog costs ~250 KB of idle footprint.
enum StatusIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let frame = rect.insetBy(dx: 2, dy: 2.5)
            let arm: CGFloat = 4
            let corners = NSBezierPath()
            corners.lineWidth = 1.5
            corners.lineCapStyle = .round
            corners.lineJoinStyle = .round
            for (x, dx) in [(frame.minX, arm), (frame.maxX, -arm)] {
                for (y, dy) in [(frame.minY, arm), (frame.maxY, -arm)] {
                    corners.move(to: NSPoint(x: x, y: y + dy))
                    corners.line(to: NSPoint(x: x, y: y))
                    corners.line(to: NSPoint(x: x + dx, y: y))
                }
            }
            corners.stroke()
            let lens = NSBezierPath(ovalIn: NSRect(x: rect.midX - 2.75, y: rect.midY - 2.75, width: 5.5, height: 5.5))
            lens.lineWidth = 1.5
            lens.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
