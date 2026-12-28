import CoreGraphics

enum PreviewStack {
    static let margin: CGFloat = 16

    // Fills columns upward from the bottom right corner, moving left when one is full.
    static func bottomRight(for size: CGSize, in visible: CGRect, avoiding taken: [CGRect]) -> CGPoint {
        let corner = CGPoint(x: visible.maxX - margin, y: visible.minY + margin)
        var right = corner.x
        while right - size.width >= visible.minX {
            let column = taken.filter { $0.minX < right && $0.maxX > right - size.width }.sorted { $0.minY < $1.minY }
            var bottom = corner.y
            for frame in column where frame.minY < bottom + size.height + margin && frame.maxY > bottom - margin {
                bottom = frame.maxY + margin
            }
            if bottom + size.height <= visible.maxY { return CGPoint(x: right, y: bottom) }
            guard let left = column.map(\.minX).min(), left - margin < right else { break }
            right = left - margin
        }
        return corner
    }
}
