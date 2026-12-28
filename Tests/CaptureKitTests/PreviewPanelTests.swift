import AppKit
import Testing
@testable import CaptureKit

@MainActor
final class PreviewPanelTests {
    @MainActor
    private final class Log {
        var exports: [ExportSet] = []
        var closes = 0
        var finish: (@MainActor (ExportFailure?) -> Void)?
        var written: [ExportSet] { exports.filter { !$0.isEmpty } }
    }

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

    private func makePanel(width: Int = 1200, height: Int = 800) throws -> PreviewPanel {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let panel = PreviewPanel(
            capture: Capture(image: image, scale: 2, screen: screen, date: Date()), store: store,
            export: { [log] exports, _, onFinish in
                log.exports.append(exports)
                log.finish = onFinish
            },
            onClose: { [log] _ in log.closes += 1 }
        )
        panel.view.layoutSubtreeIfNeeded()
        return panel
    }

    private func hover(_ panel: PreviewPanel) throws {
        let frame = try #require(panel.view.window?.frame)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        panel.pointer = { point }
        panel.pointerMoved()
    }

    @Test func savingTwiceWritesOneFileAndKeepsThePreview() throws {
        store.update { $0.closesAfterExport = false }
        let panel = try makePanel()
        panel.perform(.save)
        panel.perform(.save)
        #expect(log.exports == [.save])
        #expect(log.closes == 0)
    }

    @Test func aFailedSaveCanBeRetried() throws {
        let panel = try makePanel()
        panel.perform(.save)
        log.finish?(.init(save: "Disk full"))
        panel.perform(.save)
        #expect(log.exports == [.save, .save])
        panel.timeRanOut()
        #expect(log.written == [.save, .save])
    }

    @Test func aFailedSaveStopsTheTimerUntilARetryWorks() throws {
        store.update {
            $0.timeoutAction = .discard
            $0.closesAfterExport = false
        }
        let panel = try makePanel()
        store.update { $0.hideDelay = .seconds(5) }
        #expect(panel.clock.fireTime != nil)
        panel.perform(.save)
        log.finish?(.init(save: "Disk full"))
        #expect(panel.clock.fireTime == nil)
        panel.perform(.copy)
        log.finish?(nil)
        #expect(panel.clock.fireTime == nil)
        store.update { $0.hideDelay = .immediately }
        store.update { $0.hideDelay = .seconds(10) }
        #expect(log.closes == 0 && panel.clock.fireTime == nil)
        panel.perform(.save)
        log.finish?(nil)
        #expect(panel.clock.fireTime != nil)
    }

    @Test func aFailedSaveIsTriedAgainOnReplacement() throws {
        let replaced = try makePanel()
        replaced.perform(.save)
        log.finish?(.init(save: "Disk full"))
        replaced.resolveForReplacement()
        #expect(log.exports == [.save, .save])
    }

    @Test(arguments: [PreviewAction.save, .copy])
    func aFinishedExportClosesThePreviewAfterTheCheckmark(action: PreviewAction) throws {
        let panel = try makePanel()
        panel.perform(action)
        log.finish?(nil)
        #expect(log.closes == 0)
        panel.confirmationEnded()
        #expect(log.closes == 1)
        #expect(log.exports == [action.exports])
    }

    @Test func theCheckmarkTimerClosesThePreview() async throws {
        let panel = try makePanel()
        panel.perform(.copy)
        log.finish?(nil)
        for _ in 0..<100 where log.closes == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(log.closes == 1)
        _ = panel
    }

    @Test func aSlowSaveClosesThePreviewOnlyOnceItIsWritten() throws {
        let panel = try makePanel()
        panel.perform(.save)
        panel.confirmationEnded()
        #expect(log.closes == 0)
        log.finish?(nil)
        #expect(log.closes == 1)
    }

    @Test func aFailedSaveKeepsThePreviewOpenUntilARetryWorks() throws {
        let panel = try makePanel()
        panel.perform(.save)
        log.finish?(.init(save: "Disk full"))
        panel.confirmationEnded()
        #expect(log.closes == 0)
        panel.perform(.save)
        log.finish?(nil)
        panel.confirmationEnded()
        #expect(log.closes == 1)
    }

    @Test func aFailedSaveKeepsThePreviewOpenEvenWhenACopyWorked() throws {
        let panel = try makePanel()
        panel.perform(.copy)
        let finishCopy = log.finish
        panel.perform(.save)
        finishCopy?(nil)
        panel.confirmationEnded()
        #expect(log.closes == 0)
        log.finish?(.init(save: "Disk full"))
        #expect(log.closes == 0)
    }

    @Test func closingAfterCopyOrSaveFollowsTheSettingAtOnce() throws {
        store.update { $0.closesAfterExport = false }
        let panel = try makePanel()
        panel.perform(.save)
        log.finish?(nil)
        panel.confirmationEnded()
        #expect(log.closes == 0)

        store.update { $0.closesAfterExport = true }
        panel.confirmationEnded()
        #expect(log.closes == 0)
        panel.perform(.copy)
        log.finish?(nil)
        store.update { $0.closesAfterExport = false }
        panel.confirmationEnded()
        #expect(log.closes == 0)

        store.update { $0.closesAfterExport = true }
        panel.perform(.save)
        panel.confirmationEnded()
        #expect(log.closes == 1)
        #expect(log.exports == [.save, .copy])
    }

    @Test func aDragDelaysClosing() throws {
        let panel = try makePanel()
        panel.perform(.copy)
        log.finish?(nil)
        panel.view.thumbnail.onDragBegan?()
        panel.confirmationEnded()
        #expect(log.closes == 0)
        panel.view.thumbnail.onDragEnded?(false)
        #expect(log.closes == 1)
    }

