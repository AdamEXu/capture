import AppKit
import ImageIO
import Testing
@testable import CaptureKit

@MainActor
final class ActionCommandTests {
    @MainActor
    private final class Presenter: AlertPresenter {
        var shown: [CaptureAlert] = []
        var answers: [@MainActor (AlertChoice) -> Void] = []

        func present(_ alert: CaptureAlert, then answer: @escaping @MainActor (AlertChoice) -> Void) {
            shown.append(alert)
            answers.append(answer)
        }

        func bringToFront() {}
        func finish() {}
        func answer(_ choice: AlertChoice) { answers.removeFirst()(choice) }
    }

    @MainActor
    private final class Counter {
        var failures = 0
        var finished = 0
        var replies: [Bool] = []
    }

    private nonisolated static let border = "cp {input} {output} && sips -z 30 40 {output}"
    private static let id = ActionID.custom("command")

    private let fixture: ToolFixture
    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let store: SettingsStore
    private let pasteboard = NSPasteboard(name: NSPasteboard.Name("capture.tests.\(UUID().uuidString)"))
    private let presenter = Presenter()
    private let counter = Counter()
    private var coordinator: Coordinator
    private let export: Exporter
    private let screen: NSScreen

    init() throws {
        _ = NSApplication.shared
        fixture = try ToolFixture()
        store = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        screen = try #require(NSScreen.screens.first)
        let exporter = ImageExport.exporter(
            to: pasteboard, encoder: ImageEncoder(),
            run: { try await CommandRunner.run($0, on: $1, scale: $2, shell: LoginShell(path: "/bin/sh")) },
            onFailure: { [counter] in counter.failures += 1 }
        )
        export = { [counter] request, capture, onFinish in
            exporter(request, capture) {
                counter.finished += 1
                onFinish($0)
            }
        }
        coordinator = Coordinator(store: store, export: export, alerts: presenter, commandLimit: 60, present: { _ in })
        store.update {
            $0.saving.location = fixture.folder.appendingPathComponent("saved")
            $0.saving.name = NameTemplate("{size}")
        }
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    private var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: fixture.path("saved"))) ?? []).sorted()
    }

    private var runs: Int { fixture.text("runs").split(separator: "\n").count }

    private func counted(_ command: String) -> String { "echo run >> '\(fixture.path("runs"))'; \(command)" }

    private func setCommand(_ command: String, saves: Bool = false, copies: Bool = false, discards: Bool = false) {
        var action = CustomAction(id: "command", name: "Border", saves: saves, copies: copies, discards: discards)
        action.runsCommand = true
        action.command = command
        store.update { $0.customActions = [action] }
    }

    private func makeCapture() -> Capture {
        Capture(image: ToolFixture.image(width: 80, height: 60), scale: 2, screen: screen, date: Date(timeIntervalSince1970: 0))
    }

    private func openPreview() throws -> PreviewPanel {
        coordinator.deliver(makeCapture(), toClipboard: false)
        return try #require(coordinator.result)
    }

    private func perform(_ exports: ExportSet, _ command: String, on capture: Capture) async -> ExportFailure? {
        let request = ExportRequest(exports: exports, saving: store.settings.saving, command: command, action: Self.id)
        return await withCheckedContinuation { continuation in
            export(request, capture) { continuation.resume(returning: $0) }
        }
    }

    private func copiedSize() throws -> CGSize {
        let data = try #require(pasteboard.data(forType: .png))
        let image = try #require(ScratchPNG.decode(data))
        return CGSize(width: image.width, height: image.height)
    }

    @Test func laterStepsGetTheChangedImage() async throws {
        store.update { $0.saving.choose(.jpeg) }
        #expect(await perform([.save, .copy], Self.border, on: makeCapture()) == nil)
        #expect(files == ["40x30.jpg"])
        #expect(try copiedSize() == CGSize(width: 40, height: 30))
        let source = try #require(CGImageSourceCreateWithURL(fixture.folder.appendingPathComponent("saved/40x30.jpg") as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
    }

    @Test func standardScaleAppliesAfterTheCommand() async throws {
        store.update { $0.saving.scale = .standard }
        #expect(await perform(.copy, Self.border, on: makeCapture()) == nil)
        #expect(try copiedSize() == CGSize(width: 20, height: 15))
    }

    @Test func withoutOutputTheOriginalCarriesOn() async throws {
        #expect(await perform(.save, "true", on: makeCapture()) == nil)
        #expect(files == ["80x60.png"])
    }

    @Test(arguments: ["echo Broken; exit 3", "echo Broken > {output}"])
    func aFailedCommandStopsTheStepsAfterIt(command: String) async throws {
        let failure = try #require(await perform([.save, .copy], command, on: makeCapture()))
        #expect(failure.exports == [.save, .copy] && failure.command?.isEmpty == false)
        #expect(CaptureAlert.exportFailed(failure).title == "Couldn't run the command")
        #expect(files.isEmpty && pasteboard.data(forType: .png) == nil && counter.failures == 1)
    }

    @Test func aRetryRunsNeitherAFinishedCommandNorAFinishedSaveAgain() async throws {
        setCommand(counted(Self.border), saves: true, copies: true)
        store.update {
            $0.closesAfterExport = false
            $0.saving.location = URL(fileURLWithPath: fixture.path("runs"))
        }
        let panel = try openPreview()
        panel.perform(Self.id)
        #expect(await eventually { counter.finished == 1 })
        #expect(panel.disposition.failed == .save && runs == 1 && files.isEmpty)
        #expect(try copiedSize() == CGSize(width: 40, height: 30))

        store.update { $0.saving.location = fixture.folder.appendingPathComponent("saved") }
        panel.perform(Self.id)
        #expect(await eventually { counter.finished == 2 })
        panel.perform(Self.id)
        #expect(await eventually { counter.finished == 3 })
        #expect(runs == 1 && files == ["40x30.png"] && panel.disposition.saved)
    }

    @Test func aFailedCommandIsRunAgain() async throws {
        let capture = makeCapture(), flag = fixture.path("ready")
        let command = counted("[ -e '\(flag)' ] && \(Self.border)")
        #expect(await perform(.save, command, on: capture) != nil)
        try fixture.script("ready", "")
        #expect(await perform(.save, command, on: capture) == nil)
        #expect(runs == 2 && files == ["40x30.png"])
    }

    @Test func aCommandOnItsOwnRunsEachTime() async throws {
        let capture = makeCapture()
        for _ in 1...2 { #expect(await perform([], counted("true"), on: capture) == nil) }
        #expect(runs == 2 && files.isEmpty && pasteboard.data(forType: .png) == nil)
    }

    @Test(arguments: ["true", border])
    func aFinishedCommandLetsTheScreenshotGo(command: String) async throws {
        weak var image: CGImage?
        do {
            let capture = makeCapture()
            image = capture.image
            #expect(await perform([.save, .copy], command, on: capture) == nil)
        }
        #expect(await eventually { image == nil })
    }

    @Test func aNewCaptureLetsTheCommandFinish() async throws {
        setCommand("sleep 0.2; \(Self.border)", saves: true)
        let first = try openPreview()
        first.perform(Self.id)
        let second = try openPreview()
        #expect(coordinator.previews.map { $0 === second } == [true])
        #expect(await eventually { counter.finished == 1 })
        #expect(presenter.shown.isEmpty && files == ["40x30.png"])
    }

    @Test func aNewCaptureSavesTheOriginalWhenTheCommandSavesNothing() async throws {
        setCommand("sleep 0.2; exit 1")
        try openPreview().perform(Self.id)
        _ = try openPreview()
        #expect(await eventually { counter.finished == 2 })
        #expect(files == ["80x60.png"] && presenter.shown.map(\.title) == ["Couldn't run the command"])
    }

    @Test func dismissingMidCommandStillReportsItsFailure() async throws {
        setCommand("sleep 0.2; echo Broken; exit 1", saves: true)
        let panel = try openPreview()
        panel.perform(Self.id)
        panel.perform(.discard)
        #expect(coordinator.previews.isEmpty)
        #expect(await eventually { !presenter.shown.isEmpty })
        #expect(presenter.shown == [CaptureAlert(title: "Couldn't run the command", message: "Broken")])
        presenter.answer(.keep)
        let kept = try #require(coordinator.previews.first)
        #expect(!kept.disposition.isHandled)
        kept.perform(.save)
        #expect(await eventually { files == ["80x60.png"] })
    }

    @Test func immediatelyRunsTheCommandToo() async throws {
        setCommand(Self.border, saves: true, copies: true)
        store.update {
            $0.timeoutAction = Self.id
            $0.hideDelay = .immediately
        }
        coordinator.deliver(makeCapture(), toClipboard: false)
        #expect(await eventually { counter.finished == 1 })
        #expect(files == ["40x30.png"] && coordinator.previews.isEmpty)
        #expect(try copiedSize() == CGSize(width: 40, height: 30))
    }

    @Test func theNextCaptureRetriesAFailedSaveWithTheCommandsImage() async throws {
        setCommand(counted(Self.border), saves: true)
        store.update { $0.saving.location = URL(fileURLWithPath: fixture.path("runs")) }
        try openPreview().perform(Self.id)
        #expect(await eventually { counter.finished == 1 })
        store.update { $0.saving.location = fixture.folder.appendingPathComponent("saved") }
        _ = try openPreview()
        #expect(await eventually { files == ["40x30.png"] })
        #expect(runs == 1)
    }

    private func quit() -> Bool {
        coordinator.prepareToQuit { [counter] in counter.replies.append($0) }
    }

    private func startHanging(saves: Bool = false, discards: Bool = false) async throws {
        coordinator = Coordinator(store: store, export: export, alerts: presenter, commandLimit: 0.1, present: { _ in })
        setCommand("echo $$ > '\(fixture.path("pid"))'; sleep 60; true", saves: saves, discards: discards)
        try openPreview().perform(Self.id)
        try #require(await eventually { !fixture.text("pid").isEmpty })
    }

    @Test func quittingWaitsForAShortCommand() async throws {
        setCommand("sleep 0.1; \(Self.border)", saves: true)
        try openPreview().perform(Self.id)
        #expect(!quit())
        #expect(await eventually { counter.replies == [true] })
        #expect(files == ["40x30.png"] && presenter.shown.isEmpty)
    }

    @Test(arguments: [false, true])
    func quittingStopsAHangingCommandAndSavesTheOriginal(dismissed: Bool) async throws {
        try await startHanging(saves: true)
        if dismissed { coordinator.result?.perform(.discard) }
        #expect(!quit())
        #expect(await eventually { counter.replies == [true] })
        #expect(files == ["80x60.png"] && presenter.shown.isEmpty && counter.failures == 0)
        #expect(!isRunning(fixture.text("pid")))
    }

    @Test(arguments: [false, true])
    func quittingDuringACommandThatSavesNothingAsks(dismissed: Bool) async throws {
        try await startHanging(discards: true)
        if dismissed { coordinator.result?.perform(.discard) }
        #expect(!quit())
        #expect(await eventually { !presenter.shown.isEmpty })
        #expect(presenter.shown == [.unsaved(in: store.settings.saving.location)] && counter.replies.isEmpty)
        presenter.answer(.keep)
        #expect(await eventually { counter.replies == [true] })
        #expect(files == ["80x60.png"] && presenter.shown.count == 1)
    }

    @Test func quittingAfterAFailedCommandSavesTheOriginal() async throws {
        setCommand("exit 1", saves: true)
        store.update {
            $0.customActions[0].useDefaultSaving(false, defaults: $0.saving)
            $0.customActions[0].ownSaving?.scale = .standard
        }
        let panel = try openPreview()
        panel.perform(Self.id)
        #expect(await eventually { counter.finished == 1 })
        #expect(!quit())
        #expect(presenter.shown == [.unsaved(in: store.settings.saving.location)])
        presenter.answer(.keep)
        #expect(await eventually { counter.replies == [true] })
        #expect(files == ["40x30.png"] && presenter.shown.count == 1)
    }

    @Test func aFileCutShortKeepsTheScreenshot() async throws {
        setCommand("size=$(wc -c < {input}); head -c $((size * 9 / 10)) {input} > {output}", saves: true)
        let panel = try openPreview()
        panel.perform(Self.id)
        #expect(await eventually { counter.finished == 1 })
        #expect(files.isEmpty && counter.failures == 1 && !panel.disposition.isHandled)
        #expect(coordinator.previews.count == 1)
    }

    @Test func aFailedCommandCancelsAQuit() async throws {
        setCommand("sleep 0.1; exit 1", saves: true)
        let panel = try openPreview()
        panel.perform(Self.id)
        panel.perform(.discard)
        #expect(!quit())
        #expect(await eventually { counter.replies == [false] })
        #expect(presenter.shown.map(\.title) == ["Couldn't run the command"])
    }
}

