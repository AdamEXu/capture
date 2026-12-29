import AppKit

struct PickableWindow: Sendable {
    let id: CGWindowID
    let frame: CGRect
    var app: String?

    // CGWindowList is ordered front to back, which SCShareableContent does not guarantee.
    static func onScreen(primaryHeight: CGFloat) -> [PickableWindow] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return [] }
        return info.compactMap { entry in
            guard entry[kCGWindowLayer] as? Int == 0,
                  (entry[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let id = entry[kCGWindowNumber] as? CGWindowID,
                  let bounds = entry[kCGWindowBounds] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 1, rect.height > 1
            else { return nil }
            let frame = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
            return PickableWindow(id: id, frame: frame, app: entry[kCGWindowOwnerName] as? String)
        }
    }

    // The app in the middle of a selection, or the frontmost one if the middle shows no window.
    static func app(under region: CGRect, in windows: [PickableWindow]) -> String? {
        let center = CGPoint(x: region.midX, y: region.midY)
        return (windows.first { $0.frame.contains(center) } ?? windows.first { $0.frame.intersects(region) })?.app
    }

    static func app(filling screen: CGRect, frontmost: String?, in windows: [PickableWindow]) -> String? {
        let visible = windows.filter { $0.frame.intersects(screen) }
        return (visible.first { $0.app == frontmost } ?? visible.first)?.app
    }

    // Listing the windows takes a few milliseconds, too long for the main thread between a click and its preview.
    @MainActor
    static func findApp(_ choose: @escaping @Sendable ([PickableWindow]) -> String?) -> Task<String?, Never> {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return Task.detached(priority: .userInitiated) { choose(onScreen(primaryHeight: primaryHeight)) }
    }
}
