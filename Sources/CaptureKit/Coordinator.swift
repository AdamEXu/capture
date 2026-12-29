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

// Returns true when nothing holds up quitting. Otherwise `reply` is called once, later, with whether to quit.
@_cdecl("capture_prepare_to_quit")
public func capturePrepareToQuit(_ reply: @escaping @convention(block) (Bool) -> Void) -> Bool {
    nonisolated(unsafe) let reply = reply
    return MainActor.assumeIsolated {
        Coordinator.shared.prepareToQuit { reply($0) }
    }
}

@MainActor
final class Coordinator {
    static let shared = Coordinator()

    private let store: SettingsStore
    private let export: Exporter
    private let present: @MainActor (PreviewPanel) -> Void
    private let alerts: AlertQueue
    private var busy = false
    private var session: RegionSession?
    private(set) var result: PreviewPanel?
    private(set) var previews: [PreviewPanel] = []
    private var exportsInFlight = 0
    private var quitReply: ((Bool) -> Void)?
    private var generation = 0

    init(
        store: SettingsStore = .shared,
        export: @escaping Exporter = ImageExport.perform,
        alerts: AlertPresenter = ModalAlertPresenter(),
        present: @escaping @MainActor (PreviewPanel) -> Void = { $0.show() }
    ) {
        self.store = store
        self.export = export
        self.alerts = AlertQueue(presenter: alerts)
        self.present = present
        self.alerts.onChange = { [weak self] in self?.updateHolds() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        }
    }

    func start(region: Bool, toClipboard: Bool, triggeredAt: TimeInterval) {
        // Windows behind a modal alert get no clicks, so a region overlay opened now could not be used.
        guard !alerts.isPresenting else { return alerts.bringToFront() }
        guard !busy, quitReply == nil else { return }
        let screens = region ? NSScreen.screens : NSScreen.underCursor.map { [$0] } ?? []
        guard !screens.isEmpty else { return }
        captureBegan()
        ImageExport.purgeDragFiles(olderThan: 600)
        let date = Date()
        let generation = generation
        Task { @MainActor in
            let frozen = await ScreenGrabber.freeze(screens)
            guard !region || generation == self.generation else { return captureEnded(with: nil, toClipboard: toClipboard) }
            guard let first = frozen.first else {
                Logger.capture.error("Screen capture returned no images")
                return captureEnded(with: nil, toClipboard: toClipboard)
            }
            if region {
                let session = RegionSession(displays: frozen, date: date) { capture in
                    self.session = nil
                    self.captureEnded(with: capture, toClipboard: toClipboard)
                }
                beginSelecting(in: session)
            } else {
                captureEnded(with: Capture(image: first.image, scale: first.scale, screen: first.screen, date: date), toClipboard: toClipboard)
            }
            let elapsed = (ProcessInfo.processInfo.systemUptime - triggeredAt) * 1000
            Logger.capture.info("\(region ? "overlay" : "screen capture", privacy: .public) ready \(elapsed, format: .fixed(precision: 1), privacy: .public) ms after trigger")
        }
    }

    func captureBegan() {
        busy = true
        alerts.isHeld = true
    }

    func beginSelecting(in session: RegionSession) {
        self.session = session
        session.show()
        continueQuit()
    }

    func captureEnded(with capture: Capture?, toClipboard: Bool) {
        busy = false
        if let capture { deliver(capture, toClipboard: toClipboard) }
        alerts.isHeld = false
        continueQuit()
    }

    func deliver(_ capture: Capture, toClipboard: Bool) {
        if toClipboard {
            exportWithoutPreview(.copy, capture)
            return
        }
        result?.resolveForReplacement()
        let settings = store.settings
        if settings.hideDelay == .immediately {
            exportWithoutPreview(settings.resolvedTimeoutAction.exports, capture)
            return
        }
        result = openPreview(of: capture)
    }

    func prepareToQuit(then reply: @escaping (Bool) -> Void) -> Bool {
        guard exportsInFlight > 0 || isGrabbing || !alerts.isIdle || unhandledPreview != nil else { return true }
        quitReply = reply
        updateHolds()
        continueQuit()
        return false
    }

    private var unhandledPreview: PreviewPanel? {
        previews.first { !$0.disposition.isHandled }
    }

    // An overlay still waiting for a selection holds no screenshot yet.
    private var isGrabbing: Bool { busy && session?.isSelecting != true }

    // An alert keeps clicks from every preview, so none may time out behind it.
    private func updateHolds() {
        let held = quitReply != nil || !alerts.isIdle
        previews.forEach { $0.holdForAlert(held) }
    }

    private func continueQuit() {
        guard quitReply != nil, exportsInFlight == 0, !isGrabbing, alerts.isIdle else { return }
        guard let preview = unhandledPreview else { return finishQuit(true) }
        guard !busy else { return }
        alerts.ask(.unsaved) { choice in
            switch choice {
            case .keep: preview.saveBeforeQuit()
            case .discard: preview.close()
            }
            self.continueQuit()
        }
    }

    private func finishQuit(_ quits: Bool) {
        guard let reply = quitReply else { return }
        quitReply = nil
        updateHolds()
        reply(quits)
    }

    private func runExport(_ exports: ExportSet, _ capture: Capture, _ onFinish: @escaping @MainActor (ExportFailure?) -> Void) {
        exportsInFlight += 1
        export(exports, capture) { failure in
            self.exportsInFlight -= 1
            onFinish(failure)
            self.continueQuit()
        }
    }

    private func exportWithoutPreview(_ exports: ExportSet, _ capture: Capture) {
        runExport(exports, capture) { failure in
            guard let failure else { return }
            var disposition = CaptureDisposition()
            disposition.record(exports.subtracting(failure.exports))
            self.reportLoss(of: capture, disposition, failure)
        }
    }

    private func reportLoss(of capture: Capture, _ disposition: CaptureDisposition, _ failure: ExportFailure) {
        finishQuit(false)
        alerts.ask(.exportFailed(failure)) { choice in
            if choice == .keep {
                self.finishQuit(false)
                self.openPreview(of: capture, disposition: disposition, autoHides: false)
            }
            self.continueQuit()
        }
    }

    // A preview brought back by an alert is not `result`, so the next capture leaves it open instead of
    // replacing it, which would only repeat the failed save and its alert.
    @discardableResult
    private func openPreview(of capture: Capture, disposition: CaptureDisposition = CaptureDisposition(), autoHides: Bool = true) -> PreviewPanel {
        let panel = PreviewPanel(
            capture: capture, store: store, disposition: disposition, autoHides: autoHides,
            export: { [weak self] in self?.runExport($0, $1, $2) },
            onLoss: { [weak self] in self?.reportLoss(of: $0.capture, $0.disposition, $1) },
            onClose: { [weak self] panel in
                self?.previews.removeAll { $0 === panel }
                if self?.result === panel { self?.result = nil }
            }
        )
        panel.place(avoiding: previews.map(\.footprint))
        previews.append(panel)
        updateHolds()
        present(panel)
        return panel
    }

    // The frozen images and overlay frames belong to the old arrangement, so a region capture is dropped.
    // A full-screen capture is still delivered.
    private func screensDidChange() {
        generation += 1
        session?.cancel()
        var placed: [CGRect] = []
        for preview in previews {
            preview.screensDidChange(avoiding: placed)
            placed.append(preview.footprint)
        }
    }
}
