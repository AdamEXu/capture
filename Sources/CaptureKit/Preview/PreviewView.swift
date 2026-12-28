import AppKit

@MainActor
final class PreviewView: NSView {
    enum Mode { case panel, sample }

    var corners: CornerActions {
        didSet {
            guard corners != oldValue else { return }
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }
    var onAction: ((PreviewAction) -> Void)?

    private let imageSize: CGSize
    private let metrics: PreviewMetrics
    private let mode: Mode
    private let tone: ButtonTone
    private let glass = NSGlassEffectView()
    private let imageView = NSImageView()

    init(image: CGImage, imageSize: CGSize, metrics: PreviewMetrics, corners: CornerActions, mode: Mode) {
        self.imageSize = imageSize
        self.metrics = metrics
        self.corners = corners
        self.mode = mode
        tone = ImageBrightness.tone(for: image)
        super.init(frame: .zero)
        glass.cornerRadius = metrics.outerRadius
        imageView.image = NSImage(cgImage: image, size: imageSize)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = metrics.imageRadius
        imageView.layer?.cornerCurve = .continuous
        imageView.layer?.masksToBounds = true
        addSubview(glass)
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { hoveredLayout.panelFrame.size }

    func showConfirmation(for action: PreviewAction) {}

    override func layout() {
        super.layout()
        let layout = mode == .sample ? hoveredLayout : PreviewLayout.resting(image: imageSize, metrics: metrics)
        let aligned = layout.aligned(bottomRightIn: bounds.size)
        glass.frame = aligned.panelFrame
        imageView.frame = aligned.imageFrame
    }

    private var hoveredLayout: PreviewLayout {
        PreviewLayout.hovered(image: imageSize, corners: corners, metrics: metrics)
    }
}
