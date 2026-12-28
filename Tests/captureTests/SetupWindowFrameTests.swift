import CoreGraphics
import Testing
@testable import capture

struct SetupWindowFrameTests {
    private let natural = CGSize(width: 520, height: 633)
    private let visible = CGRect(x: 0, y: 70, width: 1512, height: 875)

    private func fit(_ current: CGRect, visible: CGRect? = nil) -> CGRect {
        SetupWindowFrame.fitting(natural: natural, current: current, visible: visible ?? self.visible)
    }

    @Test func naturalSizeKeepsTheTopLeftCorner() {
        let current = CGRect(x: 400, y: 260, width: 520, height: 600)
        #expect(fit(current) == CGRect(x: 400, y: 227, width: 520, height: 633))
    }

    @Test func heightIsCappedToAShortVisibleFrame() {
        let short = CGRect(x: 0, y: 40, width: 1024, height: 600)
        let current = CGRect(x: 252, y: 20, width: 520, height: 633)
        #expect(fit(current, visible: short) == CGRect(x: 252, y: 40, width: 520, height: 600))
    }

    @Test(arguments: [
        (CGPoint(x: -100, y: 200), CGPoint(x: 0, y: 200)),
        (CGPoint(x: 1300, y: 200), CGPoint(x: 992, y: 200)),
        (CGPoint(x: 400, y: 10), CGPoint(x: 400, y: 70)),
        (CGPoint(x: 400, y: 500), CGPoint(x: 400, y: 312)),
    ])
    func originIsClampedOnEachSide(origin: CGPoint, expected: CGPoint) {
        #expect(fit(CGRect(origin: origin, size: natural)) == CGRect(origin: expected, size: natural))
    }

    @Test func movesOntoADisplayWithANegativeOrigin() {
        let left = CGRect(x: -1280, y: -200, width: 1280, height: 600)
        let current = CGRect(x: 400, y: 260, width: 520, height: 633)
        #expect(fit(current, visible: left) == CGRect(x: -520, y: -200, width: 520, height: 600))
    }

    @Test func growsBackWhenRoomReturns() {
        let capped = CGRect(x: 252, y: 40, width: 520, height: 600)
        #expect(fit(capped) == CGRect(x: 252, y: 70, width: 520, height: 633))
    }
}
