import AppKit
import Testing
@testable import CaptureKit

@MainActor
final class AlertTests {
    @MainActor
    private final class Presenter: AlertPresenter {
        var shown: [CaptureAlert] = []
        var answers: [@MainActor (AlertChoice) -> Void] = []
        var fronted = 0
        var finishes = 0

        func present(_ alert: CaptureAlert, then answer: @escaping @MainActor (AlertChoice) -> Void) {
            shown.append(alert)
            answers.append(answer)
        }

        func bringToFront() { fronted += 1 }
        func finish() { finishes += 1 }
        func answer(_ choice: AlertChoice) { answers.removeFirst()(choice) }
    }

    @MainActor
    private final class Exports {
        var sets: [ExportSet] = []
        var dates: [TimeInterval] = []
        var pending: [@MainActor (ExportFailure?) -> Void] = []

        func finish(_ failure: ExportFailure? = nil) { pending.removeFirst()(failure) }
    }

    private static let saveFailed = CaptureAlert(title: "Couldn't save the screenshot", message: "Disk full")
    private static let copyFailed = CaptureAlert(title: "Couldn't copy the screenshot", message: "Refused")
    private static let diskFull = ExportFailure(save: "Disk full")

    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let store: SettingsStore
    private let presenter = Presenter()
    private let exports = Exports()
    private let coordinator: Coordinator
    private let screen: NSScreen
    private var replies: [Bool] = []

    init() throws {
        _ = NSApplication.shared
        store = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        screen = try #require(NSScreen.screens.first)
        coordinator = Coordinator(
            store: store,
            export: { [exports] set, capture, onFinish in
                guard !set.isEmpty else { return onFinish(nil) }
                exports.sets.append(set)
                exports.dates.append(capture.date.timeIntervalSince1970)
                exports.pending.append(onFinish)
            },
            alerts: presenter,
            present: { _ in }
        )
    }

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    private func makeCapture(at time: TimeInterval = 0) -> Capture {
        Capture(image: SamplePreviewImage.make(dark: false), scale: 2, screen: screen, date: Date(timeIntervalSince1970: time))
    }

    @discardableResult
    private func openPreview(at time: TimeInterval = 0) throws -> PreviewPanel {
        coordinator.deliver(makeCapture(at: time), toClipboard: false)
        return try #require(coordinator.result)
    }

    private func quit() -> Bool {
        coordinator.prepareToQuit { self.replies.append($0) }
    }

    private func date(of panel: PreviewPanel?) -> TimeInterval? {
        panel?.capture.date.timeIntervalSince1970
    }

    @Test func aTimeoutSaveThatFailsAsksAndKeepBringsTheScreenshotBack() throws {
        try openPreview(at: 7).timeRanOut()
        #expect(coordinator.previews.isEmpty && presenter.shown.isEmpty)
        exports.finish(Self.diskFull)
        #expect(presenter.shown == [Self.saveFailed])
        presenter.answer(.keep)
        let kept = try #require(coordinator.previews.first)
        #expect(date(of: kept) == 7)
        #expect(!kept.disposition.isHandled)

        store.update { $0.hideDelay = .seconds(5) }
        store.update { $0.hideDelay = .immediately }
        #expect(coordinator.previews.first === kept && exports.sets == [.save])

        kept.perform(.save)
        exports.finish()
        kept.confirmationEnded()
        #expect(coordinator.previews.isEmpty)
        #expect(presenter.shown.count == 1 && presenter.finishes == 1)
    }

    @Test func discardDropsTheScreenshotWhichStaysInMemoryUntilThen() throws {
        weak var image: CGImage?
        try autoreleasepool {
            let capture = makeCapture()
            image = capture.image
            coordinator.deliver(capture, toClipboard: false)
            try #require(coordinator.result).timeRanOut()
            exports.finish(Self.diskFull)
        }
        #expect(image != nil && coordinator.previews.isEmpty)
        presenter.answer(.discard)
        #expect(coordinator.previews.isEmpty && exports.sets == [.save])
    }

    @Test func aSuccessfulTimeoutSaysNothing() throws {
        try openPreview().timeRanOut()
        exports.finish()
        #expect(presenter.shown.isEmpty && presenter.finishes == 0)
    }

    @Test func aReplacedPreviewThatFailsToSaveComesBackBesideTheNewOne() throws {
        try openPreview(at: 1)
        let new = try openPreview(at: 2)
        exports.finish(Self.diskFull)
        presenter.answer(.keep)
        #expect(coordinator.result === new)
        #expect(coordinator.previews.map { date(of: $0) } == [2, 1])
        #expect(!coordinator.previews[0].footprint.intersects(coordinator.previews[1].footprint))

        try openPreview(at: 3)
        #expect(coordinator.previews.map { date(of: $0) } == [1, 3])
        #expect(exports.dates == [1, 2])
    }

