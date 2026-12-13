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

@MainActor
final class Coordinator {
    static let shared = Coordinator()

    private var busy = false
    private var session: RegionSession?
    private var result: ResultPanel?

    func start(region: Bool, toClipboard: Bool, triggeredAt: TimeInterval) {
        guard !busy else { return }
        let screens = region ? NSScreen.screens : NSScreen.underCursor.map { [$0] } ?? []
        guard !screens.isEmpty else { return }
        busy = true
        ImageExport.purgeDragFiles(olderThan: 600)
        let date = Date()
        Task { @MainActor in
            let frozen = await ScreenGrabber.freeze(screens)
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
        if let previous = result {
            ImageExport.save(previous.capture)
            previous.close()
        }
        let panel = ResultPanel(capture: capture) { [weak self] panel in
            if self?.result === panel { self?.result = nil }
        }
        result = panel
        panel.show()
    }
}
