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
        #expect(SettingsWindowFrame.centered(NSSize(width: 620, height: 434), growingTo: 434, in: visible) == NSRect(x: 446, y: 297, width: 620, height: 434))
    }

    @Test(arguments: [500, 700, 750, 790, 868] as [CGFloat])
    func aCompactWindowOpensWithRoomToGrow(screenHeight: CGFloat) {
        let screen = NSRect(x: 0, y: 80, width: 1512, height: screenHeight)
        let compact = SettingsWindowFrame.centered(NSSize(width: 620, height: 162), growingTo: 479, in: screen)
        #expect(screen.contains(compact))
        #expect(SettingsWindowFrame.resized(compact, toHeight: 479, in: screen).minY == compact.minY)
    }

    @Test func aCompactWindowStaysOnAScreenTooShortToGrowOn() {
        let short = NSRect(x: 0, y: 40, width: 1024, height: 400)
        #expect(SettingsWindowFrame.centered(NSSize(width: 620, height: 162), growingTo: 479, in: short).minY == short.minY)
    }

    @Test func centeringPastTheVisibleHeightAlignsTheTop() {
        let short = NSRect(x: 0, y: 40, width: 1024, height: 400)
        #expect(SettingsWindowFrame.centered(NSSize(width: 620, height: 434), growingTo: 434, in: short).maxY == short.maxY)
    }

    @Test func switchingTabsKeepsTheTopEdgeUnlessThatLeavesTheScreen() {
        let frame = NSRect(x: 400, y: 500, width: 732, height: 344)
        #expect(SettingsWindowFrame.resized(frame, toHeight: 535, below: frame.maxY, in: visible).maxY == frame.maxY)
        let low = NSRect(x: 400, y: 80, width: 732, height: 344)
        #expect(SettingsWindowFrame.resized(low, toHeight: 535, below: low.maxY, in: visible).minY == visible.minY)
        let short = NSRect(x: 0, y: 40, width: 1024, height: 400)
        #expect(SettingsWindowFrame.resized(low, toHeight: 535, below: low.maxY, in: short).maxY == short.maxY)
    }
}
