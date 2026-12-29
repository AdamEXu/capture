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
    private var currentCapture: Int?
    private var lastCapture = 0
    private var session: RegionSession?
    private(set) var result: PreviewPanel?
    private(set) var previews: [PreviewPanel] = []
    private var exportsInFlight = 0
    private var commandsInFlight: [Int: CommandResults] = [:]
    private var lastExport = 0
    private var quitReply: ((Bool) -> Void)?
    private var generation = 0
    private let grabLimit: TimeInterval
    private var grabTimer: Timer?
    private let commandLimit: TimeInterval
    private var commandTimer: Timer?

    init(
        store: SettingsStore = .shared,
        export: @escaping Exporter = ImageExport.perform,
        alerts: AlertPresenter = ModalAlertPresenter(),
        grabLimit: TimeInterval = 5,
        commandLimit: TimeInterval = 5,
        present: @escaping @MainActor (PreviewPanel) -> Void = { $0.show() }
    ) {
        self.store = store
        self.export = export
        self.alerts = AlertQueue(presenter: alerts)
        self.grabLimit = grabLimit
        self.commandLimit = commandLimit
        self.present = present
        self.alerts.onChange = { [weak self] in self?.updateHolds() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        }
    }

    func start(region: Bool, toClipboard: Bool, triggeredAt: TimeInterval) {
        // Windows behind a modal alert get no clicks, so a region overlay opened now could not be used.
        guard !alerts.isPresenting else { return alerts.bringToFront() }
        guard currentCapture == nil, quitReply == nil else { return }
        let screens = region ? NSScreen.screens : NSScreen.underCursor.map { [$0] } ?? []
        guard !screens.isEmpty else { return }
        let id = captureBegan()
        TemporaryFiles.purge(olderThan: 600)
        // The first check of a tool runs it, which would otherwise delay the save.
        for tool in store.settings.externalTools { Task.detached { await ToolLocator.shared.prepare(tool) } }
        let date = Date()
        let generation = generation
        Task { @MainActor in
            let frozen = await ScreenGrabber.freeze(screens)
            guard !region || (generation == self.generation && id == currentCapture) else { return captureEnded(id, with: nil, toClipboard: toClipboard) }
            guard let first = frozen.first else {
                Logger.capture.error("Screen capture returned no images")
                return captureEnded(id, with: nil, toClipboard: toClipboard)
            }
            if region {
                let session = RegionSession(displays: frozen, date: date) { capture in
                    self.captureEnded(id, with: capture, toClipboard: toClipboard)
                }
                beginSelecting(in: session)
            } else {
                let frame = first.screen.frame, frontmost = NSWorkspace.shared.frontmostApplication?.localizedName
                let app = PickableWindow.findApp { PickableWindow.app(filling: frame, frontmost: frontmost, in: $0) }
                captureEnded(id, with: Capture(image: first.image, scale: first.scale, screen: first.screen, date: date, app: app), toClipboard: toClipboard)
            }
            let elapsed = (ProcessInfo.processInfo.systemUptime - triggeredAt) * 1000
            Logger.capture.info("\(region ? "overlay" : "screen capture", privacy: .public) ready \(elapsed, format: .fixed(precision: 1), privacy: .public) ms after trigger")
        }
    }

    func captureBegan() -> Int {
        lastCapture += 1
        currentCapture = lastCapture
        alerts.isHeld = true
        return lastCapture
    }

    func beginSelecting(in session: RegionSession) {
        self.session = session
        session.onPick = { [weak self] in self?.limitGrab() }
        session.show()
        continueQuit()
    }

    // A capture a quit gave up on can still end, even after the quit was cancelled and another capture began.
    func captureEnded(_ id: Int, with capture: Capture?, toClipboard: Bool) {
        let isCurrent = id == currentCapture
        if isCurrent {
            currentCapture = nil
            session = nil
        }
        if let capture { deliver(capture, toClipboard: toClipboard) }
        if isCurrent { alerts.isHeld = false }
        continueQuit()
    }

    func deliver(_ capture: Capture, toClipboard: Bool) {
        let settings = store.settings
        if toClipboard {
            exportWithoutPreview(settings.request(for: .copy, exports: .copy), capture)
            return
        }
        result?.resolveForReplacement()
        if settings.hideDelay == .immediately {
            exportWithoutPreview(settings.request(for: settings.resolvedTimeoutAction), capture)
            return
        }
        result = openPreview(of: capture)
    }

    func prepareToQuit(then reply: @escaping (Bool) -> Void) -> Bool {
        guard exportsInFlight > 0 || isGrabbing || !alerts.isIdle || unhandledPreview != nil else { return true }
        quitReply = reply
        updateHolds()
        limitGrab()
        limitCommands()
        continueQuit()
        return false
    }

    private var unhandledPreview: PreviewPanel? {
        previews.first { !$0.disposition.isHandled }
    }

    // An overlay still waiting for a selection holds no screenshot yet.
    private var isGrabbing: Bool { currentCapture != nil && session?.isSelecting != true }

    private func limitGrab() {
        guard quitReply != nil, isGrabbing else { return }
        grabTimer?.invalidate()
        let timer = Timer(timeInterval: grabLimit, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.giveUpOnGrab() }
        }
        RunLoop.main.add(timer, forMode: .common)
        grabTimer = timer
    }

    private func giveUpOnGrab() {
        guard quitReply != nil, isGrabbing else { return }
        Logger.capture.error("Quitting without a screenshot that took too long")
        currentCapture = nil
        session = nil
        alerts.isHeld = false
        continueQuit()
    }

    private func limitCommands() {
        guard quitReply != nil, !commandsInFlight.isEmpty else { return }
        commandTimer?.invalidate()
        let timer = Timer(timeInterval: commandLimit, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopCommands() }
        }
        RunLoop.main.add(timer, forMode: .common)
        commandTimer = timer
    }

    private func stopCommands() {
        guard quitReply != nil else { return }
        commandsInFlight.values.forEach { $0.stop() }
    }

    // An alert keeps clicks from every preview, so none may time out behind it.
    private func updateHolds() {
        let held = quitReply != nil || !alerts.isIdle
        previews.forEach { $0.holdForAlert(held) }
    }

    private func continueQuit() {
        guard quitReply != nil, exportsInFlight == 0, !isGrabbing, alerts.isIdle else { return }
        guard let preview = unhandledPreview else { return finishQuit(true) }
        guard currentCapture == nil else { return }
        alerts.ask(.unsaved(in: preview.disposition.saveRequestOnQuit(store.settings).saving.location)) { choice in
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
        grabTimer?.invalidate()
        commandTimer?.invalidate()
        updateHolds()
        reply(quits)
    }

    private func runExport(_ request: ExportRequest, _ capture: Capture, _ onFinish: @escaping @MainActor (ExportFailure?) -> Void) {
        exportsInFlight += 1
        lastExport += 1
        let id = lastExport
        if request.command != nil { commandsInFlight[id] = capture.source.commands }
        export(request, capture) { failure in
            self.exportsInFlight -= 1
            self.commandsInFlight[id] = nil
            onFinish(failure)
            self.continueQuit()
        }
        if request.command != nil { limitCommands() }
    }

    private func exportWithoutPreview(_ request: ExportRequest, _ capture: Capture) {
        runExport(request, capture) { failure in
            guard let failure else { return }
            var disposition = CaptureDisposition()
            disposition.ended(request, failure)
            self.reportLoss(of: capture, disposition, failure)
        }
    }

    private func reportLoss(of capture: Capture, _ disposition: CaptureDisposition, _ failure: ExportFailure) {
        if failure.wasStopped, quitReply != nil { return offerToSave(capture, disposition) }
        finishQuit(false)
        alerts.ask(.exportFailed(failure)) { choice in
            if choice == .keep {
                self.finishQuit(false)
                self.openPreview(of: capture, disposition: disposition, autoHides: false)
            }
            self.continueQuit()
        }
    }

    private func offerToSave(_ capture: Capture, _ disposition: CaptureDisposition) {
        guard !disposition.isHandled else { return }
        let request = disposition.saveRequest(store.settings)
        alerts.ask(.unsaved(in: request.saving.location)) { choice in
            if choice == .keep { self.exportWithoutPreview(request, capture) }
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
