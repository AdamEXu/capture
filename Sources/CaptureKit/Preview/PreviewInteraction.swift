import Foundation

// Both frames are where the panel will come to rest, never the animated ones, so growing and shrinking cannot flicker.
// A pointer on the row just below a frame reports exactly its minY, which CGRect.contains would count as inside.
struct HoverRule: Equatable, Sendable {
    private(set) var isHovered = false
    private var parked: CGPoint?

    mutating func park(at point: CGPoint) {
        parked = point
    }

    mutating func pointerMoved(to point: CGPoint, resting: CGRect, hovered: CGRect) {
        if isHovered {
            isHovered = NSMouseInRect(point, hovered, false)
        } else if point != parked {
            isHovered = NSMouseInRect(point, resting, false)
        }
        if point != parked { parked = nil }
    }
}

struct ClickGuard: Equatable, Sendable {
    private static let releaseDistance: CGFloat = 4

    private var isMoving = false
    private var held: Set<PreviewCorner> = []
    private var settlePoint = CGPoint.zero

    mutating func layoutBegan() {
        isMoving = true
        held = []
    }

    mutating func layoutSettled(pointer: CGPoint, buttons: [(corner: PreviewCorner, frame: CGRect)]) {
        guard isMoving else { return }
        isMoving = false
        settlePoint = pointer
        held = Set(buttons.filter { NSMouseInRect(pointer, $0.frame, false) }.map(\.corner))
    }

    mutating func pointerMoved(to point: CGPoint) {
        guard hypot(point.x - settlePoint.x, point.y - settlePoint.y) >= Self.releaseDistance else { return }
        held = []
    }

    func allows(_ corner: PreviewCorner) -> Bool {
        !isMoving && !held.contains(corner)
    }
}
