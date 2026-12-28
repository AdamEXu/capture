import CoreGraphics

enum SetupWindowFrame {
    static func fitting(natural: CGSize, current: CGRect, visible: CGRect) -> CGRect {
        let size = CGSize(width: natural.width, height: min(natural.height, visible.height))
        return CGRect(
            x: max(min(current.minX, visible.maxX - size.width), visible.minX),
            y: max(min(current.maxY, visible.maxY) - size.height, visible.minY),
            width: size.width, height: size.height
        )
    }
}
