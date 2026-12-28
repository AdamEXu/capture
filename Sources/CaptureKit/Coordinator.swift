import AppKit
import os

extension Logger {
    static let capture = Logger(subsystem: "com.adamxu.capture", category: "capture")
}

@_cdecl("capture_run")
public func captureRun(_ kind: Int32, _ toClipboard: Bool, _ triggeredAt: Double) {
    MainActor.assumeIsolated {
        Coordinator.shared.start(region: kind == 0, toClipboard: toClipboard, triggeredAt: triggeredAt)
    }
}

@_cdecl("capture_show_settings")
public func captureShowSettings() {
    MainActor.assumeIsolated {
        SettingsWindowController.shared.show()
    }
}

@MainActor
final class Coordinator {
    static let shared = Coordinator()

    private var busy = false
    private var session: RegionSession?
    private var result: PreviewPanel?
    private var generation = 0

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        }
    }

    func start(region: Bool, toClipboard: Bool, triggeredAt: TimeInterval) {
        guard !busy else { return }
        let screens = region ? NSScreen.screens : NSScreen.underCursor.map { [$0] } ?? []
        guard !screens.isEmpty else { return }
        busy = true
        ImageExport.purgeDragFiles(olderThan: 600)
        let date = Date()
        let generation = generation
        Task { @MainActor in
            let frozen = await ScreenGrabber.freeze(screens)
            guard generation == self.generation else {
                busy = false
                return
            }
            guard let first = frozen.first else {
                Logger.capture.error("Screen capture returned no images")
                busy = false
                return
            }
            if region {
                let session = RegionSession(displays: frozen, date: date) { capture in
                    self.session = nil
                    self.busy = false
                    if let capture { self.deliver(capture, toClipboard: toClipboard) }
                }
                self.session = session
                session.show()
            } else {
                busy = false
                deliver(Capture(image: first.image, scale: first.scale, screen: first.screen, date: date), toClipboard: toClipboard)
            }
            let elapsed = (ProcessInfo.processInfo.systemUptime - triggeredAt) * 1000
            Logger.capture.info("\(region ? "overlay" : "screen capture", privacy: .public) ready \(elapsed, format: .fixed(precision: 1), privacy: .public) ms after trigger")
        }
    }

    private func deliver(_ capture: Capture, toClipboard: Bool) {
        if toClipboard {
            ImageExport.copy(capture)
            return
        }
        result?.resolveForReplacement()
        let settings = SettingsStore.shared.settings
        if settings.hideDelay == .immediately {
            ImageExport.perform(settings.timeoutAction.exports, for: capture)
            return
        }
        let panel = PreviewPanel(capture: capture, store: .shared) { [weak self] panel in
            if self?.result === panel { self?.result = nil }
        }
        result = panel
        panel.show()
    }

    // The frozen images and overlay frames belong to the old arrangement, so a capture in progress is dropped.
    private func screensDidChange() {
        generation += 1
        session?.cancel()
        result?.screensDidChange()
    }
}
