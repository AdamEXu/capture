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

    private let store: SettingsStore
    private let export: @MainActor (ExportSet, Capture) -> Void
    private let present: @MainActor (PreviewPanel) -> Void
    private var busy = false
    private var session: RegionSession?
    private(set) var result: PreviewPanel?
    private var generation = 0

    init(
        store: SettingsStore = .shared,
        export: @escaping @MainActor (ExportSet, Capture) -> Void = { ImageExport.perform($0, for: $1) },
        present: @escaping @MainActor (PreviewPanel) -> Void = { $0.show() }
    ) {
        self.store = store
        self.export = export
        self.present = present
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
            guard !region || generation == self.generation else {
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

    func deliver(_ capture: Capture, toClipboard: Bool) {
        if toClipboard {
            export(.copy, capture)
            return
        }
        result?.resolveForReplacement()
        let settings = store.settings
        if settings.hideDelay == .immediately {
            export(settings.timeoutAction.exports, capture)
            return
        }
        let panel = PreviewPanel(capture: capture, store: store, export: export) { [weak self] panel in
            if self?.result === panel { self?.result = nil }
        }
        result = panel
        present(panel)
    }

    // The frozen images and overlay frames belong to the old arrangement, so a capture in progress is dropped.
    private func screensDidChange() {
        generation += 1
        session?.cancel()
        result?.screensDidChange()
    }
}