    @Test func immediatelyReportsAFailure() {
        store.update { $0.hideDelay = .immediately }
        coordinator.deliver(makeCapture(at: 4), toClipboard: false)
        exports.finish(Self.diskFull)
        #expect(presenter.shown == [Self.saveFailed])
        presenter.answer(.keep)
        #expect(coordinator.previews.map { date(of: $0) } == [4])
    }

    @Test func onlyTheFailedPartOfSaveAndCopyIsReported() throws {
        store.update { $0.timeoutAction = CustomAction.saveAndCopy.actionID }
        try openPreview().timeRanOut()
        exports.finish(ExportFailure(copy: "Refused"))
        try openPreview().timeRanOut()
        exports.finish(ExportFailure(save: "Disk full", copy: "Refused"))
        presenter.answer(.keep)
        #expect(presenter.shown == [Self.copyFailed, Self.saveFailed])
        #expect(coordinator.previews.first?.disposition.saved == true)
        presenter.answer(.keep)
        #expect(coordinator.previews.last?.disposition.isHandled == false)
    }

    @Test func aSaveStillRunningWhenThePreviewGoesIsReported() throws {
        store.update { $0.closesAfterExport = false }
        let panel = try openPreview()
        panel.perform(.save)
        panel.perform(.copy)
        panel.timeRanOut()
        exports.finish(Self.diskFull)
        #expect(presenter.shown.isEmpty)
        exports.finish()
        #expect(presenter.shown == [Self.saveFailed])
    }

    @Test func aFailureInAnOpenPreviewNeedsNoAlert() throws {
        let panel = try openPreview()
        panel.perform(.save)
        exports.finish(Self.diskFull)
        panel.confirmationEnded()
        #expect(presenter.shown.isEmpty && coordinator.result === panel)
    }

    @Test func aSaveStillRunningOnDiscardIsReported() throws {
        let panel = try openPreview(at: 6)
        panel.perform(.save)
        panel.perform(.discard)
        #expect(coordinator.previews.isEmpty)
        exports.finish(Self.diskFull)
        #expect(presenter.shown == [Self.saveFailed])
        presenter.answer(.keep)
        #expect(coordinator.previews.map { date(of: $0) } == [6])
    }

    @Test func discardAfterAFinishedOrFailedExportSaysNothing() throws {
        for failure in [nil, Self.diskFull] {
            let panel = try openPreview()
            panel.perform(.save)
            exports.finish(failure)
            panel.perform(.discard)
        }
        #expect(presenter.shown.isEmpty && coordinator.previews.isEmpty)
    }

    @Test func aDraggedOutPreviewReportsNothing() async throws {
        let panel = try openPreview()
        panel.perform(.save)
        panel.view.thumbnail.onDragBegan?()
        panel.view.thumbnail.onDragEnded?(true)
        for _ in 0..<100 where !coordinator.previews.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(coordinator.previews.isEmpty)
        exports.finish(Self.diskFull)
        #expect(presenter.shown.isEmpty)
    }

    @Test func aFailedClipboardCaptureIsReported() {
        coordinator.deliver(makeCapture(at: 8), toClipboard: true)
        #expect(!quit())
        exports.finish(ExportFailure(copy: "Refused"))
        #expect(presenter.shown == [Self.copyFailed] && replies == [false])
        presenter.answer(.keep)
        #expect(coordinator.previews.map { date(of: $0) } == [8])
    }

    @Test func previewsDoNotTimeOutBehindAnAlert() throws {
        store.update { $0.timeoutAction = .save }
        try openPreview(at: 1).timeRanOut()
        try openPreview(at: 2).timeRanOut()
        let open = try openPreview(at: 3)
        store.update { $0.hideDelay = .seconds(5) }
        #expect(open.clock.fireTime != nil)
        exports.finish(Self.diskFull)
        #expect(open.clock.fireTime == nil)
        exports.finish(Self.diskFull)
        presenter.answer(.discard)
        #expect(presenter.shown.count == 2 && open.clock.fireTime == nil)
        presenter.answer(.discard)
        #expect(open.clock.fireTime != nil)
    }

