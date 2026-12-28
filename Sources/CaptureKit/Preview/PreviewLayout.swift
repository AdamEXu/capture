import Foundation

struct PreviewMetrics: Equatable, Sendable {
    let frame: CGFloat
    let button: CGFloat
    let inset: CGFloat
    let bandPadding: CGFloat
    let gap: CGFloat
    let outerRadius: CGFloat
    let imageRadius: CGFloat
    let iconScale: CGFloat

    static let standard = PreviewMetrics(scale: 1)

    init(scale: CGFloat) {
        func scaled(_ length: CGFloat) -> CGFloat { (length * scale * 2).rounded() / 2 }
        frame = scaled(4)
        button = scaled(28)
        inset = scaled(6)
        bandPadding = scaled(4)
        gap = scaled(8)
        outerRadius = scaled(12)
        imageRadius = scaled(8)
        iconScale = scale
    }

    var band: CGFloat { bandPadding * 2 + button }
    var singleClearance: CGFloat { inset * 2 + button }
    var pairClearance: CGFloat { inset * 2 + button * 2 + gap }

    func minimumBandSpan(buttons: Int) -> CGFloat {
        guard buttons > 0 else { return 0 }
        return bandPadding * 2 + CGFloat(buttons) * button + CGFloat(buttons - 1) * gap
    }
}

// Coordinates are in points with the origin at the panel's top left and y pointing down.
struct PreviewLayout: Equatable, Sendable {
    enum Growth: Equatable, Sendable { case none, vertical, horizontal }

    struct Button: Equatable, Sendable {
        let corner: PreviewCorner
        let action: PreviewAction
        let frame: CGRect
        let onBand: Bool
    }

    let growth: Growth
    let panelFrame: CGRect
    let imageFrame: CGRect
    let buttons: [Button]

    static let thumbnailBounds = CGSize(width: 216, height: 140)
    private static let minimumThumbnailSide: CGFloat = 24

    static func thumbnailSize(pixelWidth: Int, pixelHeight: Int, scale: CGFloat, bounds: CGSize = thumbnailBounds) -> CGSize {
        let width = CGFloat(pixelWidth) / scale
        let height = CGFloat(pixelHeight) / scale
        let fit = min(bounds.width / width, bounds.height / height, 1)
        return CGSize(
            width: max((width * fit).rounded(), minimumThumbnailSide),
            height: max((height * fit).rounded(), minimumThumbnailSide)
        )
    }

    // A side raised to the minimum leaves the box larger than the picture, which keeps its proportions.
    static func pictureSize(in box: CGSize, pixelWidth: Int, pixelHeight: Int) -> CGSize {
        guard min(box.width, box.height) <= minimumThumbnailSide else { return box }
        let width = CGFloat(pixelWidth), height = CGFloat(pixelHeight)
        let fit = min(box.width / width, box.height / height)
        func side(_ length: CGFloat) -> CGFloat { max((length * fit * 2).rounded() / 2, 1) }
        return CGSize(width: side(width), height: side(height))
    }

    static func resting(image: CGSize, metrics: PreviewMetrics = .standard) -> PreviewLayout {
        framed(image: image, metrics: metrics, buttons: [])
    }

    static func hovered(image: CGSize, corners: CornerActions, metrics: PreviewMetrics = .standard) -> PreviewLayout {
        let assigned = corners.assigned
        if fits(assigned.map(\.corner), in: image, metrics: metrics) {
            return framed(image: image, metrics: metrics, buttons: assigned)
        }
        return banded(image: image, metrics: metrics, buttons: assigned)
    }

    private static func fits(_ corners: [PreviewCorner], in image: CGSize, metrics: PreviewMetrics) -> Bool {
        guard !corners.isEmpty else { return true }
        guard min(image.width, image.height) >= metrics.singleClearance else { return false }
        let wide = image.width >= metrics.pairClearance, tall = image.height >= metrics.pairClearance
        for (index, first) in corners.enumerated() {
            for second in corners.dropFirst(index + 1) {
                let separated = (first.isLeft != second.isLeft && wide) || (first.isTop != second.isTop && tall)
                if !separated { return false }
            }
        }
        return true
    }

    private static func framed(image: CGSize, metrics: PreviewMetrics, buttons: [(corner: PreviewCorner, action: PreviewAction)]) -> PreviewLayout {
        let imageFrame = CGRect(origin: CGPoint(x: metrics.frame, y: metrics.frame), size: image)
        func position(from start: CGFloat, length: CGFloat, leading: Bool) -> CGFloat {
            if length < metrics.pairClearance { return start + ((length - metrics.button) / 2).rounded(.down) }
            return leading ? start + metrics.inset : start + length - metrics.inset - metrics.button
        }
        return PreviewLayout(
            growth: .none,
            panelFrame: CGRect(x: 0, y: 0, width: image.width + metrics.frame * 2, height: image.height + metrics.frame * 2),
            imageFrame: imageFrame,
            buttons: buttons.map { corner, action in
                let origin = CGPoint(
                    x: position(from: imageFrame.minX, length: image.width, leading: corner.isLeft),
                    y: position(from: imageFrame.minY, length: image.height, leading: corner.isTop)
                )
                return Button(corner: corner, action: action, frame: CGRect(origin: origin, size: metrics.buttonSize), onBand: false)
            }
        )
    }

    private static func banded(image: CGSize, metrics: PreviewMetrics, buttons: [(corner: PreviewCorner, action: PreviewAction)]) -> PreviewLayout {
        let vertical = image.height < metrics.pairClearance
        let leading = buttons.count { vertical ? $0.corner.isTop : $0.corner.isLeft }
        let trailing = buttons.count - leading
        let before = leading > 0 ? metrics.band : metrics.frame
        let after = trailing > 0 ? metrics.band : metrics.frame
        let span = metrics.minimumBandSpan(buttons: max(leading, trailing))

        let panel: CGSize
        let origin: CGPoint
        if vertical {
            panel = CGSize(width: max(image.width + metrics.frame * 2, span), height: before + image.height + after)
            origin = CGPoint(x: ((panel.width - image.width) / 2).rounded(.down), y: before)
        } else {
            panel = CGSize(width: before + image.width + after, height: max(image.height + metrics.frame * 2, span))
            origin = CGPoint(x: before, y: ((panel.height - image.height) / 2).rounded(.down))
        }
        return PreviewLayout(
            growth: vertical ? .vertical : .horizontal,
            panelFrame: CGRect(origin: .zero, size: panel),
            imageFrame: CGRect(origin: origin, size: image),
            buttons: buttons.map { corner, action in
                let origin = CGPoint(
                    x: corner.isLeft ? metrics.bandPadding : panel.width - metrics.bandPadding - metrics.button,
                    y: corner.isTop ? metrics.bandPadding : panel.height - metrics.bandPadding - metrics.button
                )
                return Button(corner: corner, action: action, frame: CGRect(origin: origin, size: metrics.buttonSize), onBand: true)
            }
        )
    }
}

private extension PreviewMetrics {
    var buttonSize: CGSize { CGSize(width: button, height: button) }
}
