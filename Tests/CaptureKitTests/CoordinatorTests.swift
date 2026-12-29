import AppKit
import Testing
@testable import CaptureKit

@MainActor
final class CoordinatorTests {
    @MainActor
    private final class Log {
        var requests: [ExportRequest] = []
        var exports: [(set: ExportSet, date: Date)] = []
        var presented: [PreviewPanel] = []
        var written: [ExportSet] { exports.map(\.set).filter { !$0.isEmpty } }
    }

    private let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
    private let store: SettingsStore
    private let log = Log()
    private let coordinator: Coordinator
    private let screen: NSScreen

    init() throws {
        _ = NSApplication.shared
        store = SettingsStore(defaults: try #require(UserDefaults(suiteName: suite)))
        screen = try #require(NSScreen.screens.first)
        coordinator = Coordinator(
            store: store,
            export: { [log] request, capture, _ in
                log.requests.append(request)
                log.exports.append((request.exports, capture.date))
            },
            present: { [log] in log.presented.append($0) }
        )
    }

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }

    private func makeCapture(at time: TimeInterval = 0) -> Capture {
        Capture(image: SamplePreviewImage.make(dark: false), scale: 2, screen: screen, date: Date(timeIntervalSince1970: time))
    }

    @Test func captureOpensAPreviewAndTheTimeoutActionRunsOnIt() throws {
        store.update { $0.timeoutAction = CustomAction.saveAndCopy.actionID }
        coordinator.deliver(makeCapture(), toClipboard: false)
        #expect(log.presented.count == 1 && log.exports.isEmpty)
        try #require(coordinator.result).timeRanOut()
        #expect(log.written == [[.save, .copy]])
        #expect(coordinator.result == nil)
    }

    private nonisolated static let timerChoices: [(ActionID, ExportSet)] = [
        (.save, .save), (.copy, .copy), (.discard, []), (CustomAction.saveAndCopy.actionID, [.save, .copy]),
        (.custom("cut"), .copy), (.custom("nothing"), []),
    ]

    @Test(arguments: timerChoices)
    func immediatelyRunsTheActionWithoutAPreview(action: ActionID, exports: ExportSet) {
        store.update {
            $0.customActions += [CustomAction(id: "cut", name: "", copies: true, discards: true), CustomAction(id: "nothing", name: "")]
            $0.hideDelay = .immediately
            $0.timeoutAction = action
        }
        coordinator.deliver(makeCapture(), toClipboard: false)
        #expect(log.exports.map(\.set) == [exports])
        #expect(log.presented.isEmpty && coordinator.result == nil)
    }

    @Test func eachCaptureUsesTheSavingSettingsOfItsAction() throws {
        var own = SavingSettings()
        own.scale = .standard
        store.update {
            $0.customActions[0].useDefaultSaving(false, defaults: own)
            $0.saving.name = NameTemplate("{app}")
        }
        let defaults = store.settings.saving, seeded = CustomAction.saveAndCopy.actionID
        coordinator.deliver(makeCapture(), toClipboard: true)
        coordinator.deliver(makeCapture(), toClipboard: false)
        try #require(coordinator.result).perform(.save)
        try #require(coordinator.result).perform(seeded)
        coordinator.deliver(makeCapture(), toClipboard: false)
        store.update { $0.timeoutAction = seeded }
        try #require(coordinator.result).timeRanOut()
        store.update { $0.hideDelay = .immediately }
        coordinator.deliver(makeCapture(), toClipboard: false)
        let chain = ExportRequest(exports: [.save, .copy], saving: own, action: seeded)
        #expect(log.requests == [
            ExportRequest(exports: .copy, saving: defaults, action: .copy), ExportRequest(exports: .save, saving: defaults), chain, chain, chain,
        ])
    }

    @Test func clipboardCaptureLeavesAnOpenPreviewAlone() {
        coordinator.deliver(makeCapture(), toClipboard: false)
        let open = coordinator.result
        coordinator.deliver(makeCapture(at: 1), toClipboard: true)
        #expect(log.written == [.copy])
        #expect(open != nil && coordinator.result === open)
    }

    @Test func aNewCaptureSavesAnUnhandledPreview() {
        store.update { $0.timeoutAction = .discard }
        coordinator.deliver(makeCapture(at: 1), toClipboard: false)
        coordinator.deliver(makeCapture(at: 2), toClipboard: false)
        #expect(log.written == [.save])
        #expect(log.exports.first?.date == Date(timeIntervalSince1970: 1))
        #expect(coordinator.result === log.presented.last)
    }

    @Test func aNewCaptureDoesNotSaveAHandledPreviewAgain() throws {
        coordinator.deliver(makeCapture(at: 1), toClipboard: false)
        try #require(coordinator.result).perform(.copy)
        coordinator.deliver(makeCapture(at: 2), toClipboard: false)
        #expect(log.written == [.copy])
    }

    @Test func settingsWindowChangesReachAnOpenPreview() throws {
        coordinator.deliver(makeCapture(), toClipboard: false)
        let panel = try #require(coordinator.result)
        let window = SettingsWindowController(store: store).makeWindow()
        defer { window.close() }
        let content = try #require(window.contentView as? SettingsView).general

        let corner = try #require(content.cornerCard.subviews.compactMap { $0 as? ChoicePopUp<ActionID?> }
            .first { $0.accessibilityLabel() == "Top right corner" })
        choose("Save", in: corner)
        #expect(panel.view.corners.topRight == .save)

        choose("Copy", in: content.timingCard.actionPopUp)
        choose("Immediately", in: content.timingCard.delayPopUp)
        #expect(log.written == [.copy])
        #expect(coordinator.result == nil)
        #expect(content.timingCard.actionLabel.stringValue == "After capture")
    }

    @Test func displayChangesPutAnOpenPreviewBackInTheCorner() throws {
        coordinator.deliver(makeCapture(), toClipboard: false)
        let window = try #require(coordinator.result?.view.window)
        window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #expect(window.frame.maxX == screen.visibleFrame.maxX - 16)
        #expect(window.frame.minY == screen.visibleFrame.minY + 16)
    }

    private func choose<Value>(_ title: String, in popUp: ChoicePopUp<Value>) {
        popUp.selectItem(withTitle: title)
        popUp.sendAction(popUp.action, to: popUp.target)
    }
}