    @Test func aCancelledQuitRestartsTheTimers() throws {
        try openPreview(at: 1).timeRanOut()
        let open = try openPreview(at: 2)
        store.update { $0.hideDelay = .seconds(5) }
        #expect(!quit())
        #expect(open.clock.fireTime == nil)
        exports.finish(Self.diskFull)
        #expect(replies == [false] && open.clock.fireTime == nil)
        presenter.answer(.discard)
        #expect(open.clock.fireTime != nil)
    }

    @Test func severalFailuresQueue() throws {
        for time in 1...3 { try openPreview(at: TimeInterval(time)).timeRanOut() }
        for _ in 1...3 { exports.finish(Self.diskFull) }
        #expect(presenter.shown.count == 1)
        presenter.answer(.keep)
        #expect(presenter.shown.count == 2 && presenter.finishes == 0)
        presenter.answer(.discard)
        presenter.answer(.keep)
        #expect(presenter.shown.count == 3 && presenter.finishes == 1)
        #expect(coordinator.previews.map { date(of: $0) } == [1, 3])
    }

    @Test func alertsWaitForARegionCaptureToEnd() throws {
        try openPreview(at: 1).timeRanOut()
        let shot = coordinator.captureBegan()
        exports.finish(Self.diskFull)
        #expect(presenter.shown.isEmpty)
        coordinator.captureEnded(shot, with: nil, toClipboard: false)
        #expect(presenter.shown == [Self.saveFailed])
    }

    @Test func aCaptureStartedDuringAnAlertBringsTheAlertForward() throws {
        try openPreview().timeRanOut()
        exports.finish(Self.diskFull)
        coordinator.start(region: true, toClipboard: false, triggeredAt: 0)
        #expect(presenter.fronted == 1)
    }

    @Test func quittingWithNothingUnsavedNeverAsks() throws {
        #expect(quit())
        store.update { $0.closesAfterExport = false }
        for action in [ActionID.save, .copy] {
            let panel = try openPreview()
            panel.perform(action)
            exports.finish()
            #expect(quit())
            panel.close()
        }
        #expect(presenter.shown.isEmpty && replies.isEmpty)
    }

    @Test func quittingWithAnUnsavedPreviewSavesItOnKeep() throws {
        try openPreview(at: 5)
        #expect(!quit())
        #expect(presenter.shown == [.unsaved] && replies.isEmpty)
        presenter.answer(.keep)
        #expect(exports.sets == [.save] && exports.dates == [5] && replies.isEmpty)
        exports.finish()
        #expect(replies == [true])
    }

    @Test func quittingWithAnUnsavedPreviewDropsItOnDiscard() throws {
        try openPreview()
        #expect(!quit())
        presenter.answer(.discard)
        #expect(replies == [true] && exports.sets.isEmpty && coordinator.previews.isEmpty)
    }

    @Test func aFailedSaveOnQuitCancelsItAndAsks() throws {
        try openPreview(at: 5)
        #expect(!quit())
        presenter.answer(.keep)
        exports.finish(Self.diskFull)
        #expect(replies == [false])
        #expect(presenter.shown == [.unsaved, Self.saveFailed])
        presenter.answer(.keep)
        #expect(coordinator.previews.map { date(of: $0) } == [5])

        #expect(!quit())
        presenter.answer(.discard)
        #expect(replies == [false, true])
    }

    @Test func quittingWaitsForASaveInFlight() throws {
        let panel = try openPreview()
        panel.perform(.save)
        #expect(!quit())
        #expect(presenter.shown.isEmpty && replies.isEmpty)
        exports.finish()
        #expect(replies == [true] && presenter.shown.isEmpty)
    }

    @Test func quittingWaitsForAClipboardCaptureInFlight() {
        coordinator.deliver(makeCapture(), toClipboard: true)
        #expect(!quit())
        exports.finish()
        #expect(replies == [true])
    }

    @Test func aFailedSaveInAnOpenPreviewIsAskedAboutOnQuit() throws {
        try openPreview().perform(.save)
        #expect(!quit())
        exports.finish(Self.diskFull)
        #expect(presenter.shown == [.unsaved] && replies.isEmpty)
    }

    @Test func quittingAsksAboutEveryUnsavedPreview() throws {
        try openPreview(at: 1).timeRanOut()
        exports.finish(Self.diskFull)
        presenter.answer(.keep)
        try openPreview(at: 2)
        #expect(!quit())
        presenter.answer(.keep)
        exports.finish()
        #expect(presenter.shown == [Self.saveFailed, .unsaved, .unsaved] && replies.isEmpty)
        presenter.answer(.discard)
        #expect(replies == [true] && exports.dates == [1, 1])
    }

