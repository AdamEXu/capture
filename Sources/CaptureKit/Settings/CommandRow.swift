import AppKit

final class CommandRow: CardRow {
    enum Outcome {
        case done(CGImage, TimeInterval)
        case noImage(TimeInterval)
        case failed(String)
    }

    private static let closedHeight = ActionEditor.stepHeight
    private static let left: CGFloat = 36
    private static let resultTop: CGFloat = 100.5
    private static let resultBottom: CGFloat = 12
    private static let imageBox = CGSize(width: 176, height: 120)

    let checkbox = NSButton(checkboxWithTitle: "Run command", target: nil, action: nil)
    let field = CommandField()
    let testButton = NSButton(title: "Test", target: nil, action: nil)
    let resultImage = ResultImageView()
    let errorBox = ErrorBox()
    let status = NSTextField(labelWithString: "")
    private(set) var outcome: Outcome?
    private let statusIcon = NSImageView()
    private let spinner = NSProgressIndicator()
    private var run: Task<Void, Never>?
    private var busy: DispatchWorkItem?
    private let onLayout: () -> Void
    private var details: [NSView] { [field, testButton, statusIcon, spinner, status, resultImage, errorBox] }
    private var imageSize: [NSLayoutConstraint] = []
    private var errorHeight: NSLayoutConstraint!

    init(onLayout: @escaping () -> Void) {
        self.onLayout = onLayout
        super.init("", height: Self.closedHeight)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityLabel("Running the command")
        statusIcon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        statusIcon.setAccessibilityElement(false)
        testButton.target = self
        testButton.action = #selector(test)

        place(checkbox, centerY: Self.closedHeight / 2)
        place(field, centerY: 48.5)
        for view in [testButton, statusIcon, spinner, status] { place(view, centerY: 81) }
        for view in [resultImage, errorBox] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.topAnchor.constraint(equalTo: topAnchor, constant: Self.resultTop).isActive = true
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.left).isActive = true
        }
        imageSize = [resultImage.widthAnchor.constraint(equalToConstant: 0), resultImage.heightAnchor.constraint(equalToConstant: 0)]
        errorHeight = errorBox.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate(imageSize + [
            errorHeight,
            errorBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsCard.inset),
            checkbox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsCard.inset),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.left),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsCard.inset),
            testButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.left),
            statusIcon.leadingAnchor.constraint(equalTo: testButton.trailingAnchor, constant: 14),
            spinner.leadingAnchor.constraint(equalTo: statusIcon.leadingAnchor),
            status.leadingAnchor.constraint(equalTo: statusIcon.trailingAnchor, constant: 7),
            status.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -SettingsCard.inset),
        ])
        arrange()
    }

    required init?(coder: NSCoder) { nil }

    func show(_ action: CustomAction, isNew: Bool) {
        if isNew || !action.runsCommand { reset() }
        checkbox.state = action.runsCommand ? .on : .off
        field.command = action.command
        testButton.isEnabled = run != nil || !action.command.allSatisfy(\.isWhitespace)
        arrange()
    }

    func reset() {
        run?.cancel()
        run = nil
        outcome = nil
        showBusy(false)
    }

    @objc func test() {
        if let run {
            // Until the button says Cancel, this is the second click of a double-click.
            guard busy == nil else { return }
            run.cancel()
            self.run = nil
            return showBusy(false)
        }
        let command = field.command
        let image = SamplePreviewImage.make(dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        // Most commands finish before a spinner would be worth the flicker.
        let busy = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.showBusy(true) } }
        self.busy = busy
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: busy)
        run = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            let outcome: Outcome
            do {
                let result = try await CommandRunner.run(command, on: image, scale: 2)
                let time = TimeInterval((clock.now - start) / .seconds(1))
                outcome = switch result {
                case .image(let image): .done(image, time)
                case .noOutput: .noImage(time)
                }
            } catch is CancellationError {
                return
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            if !Task.isCancelled { self?.finish(outcome) }
        }
    }

    private func finish(_ outcome: Outcome) {
        run = nil
        self.outcome = outcome
        showBusy(false)
        onLayout()
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: status.stringValue, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func showBusy(_ isBusy: Bool) {
        busy?.cancel()
        busy = nil
        testButton.title = isBusy ? "Cancel" : "Test"
        if isBusy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        arrange()
        statusIcon.isHidden = isBusy || statusIcon.isHidden
        status.isHidden = isBusy || status.isHidden
    }

    private func arrange() {
        let isOpen = checkbox.state == .on
        details.forEach { $0.isHidden = !isOpen }
        guard isOpen else { return height = Self.closedHeight }
        resultImage.isHidden = true
        errorBox.isHidden = true
        statusIcon.isHidden = outcome == nil
        status.isHidden = outcome == nil
        height = 105
        switch outcome {
        case .done(let image, let time):
            showStatus("Done", detail: "\(image.width) × \(image.height), \(Self.format(time))", passed: true)
            let size = CGSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2)
            let fit = min(1, Self.imageBox.width / size.width, Self.imageBox.height / size.height)
            imageSize[0].constant = max(1, (size.width * fit).rounded())
            imageSize[1].constant = max(1, (size.height * fit).rounded())
            resultImage.show(image)
            resultImage.isHidden = false
            height = Self.resultTop + imageSize[1].constant + Self.resultBottom
        case .noImage(let time):
            showStatus("Done", detail: "No new image, \(Self.format(time))", passed: true)
        case .failed(let message):
            showStatus("Failed", detail: "", passed: false)
            errorHeight.constant = errorBox.show(message, width: ActionEditor.width - Self.left - SettingsCard.inset)
            errorBox.isHidden = false
            height = Self.resultTop + errorHeight.constant + Self.resultBottom + 0.5
        case nil:
            break
        }
    }

    private func showStatus(_ title: String, detail: String, passed: Bool) {
        statusIcon.image = NSImage(systemSymbolName: passed ? "checkmark.circle.fill" : "xmark.circle.fill", accessibilityDescription: nil)
        statusIcon.contentTintColor = passed ? .systemGreen : .systemRed
        let text = NSMutableAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        if !detail.isEmpty {
            text.append(NSAttributedString(string: "  " + detail, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor]))
        }
        status.attributedStringValue = text
    }

    private static func format(_ time: TimeInterval) -> String {
        "\(max(time, 0.1).formatted(.number.precision(.fractionLength(1)))) s"
    }
}

final class ResultImageView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = false
        layer?.contentsGravity = .resize
        layer?.minificationFilter = .trilinear
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        self.shadow = shadow
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Result")
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage) { layer?.contents = image }
}

final class ErrorBox: NSView {
    private static let inset = NSSize(width: 8, height: 6)

    let text = NSTextField(wrappingLabelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.isSelectable = true
        text.setAccessibilityLabel("Error")
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        NSLayoutConstraint.activate([
            text.topAnchor.constraint(equalTo: topAnchor, constant: Self.inset.height),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset.width - 2),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 2 - Self.inset.width),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.quaternarySystemFill.cgColor
    }

    func show(_ message: String, width: CGFloat) -> CGFloat {
        text.stringValue = message
        let room = NSRect(x: 0, y: 0, width: width - (Self.inset.width - 2) * 2, height: .greatestFiniteMagnitude)
        return ceil(text.cell?.cellSize(forBounds: room).height ?? 0) + Self.inset.height * 2
    }
}
