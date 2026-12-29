import AppKit
import ScreenCaptureKit

struct Capture {
    let screen: NSScreen
    let source: ExportSource

    var image: CGImage { source.image }
    var scale: CGFloat { source.scale }
    var date: Date { source.date }

    init(image: CGImage, scale: CGFloat, screen: NSScreen, date: Date, app: Task<String?, Never>? = nil) {
        self.screen = screen
        source = ExportSource(image: image, scale: scale, date: date, app: app)
    }
}

struct FrozenDisplay {
    let screen: NSScreen
    let image: CGImage
    let scale: CGFloat
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static var underCursor: NSScreen? {
        let point = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(point, $0.frame, false) } ?? main
    }

    static func resolving(displayID: CGDirectDisplayID?) -> NSScreen? {
        displayID.flatMap { id in screens.first { $0.displayID == id } } ?? main ?? screens.first
    }
}

@MainActor
enum ScreenGrabber {
    private static let capturedOwnLayers: Set = [Int(CGWindowLevelForKey(.normalWindow)), Int(CGWindowLevelForKey(.statusWindow))]

    private static func content() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    // captureImage(in:) is about four times faster than a filtered capture but cannot leave windows out,
    // so it is used only when no preview or overlay of ours is on screen.
    static func freeze(_ screens: [NSScreen]) async -> [FrozenDisplay] {
        var pending: [(screen: NSScreen, task: Task<CGImage?, Never>)] = []
        if ownWindowsOnScreen() {
            guard let content = try? await content() else { return [] }
            let pid = ProcessInfo.processInfo.processIdentifier
            let ownWindows = content.windows.filter {
                $0.owningApplication?.processID == pid && !capturedOwnLayers.contains($0.windowLayer)
            }
            for screen in screens {
                guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { continue }
                let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
                let config = configuration(size: screen.frame.size, scale: screen.backingScaleFactor)
                pending.append((screen, Task { @MainActor in
                    try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                }))
            }
        } else {
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            for screen in screens {
                let frame = screen.frame
                let rect = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
                pending.append((screen, Task { @MainActor in
                    try? await SCScreenshotManager.captureImage(in: rect)
                }))
            }
        }
        var frozen: [FrozenDisplay] = []
        for (screen, task) in pending {
            guard let image = await task.value else { continue }
            frozen.append(FrozenDisplay(screen: screen, image: image, scale: CGFloat(image.width) / screen.frame.width))
        }
        return frozen
    }

    private static func ownWindowsOnScreen() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] else { return true }
        let pid = ProcessInfo.processInfo.processIdentifier
        return windows.contains {
            $0[kCGWindowOwnerPID] as? pid_t == pid && !(($0[kCGWindowLayer] as? Int).map(capturedOwnLayers.contains) ?? false)
        }
    }

    static func window(_ id: CGWindowID) async -> (image: CGImage, scale: CGFloat)? {
        guard let content = try? await content(),
              let window = content.windows.first(where: { $0.windowID == id })
        else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let config = configuration(size: filter.contentRect.size, scale: scale)
        config.ignoreShadowsSingleWindow = true
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return (image, scale)
    }

    private static func configuration(size: CGSize, scale: CGFloat) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.width = Int((size.width * scale).rounded())
        config.height = Int((size.height * scale).rounded())
        config.captureResolution = .best
        config.showsCursor = false
        return config
    }
}