    @Test func quittingDuringARegionCaptureAsksOnceItEnds() throws {
        try openPreview(at: 1)
        let shot = coordinator.captureBegan()
        #expect(!quit())
        #expect(presenter.shown.isEmpty && replies.isEmpty)
        coordinator.captureEnded(shot, with: makeCapture(at: 2), toClipboard: false)
        #expect(exports.dates == [1] && presenter.shown.isEmpty)
        exports.finish()
        #expect(presenter.shown == [.unsaved])
        presenter.answer(.keep)
        exports.finish()
        #expect(exports.dates == [1, 2] && replies == [true])
    }

    @Test func quittingWaitsForAScreenshotBeingTaken() throws {
        let shot = coordinator.captureBegan()
        #expect(!quit())
        #expect(replies.isEmpty)
        coordinator.captureEnded(shot, with: makeCapture(at: 9), toClipboard: false)
        #expect(presenter.shown == [.unsaved] && replies.isEmpty)
        presenter.answer(.keep)
        exports.finish()
        #expect(exports.dates == [9] && replies == [true])
    }

    @Test func quittingWaitsForAPickedWindowButNotForASelection() {
        let session = RegionSession(displays: [], date: Date()) { _ in }
        let shot = coordinator.captureBegan()
        #expect(!quit())
        coordinator.beginSelecting(in: session)
        #expect(replies == [true])
        #expect(quit())
        session.cancel()
        #expect(!quit())
        coordinator.captureEnded(shot, with: nil, toClipboard: false)
        #expect(replies == [true, true])
    }

    @Test func aTimedSaveAndDiscardThatFailsComesBack() throws {
        let action = CustomAction(name: "File away", saves: true, discards: true)
        store.update {
            $0.customActions.append(action)
            $0.timeoutAction = action.actionID
        }
        try openPreview(at: 3).timeRanOut()
        exports.finish(Self.diskFull)
        #expect(presenter.shown == [Self.saveFailed])
        presenter.answer(.keep)
        #expect(coordinator.previews.map { date(of: $0) } == [3])

        store.update { $0.hideDelay = .immediately }
        coordinator.deliver(makeCapture(at: 4), toClipboard: false)
        exports.finish(Self.diskFull)
        presenter.answer(.keep)
        #expect(coordinator.previews.map { date(of: $0) } == [3, 4])
    }

    @Test func aChainWhoseSaveFailedIsSavedAgainOnReplacement() throws {
        for discards in [false, true] {
            exports.sets = []
            store.update { $0.customActions[0].discards = discards }
            try openPreview(at: 1).perform(CustomAction.saveAndCopy.actionID)
            exports.finish(Self.diskFull)
            #expect(coordinator.previews.count == 1 && presenter.shown.isEmpty)
            try openPreview(at: 2).perform(.discard)
            #expect(exports.sets == [[.save, .copy], .save])
            exports.finish()
        }
        try openPreview(at: 3).perform(CustomAction.saveAndCopy.actionID)
        exports.finish(Self.diskFull)
        try openPreview(at: 4)
        exports.finish(Self.diskFull)
        #expect(presenter.shown == [Self.saveFailed])
    }

    @Test func aChainWhoseSaveFailedIsAskedAboutOnQuit() throws {
        store.update { $0.closesAfterExport = false }
        let panel = try openPreview(at: 1)
        panel.perform(CustomAction.saveAndCopy.actionID)
        exports.finish(Self.diskFull)
        panel.perform(.copy)
        exports.finish()
        #expect(!quit())
        #expect(presenter.shown == [.unsaved])
        presenter.answer(.keep)
        #expect(exports.sets == [[.save, .copy], .copy, .save])
        exports.finish()
        #expect(replies == [true])
    }

    @Test func aSecondTrySettlesAFailedChain() throws {
        store.update { $0.closesAfterExport = false }
        try openPreview(at: 1).perform(CustomAction.saveAndCopy.actionID)
        exports.finish(Self.diskFull)
        coordinator.result?.perform(.save)
        exports.finish()
        #expect(quit())
        try openPreview(at: 2)
        #expect(exports.sets == [[.save, .copy], .save])
    }

    @Test func aKeptScreenshotThatOnlyCopiedIsAskedAboutOnQuit() throws {
        store.update { $0.timeoutAction = CustomAction.saveAndCopy.actionID }
        try openPreview(at: 1).timeRanOut()
        exports.finish(Self.diskFull)
        presenter.answer(.keep)
        store.update { $0.hideDelay = .immediately }
        coordinator.deliver(makeCapture(at: 2), toClipboard: false)
        exports.finish(Self.diskFull)
        presenter.answer(.keep)
        #expect(!quit())
        presenter.answer(.discard)
        presenter.answer(.discard)
        #expect(presenter.shown == [Self.saveFailed, Self.saveFailed, .unsaved, .unsaved] && replies == [true])
    }

