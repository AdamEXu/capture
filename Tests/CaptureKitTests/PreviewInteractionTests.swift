import CoreGraphics
import Testing
@testable import CaptureKit

private let resting = CGRect(x: 100, y: 0, width: 100, height: 50)
private let hovered = CGRect(x: 80, y: 0, width: 120, height: 114)

struct HoverRuleTests {
    @Test func startsOnlyInsideTheRestingFrame() {
        var rule = HoverRule()
        rule.pointerMoved(to: CGPoint(x: 150, y: 80), resting: resting, hovered: hovered)
        #expect(!rule.isHovered)
        rule.pointerMoved(to: CGPoint(x: 150, y: 20), resting: resting, hovered: hovered)
        #expect(rule.isHovered)
    }

    @Test func lastsUntilThePointerLeavesTheHoveredFrame() {
        var rule = HoverRule()
        rule.pointerMoved(to: CGPoint(x: 150, y: 20), resting: resting, hovered: hovered)
        rule.pointerMoved(to: CGPoint(x: 150, y: 100), resting: resting, hovered: hovered)
        #expect(rule.isHovered)
        rule.pointerMoved(to: CGPoint(x: 150, y: 120), resting: resting, hovered: hovered)
        #expect(!rule.isHovered)
        rule.pointerMoved(to: CGPoint(x: 150, y: 100), resting: resting, hovered: hovered)
        #expect(!rule.isHovered)
    }

    @Test func theRowBelowTheFrameIsOutside() {
        let frame = CGRect(x: 100, y: 16, width: 100, height: 50)
        var rule = HoverRule()
        rule.pointerMoved(to: CGPoint(x: 150, y: 16), resting: frame, hovered: frame)
        #expect(!rule.isHovered)
        rule.pointerMoved(to: CGPoint(x: 150, y: 66), resting: frame, hovered: frame)
        #expect(rule.isHovered)
        rule.pointerMoved(to: CGPoint(x: 150, y: 16), resting: frame, hovered: frame)
        #expect(!rule.isHovered)
    }

    @Test func aParkedPointerDoesNotStartHover() {
        let point = CGPoint(x: 150, y: 20)
        var rule = HoverRule()
        rule.park(at: point)
        rule.pointerMoved(to: point, resting: resting, hovered: hovered)
        #expect(!rule.isHovered)
        rule.pointerMoved(to: CGPoint(x: 151, y: 20), resting: resting, hovered: hovered)
        #expect(rule.isHovered)
    }

    @Test func aParkedPointerCanStillEndHover() {
        var rule = HoverRule()
        rule.pointerMoved(to: CGPoint(x: 150, y: 20), resting: resting, hovered: hovered)
        rule.park(at: CGPoint(x: 0, y: 0))
        rule.pointerMoved(to: CGPoint(x: 0, y: 0), resting: resting, hovered: hovered)
        #expect(!rule.isHovered)
    }
}

struct ClickGuardTests {
    private let buttons: [(corner: PreviewCorner, frame: CGRect)] = [
        (.topLeft, CGRect(x: 0, y: 0, width: 28, height: 28)),
        (.bottomRight, CGRect(x: 100, y: 0, width: 28, height: 28)),
    ]

    @Test func allowsClicksWhenNothingMoved() {
        var clickGuard = ClickGuard()
        #expect(clickGuard.allows(.topLeft))
        clickGuard.layoutSettled(pointer: CGPoint(x: 10, y: 10), buttons: buttons)
        #expect(clickGuard.allows(.topLeft))
    }

    @Test func blocksEveryButtonWhileTheLayoutMoves() {
        var clickGuard = ClickGuard()
        clickGuard.layoutBegan()
        clickGuard.pointerMoved(to: CGPoint(x: 200, y: 200))
        #expect(PreviewCorner.allCases.allSatisfy { !clickGuard.allows($0) })
    }

    @Test func holdsOnlyTheButtonThatLandedUnderThePointer() {
        var clickGuard = ClickGuard()
        clickGuard.layoutBegan()
        clickGuard.layoutSettled(pointer: CGPoint(x: 10, y: 10), buttons: buttons)
        #expect(!clickGuard.allows(.topLeft))
        #expect(clickGuard.allows(.bottomRight))
        clickGuard.pointerMoved(to: CGPoint(x: 13, y: 10))
        #expect(!clickGuard.allows(.topLeft))
        clickGuard.pointerMoved(to: CGPoint(x: 14, y: 10))
        #expect(clickGuard.allows(.topLeft))
        clickGuard.pointerMoved(to: CGPoint(x: 10, y: 10))
        #expect(clickGuard.allows(.topLeft))
    }
}
