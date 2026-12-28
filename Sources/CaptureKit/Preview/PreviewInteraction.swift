import CoreGraphics

// Both frames are where the panel will come to rest, never the animated ones, so growing and shrinking cannot flicker.
struct HoverRule: Equatable, Sendable {
    private(set) var isHovered = false
    private var parked: CGPoint?

    mutating func park(at point: CGPoint) {
        parked = point
    }

    mutating func pointerMoved(to point: CGPoint, resting: CGRect, hovered: CGRect) {
        if isHovered {
            isHovered = hovered.contains(point)
        } else if point != parked {
            isHovered = resting.contains(point)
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
        held = Set(buttons.filter { $0.frame.contains(pointer) }.map(\.corner))
    }

    mutating func pointerMoved(to point: CGPoint) {
        guard hypot(point.x - settlePoint.x, point.y - settlePoint.y) >= Self.releaseDistance else { return }
        held = []
    }

    func allows(_ corner: PreviewCorner) -> Bool {
        !isMoving && !held.contains(corner)
    }
}