    @Test func theCheckmarkShowsAwayFromThePointer() throws {
        let panel = try makePanel()
        panel.perform(.save)
        #expect(panel.view.targetButtons.contains { $0.action == .save })
        panel.pointer = { CGPoint(x: -5000, y: -5000) }
        panel.pointerMoved()
        #expect(!panel.view.targetButtons.isEmpty)
        log.finish?(.init(save: "Disk full"))
        #expect(panel.view.targetButtons.isEmpty)
    }

    @Test func timeoutActionRunsOnlyWhenNothingWasDone() throws {
        store.update { $0.timeoutAction = .saveAndCopy }
        try makePanel().timeRanOut()
        #expect(log.written == [[.save, .copy]])

        let copied = try makePanel()
        copied.perform(.copy)
        copied.timeRanOut()
        #expect(log.written == [[.save, .copy], .copy])
        #expect(log.closes == 2)
    }

    @Test func discardClosesOnceWithoutExporting() throws {
        let panel = try makePanel()
        panel.perform(.discard)
        panel.perform(.save)
        panel.timeRanOut()
        panel.close()
        #expect(log.exports.isEmpty)
        #expect(log.closes == 1)
    }

    @Test func switchingToImmediatelyResolvesAnOpenPreview() throws {
        let panel = try makePanel()
        store.update { $0.hideDelay = .immediately }
        #expect(log.exports == [.save])
        #expect(log.closes == 1)
        store.update { $0.hideDelay = .never }
        #expect(log.closes == 1)
        _ = panel
    }

    @Test func thinCapturesGrowAroundTheBottomRightCorner() throws {
        let panel = try makePanel(width: 432, height: 88)
        let window = try #require(panel.view.window)
        let rest = window.frame
        #expect(rest.size == CGSize(width: 224, height: 52))
        try hover(panel)
        #expect(window.frame.size == CGSize(width: 224, height: 116))
        #expect(window.frame.maxX == rest.maxX && window.frame.minY == rest.minY)
        panel.pointer = { CGPoint(x: rest.minX - 10, y: rest.minY) }
        panel.pointerMoved()
        #expect(window.frame == rest)
    }

    @Test(arguments: [
        (432, 88, CornerActions(), CGVector(dx: 0, dy: 32)),
        (432, 60, CornerActions(topLeft: .copy, topRight: nil, bottomLeft: nil, bottomRight: nil), .zero),
        (88, 280, CornerActions(), CGVector(dx: -32, dy: 0)),
        (60, 280, CornerActions(topLeft: .copy, topRight: nil, bottomLeft: nil, bottomRight: nil), .zero),
    ])
    func imageSlidesOnlyForBottomAndRightBands(width: Int, height: Int, corners: CornerActions, slide: CGVector) throws {
        store.update { $0.corners = corners }
        let panel = try makePanel(width: width, height: height)
        let window = try #require(panel.view.window)
        func imageOrigin() -> CGPoint {
            window.convertToScreen(panel.view.convert(panel.view.thumbnail.frame, to: nil)).origin
        }
        let rest = imageOrigin()
        try hover(panel)
        let hovered = imageOrigin()
        #expect(CGVector(dx: hovered.x - rest.x, dy: hovered.y - rest.y) == slide)
    }

    @Test func veryThinPicturesKeepTheirProportionsAndAFullSizeDragArea() throws {
        let view = try makePanel(width: 600, height: 16).view
        #expect(view.thumbnail.frame == CGRect(x: 4, y: 13, width: 216, height: 6))
        #expect(view.hitTest(CGPoint(x: 100, y: 6)) === view.thumbnail)
        #expect(view.hitTest(CGPoint(x: 100, y: 2)) !== view.thumbnail)
    }

    @Test func assistiveAppsCanReachEveryAction() throws {
        let panel = try makePanel()
        let actions = panel.view.thumbnail.cell?.accessibilityCustomActions()
        #expect(actions?.map(\.name) == ["Save", "Copy", "Discard"])
        #expect(actions?.first?.handler?() == true)
        #expect(log.exports == [.save])

        try hover(panel)
        let buttons = panel.view.subviews.compactMap { ($0 as? PreviewButton)?.contentView as? NSButton }
        #expect(buttons.count == 3)
        #expect(buttons.allSatisfy { $0.cell?.isAccessibilityElement() == true && !$0.isAccessibilityElement() })
        #expect(Set(buttons.compactMap { $0.cell?.accessibilityLabel() }) == ["Save", "Copy", "Discard"])
    }

    @Test func cornerChangesReachAHoveredPreview() throws {
        let panel = try makePanel(width: 432, height: 88)
        let window = try #require(panel.view.window)
        try hover(panel)
        store.update { $0.corners = CornerActions(topLeft: nil, topRight: nil, bottomLeft: nil, bottomRight: .copy) }
        #expect(window.frame.size == CGSize(width: 224, height: 52))
        #expect(panel.view.targetButtons.map(\.action) == [.copy])
    }

    @Test func contextMenuAlwaysListsEveryAction() throws {
        store.update { $0.corners = CornerActions(topLeft: nil, topRight: nil, bottomLeft: nil, bottomRight: nil) }
        let menu = try makePanel().makeMenu()
        #expect(menu.items.map(\.title) == ["Save", "Copy", "Discard", "", "Settings…"])
        #expect(menu.items[3].isSeparatorItem)
        #expect(menu.items.allSatisfy { $0.isSeparatorItem || ($0.image != nil && $0.isEnabled) })
    }
}
