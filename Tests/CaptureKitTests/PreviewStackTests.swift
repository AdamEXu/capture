import CoreGraphics
import Testing
@testable import CaptureKit

struct PreviewStackTests {
    private let visible = CGRect(x: 0, y: 0, width: 1000, height: 400)
    private let size = CGSize(width: 224, height: 148)

    private func frame(_ corner: CGPoint) -> CGRect {
        CGRect(x: corner.x - size.width, y: corner.y, width: size.width, height: size.height)
    }

    @Test func fillsColumnsUpwardThenLeft() {
        var taken: [CGRect] = []
        for _ in 0..<4 { taken.append(frame(PreviewStack.bottomRight(for: size, in: visible, avoiding: taken))) }
        #expect(taken.map(\.origin) == [
            CGPoint(x: 760, y: 16), CGPoint(x: 760, y: 180), CGPoint(x: 520, y: 16), CGPoint(x: 520, y: 180),
        ])
    }

    @Test func reusesTheCornerOnceItIsFree() {
        let above = CGRect(x: 760, y: 180, width: 224, height: 148)
        #expect(PreviewStack.bottomRight(for: size, in: visible, avoiding: [above]) == CGPoint(x: 984, y: 16))
    }

    @Test func fallsBackToTheCornerOnAFullScreen() {
        #expect(PreviewStack.bottomRight(for: size, in: visible, avoiding: [visible]) == CGPoint(x: 984, y: 16))
    }
}
