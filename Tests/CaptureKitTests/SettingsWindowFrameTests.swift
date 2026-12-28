import Foundation
import Testing
@testable import CaptureKit

struct SettingsWindowFrameTests {
    private let visible = NSRect(x: 0, y: 80, width: 1512, height: 868)

    @Test func collapsingKeepsTheBottomEdge() {
        let frame = NSRect(x: 400, y: 300, width: 620, height: 434)
        #expect(SettingsWindowFrame.resized(frame, toHeight: 162, in: visible) == NSRect(x: 400, y: 300, width: 620, height: 162))
    }

    @Test func expandingKeepsTheBottomEdgeWhenItFits() {
        let frame = NSRect(x: 400, y: 514, width: 620, height: 162)
        #expect(SettingsWindowFrame.resized(frame, toHeight: 434, in: visible) == NSRect(x: 400, y: 514, width: 620, height: 434))
    }

    @Test func expandingShiftsDownByTheExcessOnly() {
        let frame = NSRect(x: 400, y: 524, width: 620, height: 162)
        #expect(SettingsWindowFrame.resized(frame, toHeight: 434, in: visible) == NSRect(x: 400, y: 514, width: 620, height: 434))
    }

    @Test func expandingPastTheVisibleHeightAlignsTheTop() {
        let short = NSRect(x: 0, y: 40, width: 1024, height: 400)
        let frame = NSRect(x: 200, y: 100, width: 620, height: 162)
        #expect(SettingsWindowFrame.resized(frame, toHeight: 434, in: short).maxY == short.maxY)
    }

    @Test func centersInTheVisibleFrame() {
        #expect(SettingsWindowFrame.centered(NSSize(width: 620, height: 434), in: visible) == NSRect(x: 446, y: 297, width: 620, height: 434))
    }

    @Test func centeringPastTheVisibleHeightAlignsTheTop() {
        let short = NSRect(x: 0, y: 40, width: 1024, height: 400)
        #expect(SettingsWindowFrame.centered(NSSize(width: 620, height: 434), in: short).maxY == short.maxY)
    }
}