@MainActor
final class RunningCommandPanelTests {
    @MainActor
    private final class Log {
        var requests: [ExportRequest] = []
        var finishes: [@MainActor (ExportFailure?) -> Void] = []
        var closes = 0
    }

    private static let id = ActionID.custom("command")

    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let store: SettingsStore
    private let log = Log()
    private let screen: NSScreen

    init() throws {
        store = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        screen = try #require(NSScreen.screens.first)
    }

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    private func setAction(saves: Bool = true, discards: Bool = false) {
        var action = CustomAction(id: "command", name: "Border", saves: saves, discards: discards)
        action.runsCommand = true
        action.command = "border"
        var own = SavingSettings()
        own.scale = .standard
        action.useDefaultSaving(false, defaults: own)
        store.update {
            $0.customActions = [action]
            $0.corners.topRight = Self.id
        }
    }

    private func makePanel() -> PreviewPanel {
        PreviewPanel(
            capture: Capture(image: SamplePreviewImage.make(dark: false), scale: 2, screen: screen, date: Date()), store: store,
            export: { [log] request, _, onFinish in
                log.requests.append(request)
                log.finishes.append(onFinish)
            },
            onClose: { [log] _ in log.closes += 1 }
        )
    }

    @Test func aRunningCommandIgnoresRepeatsAndHoldsTheTimer() {
        setAction()
        let panel = makePanel()
        store.update { $0.hideDelay = .seconds(5) }
        #expect(panel.clock.fireTime != nil)
        panel.perform(Self.id)
        panel.perform(Self.id)
        #expect(log.requests.count == 1 && panel.view.busyBadge?.title == "Border" && panel.clock.fireTime == nil)
        panel.perform(.copy)
        #expect(log.requests.count == 2)
        log.finishes[1](nil)
        panel.confirmationEnded()
        #expect(log.closes == 0)
        log.finishes[0](nil)
        #expect(panel.view.busyBadge == nil && panel.clock.fireTime != nil)
        panel.confirmationEnded()
        #expect(log.closes == 1)
    }

