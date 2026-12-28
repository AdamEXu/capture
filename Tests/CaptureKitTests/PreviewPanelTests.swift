import AppKit
import Testing
@testable import CaptureKit

@MainActor
final class PreviewPanelTests {
    @MainActor
    private final class Log {
        var exports: [ExportSet] = []
        var closes = 0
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
        return PreviewPanel(
            capture: Capture(image: image, scale: 2, screen: screen, date: Date()), store: store,
            export: { [log] exports, _ in log.exports.append(exports) },
            onClose: { [log] _ in log.closes += 1 }
        )
    }

    private func hover(_ panel: PreviewPanel) throws {
        let frame = try #require(panel.view.window?.frame)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        panel.pointer = { point }
        panel.pointerMoved()
    }

    @Test func savingTwiceWritesOneFileAndKeepsThePreview() throws {
        let panel = try makePanel()
        panel.perform(.save)
        panel.perform(.save)
        #expect(log.exports == [.save])
        #expect(log.closes == 0)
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
