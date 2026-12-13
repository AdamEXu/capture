import AppKit

@MainActor
enum ScreenshotCursor {
    private static let directory = "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/Versions/A/Resources/cursors"

    static let selection = load("screenshotselection") ?? .crosshair
    static let window = load("screenshotwindow") ?? .crosshair

    private static func load(_ name: String) -> NSCursor? {
        let folder = URL(fileURLWithPath: directory).appendingPathComponent(name, isDirectory: true)
        guard let info = NSDictionary(contentsOf: folder.appendingPathComponent("info.plist")) as? [String: Any],
              let pdf = NSImage(contentsOf: folder.appendingPathComponent("cursor.pdf")),
              pdf.size.width > 0, pdf.size.height > 0
        else { return nil }
        let hotX = (info["hotx"] as? NSNumber)?.doubleValue ?? pdf.size.width / 2
        let hotY = (info["hoty"] as? NSNumber)?.doubleValue ?? pdf.size.height / 2
        guard let shadow = shadow(from: info) else {
            return NSCursor(image: pdf, hotSpot: NSPoint(x: hotX, y: hotY))
        }
        let pad = ceil(shadow.shadowBlurRadius + max(abs(shadow.shadowOffset.width), abs(shadow.shadowOffset.height)))
        let size = NSSize(width: pdf.size.width + pad * 2, height: pdf.size.height + pad * 2)
        let image = NSImage(size: size, flipped: false) { _ in
            shadow.set()
            pdf.draw(in: NSRect(x: pad, y: pad, width: pdf.size.width, height: pdf.size.height))
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: hotX + pad, y: hotY + pad))
    }

    // WindowServer draws these shadows for its own vector cursors; an NSCursor image has to carry its own.
    private static func shadow(from info: [String: Any]) -> NSShadow? {
        guard let blur = (info["blur"] as? NSNumber)?.doubleValue, blur > 0 else { return nil }
        let rgba = (info["shadowcolor"] as? [NSNumber])?.map(\.doubleValue) ?? [0, 0, 0, 0.45]
        guard rgba.count == 4 else { return nil }
        let shadow = NSShadow()
        shadow.shadowBlurRadius = blur
        shadow.shadowOffset = NSSize(
            width: (info["shadowoffsetx"] as? NSNumber)?.doubleValue ?? 0,
            height: (info["shadowoffsety"] as? NSNumber)?.doubleValue ?? 0
        )
        shadow.shadowColor = NSColor(srgbRed: rgba[0], green: rgba[1], blue: rgba[2], alpha: rgba[3])
        return shadow
    }
}