    @Test(arguments: [false, true])
    func aFailedCommandKeepsThePreviewOpen(discards: Bool) {
        setAction(discards: discards)
        let panel = makePanel()
        store.update { $0.hideDelay = .seconds(5) }
        panel.perform(Self.id)
        log.finishes[0](ExportFailure(command: "Broken", exports: .save))
        panel.confirmationEnded()
        #expect(log.closes == 0 && panel.view.busyBadge == nil && panel.clock.fireTime == nil)
        #expect(!panel.disposition.isHandled)
        panel.perform(Self.id)
        #expect(log.requests[1] == log.requests[0])
        log.finishes[1](nil)
        panel.confirmationEnded()
        #expect(log.closes == 1)
    }

    @Test func aCommandOnItsOwnClosesThePreviewOnlyWithDiscard() {
        for discards in [false, true] {
            setAction(saves: false, discards: discards)
            let panel = makePanel()
            panel.perform(Self.id)
            #expect(log.closes == 0)
            log.finishes.last?(nil)
            panel.confirmationEnded()
            #expect(log.closes == (discards ? 1 : 0))
        }
    }

    @Test func everyWayToRunAnActionUsesItsSettings() throws {
        setAction()
        let expected = store.settings.request(for: Self.id, exports: .save)
        #expect(expected.command == "border" && expected.saving.scale == .standard)

        let clicked = makePanel()
        clicked.view.onAction?(Self.id)

        let fromMenu = makePanel()
        let menu = fromMenu.makeMenu()
        let index = try #require(menu.items.firstIndex { $0.title == "Border" })
        menu.performActionForItem(at: index)

        let assistive = makePanel()
        let actions = assistive.view.thumbnail.cell?.accessibilityCustomActions()
        let action = try #require(actions?.first { $0.name == "Border" })
        _ = action.handler?()

        store.update { $0.timeoutAction = Self.id }
        makePanel().timeRanOut()

        let failed = makePanel()
        failed.perform(Self.id)
        log.finishes.last?(ExportFailure(save: "Disk full"))
        failed.resolveForReplacement()

        let quitting = makePanel()
        quitting.perform(Self.id)
        log.finishes.last?(ExportFailure(save: "Disk full"))
        quitting.saveBeforeQuit()
        #expect(log.requests.count == 8 && log.requests.allSatisfy { $0 == expected })
    }

    @Test func theSaveToolTipNamesTheFolder() {
        let panel = makePanel()
        #expect(panel.view.actions.first?.toolTip == "Save to Desktop (⌘S)")
        store.update { $0.saving.location = URL(fileURLWithPath: "/tmp/Shots") }
        #expect(panel.view.actions.first?.toolTip == "Save to Shots (⌘S)")
        #expect(CaptureAlert.unsaved(in: store.settings.saving.location).message.hasSuffix("saves it to “Shots”."))
        #expect(CaptureAlert.unsaved(in: SavingSettings().location).message.hasSuffix("saves it to the Desktop."))
    }
}