    private func makeImpatientCoordinator() -> Coordinator {
        Coordinator(
            store: store, export: { [exports] set, _, onFinish in
                exports.sets.append(set)
                exports.pending.append(onFinish)
            },
            alerts: presenter, grabLimit: 0.05, present: { _ in }
        )
    }

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func aStuckScreenshotStopsHoldingUpAQuit() async throws {
        let coordinator = makeImpatientCoordinator()
        _ = coordinator.captureBegan()
        #expect(!coordinator.prepareToQuit { self.replies.append($0) })
        #expect(replies.isEmpty)
        try await wait { !replies.isEmpty }
        #expect(replies == [true])
    }

    @Test func aQuitStillAsksAboutPreviewsAfterGivingUpOnAStuckScreenshot() async throws {
        let coordinator = makeImpatientCoordinator()
        coordinator.deliver(makeCapture(at: 1), toClipboard: false)
        let stuck = coordinator.captureBegan()
        #expect(!coordinator.prepareToQuit { self.replies.append($0) })
        try await wait { !presenter.shown.isEmpty }
        #expect(presenter.shown == [.unsaved] && replies.isEmpty)
        presenter.answer(.keep)
        exports.finish(Self.diskFull)
        presenter.answer(.discard)
        #expect(replies == [false])

        let next = coordinator.captureBegan()
        coordinator.captureEnded(stuck, with: makeCapture(at: 2), toClipboard: false)
        #expect(coordinator.previews.map { date(of: $0) } == [2])
        #expect(!coordinator.prepareToQuit { self.replies.append($0) })
        #expect(presenter.shown.count == 2)
        coordinator.captureEnded(next, with: nil, toClipboard: false)
        #expect(presenter.shown.count == 3)
    }

    @Test func aStuckWindowPickedDuringAQuitStopsHoldingItUp() async throws {
        let coordinator = makeImpatientCoordinator()
        let session = RegionSession(displays: [], date: Date()) { _ in }
        coordinator.deliver(makeCapture(), toClipboard: false)
        _ = coordinator.captureBegan()
        coordinator.beginSelecting(in: session)
        #expect(!coordinator.prepareToQuit { self.replies.append($0) })
        try await Task.sleep(for: .milliseconds(150))
        #expect(presenter.shown.isEmpty)
        session.cancel()
        session.onPick?()
        try await wait { !presenter.shown.isEmpty }
        #expect(presenter.shown == [.unsaved])
    }

    @Test func keepingAFailedSaveWhileQuittingCancelsTheQuit() throws {
        try openPreview().timeRanOut()
        exports.finish(Self.diskFull)
        #expect(!quit())
        #expect(replies.isEmpty)
        presenter.answer(.keep)
        #expect(replies == [false] && coordinator.previews.count == 1)
    }

    @Test func discardingAFailedSaveWhileQuittingQuits() throws {
        try openPreview().timeRanOut()
        exports.finish(Self.diskFull)
        #expect(!quit())
        presenter.answer(.discard)
        #expect(replies == [true])
    }

    @Test func alertsOfferKeepOnReturnAndADestructiveDiscard() {
        let alert = CaptureAlert.exportFailed(Self.diskFull).makeAlert()
        #expect(alert.messageText == "Couldn't save the screenshot" && alert.informativeText == "Disk full")
        #expect(alert.buttons.map(\.title) == ["Keep", "Discard"])
        #expect(alert.buttons.map(\.keyEquivalent) == ["\r", ""])
        #expect(alert.buttons.map(\.hasDestructiveAction) == [false, true])
        #expect(CaptureAlert.unsaved.title == "Keep this screenshot?" && CaptureAlert.unsaved.message.contains("hasn't been saved"))
        #expect(CaptureAlert.choice(for: .alertFirstButtonReturn) == .keep)
        #expect(CaptureAlert.choice(for: .alertSecondButtonReturn) == .discard)
        #expect(CaptureAlert.choice(for: .abort) == .keep)
    }

    @Test func aFailedWriteGivesTheSystemsReason() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("capture.tests.\(UUID().uuidString)")
        let reason = try #require(ImageExport.save(Data([1]), name: "Capture", in: directory))
        #expect(!reason.isEmpty)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(ImageExport.save(Data([1]), name: "Capture", in: directory) == nil)
    }
}
