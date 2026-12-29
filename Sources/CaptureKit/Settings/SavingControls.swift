import AppKit

@MainActor
struct SavingTools {
    var installer: @MainActor (ExternalTool) -> ToolInstaller = ToolInstaller.shared(for:)
    var encoder = ImageEncoder.shared
}

typealias SavingUpdate = (@escaping (inout SavingSettings) -> Void) -> Void

// The rows for one set of saving settings: the defaults, or an action's own.
@MainActor
final class SavingControls: NSObject {
    struct Widths {
        var name: CGFloat
        var slider: CGFloat
        var isNarrow = false
    }

    enum Folder: Equatable {
        case at(URL)
        case other
    }

    let nameField = NameField()
    let nameButton = NSButton(title: "", target: nil, action: nil)
    let nameMenu = NSMenu()
    let qualitySlider = NSSlider(value: 0, minValue: 0, maxValue: 100, target: nil, action: nil)
    let toolRow: ToolRow
    let qualityRow = CardRow("Quality")
    private(set) lazy var locationPopUp = ChoicePopUp<Folder>.make([]) { [weak self] in self?.choose($0) }
    private(set) lazy var typePopUp = ChoicePopUp<ImageType>.make([ImageType.builtIn, ImageType.external]) { [weak self] in self?.choose($0) }
    private(set) lazy var scalePopUp = ChoicePopUp<SavingScale>.make([SavingScale.allCases]) { [weak self] scale in self?.update { $0.scale = scale } }

    private let locationRow = CardRow("Location")
    private let nameRow = CardRow("Name", height: 65)
    private let typeRow = CardRow("Type")
    private let scaleRow = CardRow("Scale")
    private let example = NSTextField(labelWithString: "")
    private let percent = NSTextField(labelWithString: "")

    private let widths: Widths
    private let tools: SavingTools
    private let estimator: SizeEstimator
    private let update: SavingUpdate
    private let onChooseTool: (ExternalTool, String) -> Void
    private let onLayout: () -> Void
    private var settings: SavingSettings?
    private var exports: ExportSet = []
    private var observers: [ToolObservation] = []
    private var activation: NSObjectProtocol?
    private var estimate: Task<Void, Never>?
    private var estimatePending = false
    private var rejectedCopy: ExternalTool?

    init(
        widths: Widths, tools: SavingTools, estimator: SizeEstimator, update: @escaping SavingUpdate,
        onChooseTool: @escaping (ExternalTool, String) -> Void, onLayout: @escaping () -> Void
    ) {
        self.widths = widths
        toolRow = ToolRow(isNarrow: widths.isNarrow)
        self.tools = tools
        self.estimator = estimator
        self.update = update
        self.onChooseTool = onChooseTool
        self.onLayout = onLayout
        super.init()
        fillRows()
        (fileRows + imageRows).forEach { $0.isHidden = true }
        observers = ExternalTool.allCases.map { tool in
            tools.installer(tool).observe { [weak self] _ in self?.toolDidChange(tool) }
        }
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookAgain() }
        }
    }

    isolated deinit {
        observers.forEach { $0.cancel() }
        activation.map(NotificationCenter.default.removeObserver)
        estimate?.cancel()
    }

    var fileRows: [CardRow] { [locationRow, nameRow] }
    var imageRows: [CardRow] { [typeRow, toolRow, qualityRow, scaleRow] }

    func show(_ new: SavingSettings, for exports: ExportSet) {
        let old = self.exports.isEmpty ? nil : settings
        settings = new
        self.exports = exports
        let saves = exports.contains(.save)
        locationRow.isHidden = !saves
        nameRow.isHidden = !saves
        typeRow.isHidden = !saves
        scaleRow.isHidden = exports.isEmpty
        if saves, new.location != old?.location { showLocation(new.location) }
        nameField.template = new.name
        example.stringValue = new.name.example(as: new.type, scale: new.scale)
        if new.type != old?.type {
            showToolMarks()
            typePopUp.select(new.type)
            qualityRow.caption.stringValue = ""
        }
        scalePopUp.select(new.scale)
        let quality = (new.quality * 100).rounded()
        if qualitySlider.doubleValue.rounded() != quality { qualitySlider.doubleValue = quality }
        percent.stringValue = "\(Int(quality))%"
        showTool()
        if saves, old == nil { checkTools() }
        if new.type != old?.type || new.quality != old?.quality || new.scale != old?.scale { startEstimate() }
    }

    private var tool: ExternalTool? { exports.contains(.save) ? settings?.type.tool : nil }

    private func checkTools() {
        for tool in ExternalTool.allCases { Task { await tools.installer(tool).check() } }
    }

    // Coming back from a browser or a terminal, the tool may be there now.
    private func lookAgain() {
        guard let tool, qualityRow.window != nil else { return }
        let installer = tools.installer(tool)
        if installer.isMissing { Task { await installer.check(refreshing: true) } }
    }

    private func toolDidChange(_ changed: ExternalTool) {
        guard settings != nil else { return }
        showToolMarks()
        if let settings { typePopUp.select(settings.type) }
        guard changed == tool else { return }
        showTool()
        startEstimate()
    }

    private func isReady(_ type: ImageType) -> Bool {
        type.isWrittenBySystem || type.tool.map { tools.installer($0).state == .ready } == true
    }

    private func showTool() {
        guard let settings else { return }
        let state = tool.map { tools.installer($0).state } ?? .ready
        let isMissing = state != .ready && state != .unknown
        toolRow.isHidden = !isMissing
        if let tool, isMissing { toolRow.show(state, for: tool, type: settings.type, rejectedCopy: rejectedCopy == tool) }
        qualityRow.isHidden = !exports.contains(.save) || !settings.type.isLossy
        qualityRow.hasCaption = !isMissing
        onLayout()
    }

    private func showToolMarks() {
        let missing = Set(ImageType.external.filter { type in
            guard let state = type.tool.map({ tools.installer($0).state }) else { return false }
            return state != .ready && state != .unknown
        })
        for (item, type) in zip(typePopUp.itemArray.filter { !$0.isSeparatorItem }, ImageType.builtIn + ImageType.external) where type.isExternal {
            item.attributedTitle = missing.contains(type) ? Self.marked(type.title, font: typePopUp.font) : nil
            item.setAccessibilityLabel(missing.contains(type) ? "\(type.title), not installed" : type.title)
        }
    }

    private static func marked(_ title: String, font: NSFont?) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .left, location: 90)]
        let attachment = NSTextAttachment()
        attachment.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        let text = NSMutableAttributedString(string: title + "\t", attributes: [.font: font ?? .menuFont(ofSize: 0)])
        text.append(NSAttributedString(attachment: attachment))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private func startEstimate() {
        estimatePending = true
        guard estimate == nil else { return }
        // One at a time, always for the newest values: encoding every step of a drag would fall behind it.
        estimate = Task { [weak self] in
            while let self, estimatePending, !Task.isCancelled {
                estimatePending = false
                await showEstimate()
            }
            self?.estimate = nil
        }
    }

    private func showEstimate() async {
        guard let settings, exports.contains(.save), settings.type.isLossy, isReady(settings.type) else { return }
        let screen = qualityRow.window?.screen ?? NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2
        let size = screen.map { CGSize(width: $0.frame.width * scale, height: $0.frame.height * scale) } ?? CGSize(width: 2880, height: 1800)
        let bytes = try? await estimator.bytes(
            type: settings.type, quality: settings.quality, scale: settings.scale, screen: size, screenScale: scale
        )
        guard settings.type == self.settings?.type else { return }
        qualityRow.caption.stringValue = bytes.map(SizeEstimator.label) ?? ""
    }

    private func choose(_ type: ImageType) {
        rejectedCopy = nil
        update { [isReady] in $0.choose(type, isAvailable: isReady) }
        guard let tool = type.tool else { return }
        let installer = tools.installer(tool)
        let isMissing = installer.isMissing
        Task { await installer.check(refreshing: isMissing) }
    }

    @objc private func moveQuality() {
        let quality = qualitySlider.doubleValue.rounded() / 100
        guard quality != settings?.quality else { return }
        update { $0.quality = quality }
    }

    private func showLocation(_ location: URL) {
        let manager = FileManager.default
        let known = [FileManager.SearchPathDirectory.desktopDirectory, .documentDirectory, .downloadsDirectory]
            .compactMap { manager.urls(for: $0, in: .userDomainMask).first }
        let folders = known + (known.contains { $0.path == location.path } ? [] : [location])
        locationPopUp.groups = [
            folders.map { .init(value: .at($0), title: Self.title(of: $0), image: Self.folderImage) },
            [.init(value: .other, title: "Choose…", image: PreviewAction.blankMenuImage)],
        ]
        selectLocation(location, in: folders)
    }

    private func selectLocation(_ location: URL, in folders: [URL]) {
        if let folder = folders.first(where: { $0.path == location.path }) { locationPopUp.select(.at(folder)) }
    }

    private static func title(of folder: URL) -> String {
        folder.path == "/" ? FileManager.default.displayName(atPath: "/") : folder.lastPathComponent
    }

    private static let folderImage = PreviewAction.menuImage("folder")

    private func choose(_ folder: Folder) {
        if case .at(let url) = folder { return update { $0.location = url } }
        if let settings { showLocation(settings.location) }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = settings?.location
        open(panel) { [update] url in update { $0.location = url } }
    }

    private func chooseTool() {
        guard let tool else { return }
        let panel = NSOpenPanel()
        panel.treatsFilePackagesAsDirectories = true
        open(panel) { [weak self] url in self?.use(url.path, for: tool) }
    }

    func use(_ path: String, for tool: ExternalTool) {
        onChooseTool(tool, path)
        let installer = tools.installer(tool)
        Task { [weak self] in
            await installer.choose(path)
            self?.rejectedCopy = installer.state == .ready ? nil : tool
            self?.showTool()
        }
    }

    private func open(_ panel: NSOpenPanel, then: @escaping (URL) -> Void) {
        guard let window = locationRow.window else { return }
        panel.beginSheetModal(for: window) { [weak panel] response in
            if response == .OK, let url = panel?.url { then(url) }
        }
    }

    @objc private func openNameMenu() {
        nameMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: nameButton.isFlipped ? nameButton.bounds.maxY + 4 : -4), in: nameButton)
    }

    @objc private func insertToken(_ item: NSMenuItem) {
        if let token = item.representedObject as? String { NameToken(rawValue: token).map(nameField.insert) }
    }

    private func fillRows() {
        locationRow.placeTrailing(locationPopUp, width: SettingsCard.popUpWidth)
        typeRow.placeTrailing(typePopUp, width: SettingsCard.popUpWidth)
        scaleRow.placeTrailing(scalePopUp, width: SettingsCard.popUpWidth)

        for token in NameToken.allCases {
            let item = NSMenuItem(title: token.title, action: #selector(insertToken), keyEquivalent: "")
            item.target = self
            item.representedObject = token.rawValue
            nameMenu.addItem(item)
        }
        nameButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        nameButton.imagePosition = .imageOnly
        nameButton.toolTip = "Insert"
        nameButton.target = self
        nameButton.action = #selector(openNameMenu)
        nameButton.sendAction(on: .leftMouseDown)
        nameButton.setAccessibilityRole(.menuButton)
        nameField.onChange = { [weak self] in
            guard let self else { return }
            let template = nameField.template
            update { $0.name = template }
        }
        example.font = .systemFont(ofSize: 11)
        example.textColor = .secondaryLabelColor
        example.lineBreakMode = .byTruncatingMiddle
        example.allowsExpansionToolTips = true
        example.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameRow.place(nameField)
        nameRow.placeTrailing(nameButton, width: 28)
        nameButton.setAccessibilityLabel("Insert into name")
        nameRow.place(example, centerY: 46.5)

        qualitySlider.target = self
        qualitySlider.action = #selector(moveQuality)
        qualitySlider.setAccessibilityLabel("Quality")
        percent.alignment = .right
        percent.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        percent.setAccessibilityElement(false)
        percent.translatesAutoresizingMaskIntoConstraints = false
        qualitySlider.translatesAutoresizingMaskIntoConstraints = false
        qualityRow.addSubview(percent)
        qualityRow.addSubview(qualitySlider)

        toolRow.onInstall = { [weak self] in
            guard let self, let tool else { return }
            rejectedCopy = nil
            tools.installer(tool).install()
        }
        toolRow.onCancel = { [weak self] in self?.tool.map { self?.tools.installer($0).cancel() } }
        toolRow.onChoose = { [weak self] in self?.chooseTool() }
        NSLayoutConstraint.activate([
            nameField.widthAnchor.constraint(equalToConstant: widths.name),
            nameField.trailingAnchor.constraint(equalTo: nameButton.leadingAnchor, constant: -7.5),
            example.leadingAnchor.constraint(equalTo: nameField.leadingAnchor, constant: 8),
            example.trailingAnchor.constraint(lessThanOrEqualTo: nameButton.trailingAnchor),
            percent.trailingAnchor.constraint(equalTo: qualityRow.trailingAnchor, constant: -SettingsCard.inset),
            percent.widthAnchor.constraint(equalToConstant: 40),
            percent.centerYAnchor.constraint(equalTo: qualityRow.centerYAnchor),
            qualitySlider.widthAnchor.constraint(equalToConstant: widths.slider),
            qualitySlider.trailingAnchor.constraint(equalTo: qualityRow.trailingAnchor, constant: -SettingsCard.inset - 38),
            qualitySlider.centerYAnchor.constraint(equalTo: qualityRow.centerYAnchor),
        ])
    }
}

private extension ChoicePopUp {
    static func make(_ groups: [[Value]], onChange: @escaping (Value) -> Void) -> ChoicePopUp where Value: Titled {
        ChoicePopUp(groups: groups.map { $0.map { .init(value: $0, title: $0.title) } }, onChange: onChange)
    }

    static func make(_ groups: [[Choice]], onChange: @escaping (Value) -> Void) -> ChoicePopUp {
        ChoicePopUp(groups: groups, onChange: onChange)
    }
}

private protocol Titled { var title: String { get } }
extension ImageType: Titled {}
extension SavingScale: Titled {}

final class ToolRow: CardRow {
    let secondaryButton = NSButton(title: "", target: nil, action: nil)
    let mainButton = NSButton(title: "", target: nil, action: nil)
    let spinner = NSProgressIndicator()
    var onInstall: () -> Void = {}
    var onCancel: () -> Void = {}
    var onChoose: () -> Void = {}
    private var onMain: () -> Void = {}
    private let isNarrow: Bool

    init(isNarrow: Bool) {
        self.isNarrow = isNarrow
        super.init("")
        hasCaption = true
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityLabel("Installing")
        let controls = NSStackView(views: [spinner, secondaryButton, mainButton])
        controls.spacing = 8
        controls.setHuggingPriority(.required, for: .horizontal)
        place(controls, centerY: Self.captionedHeight / 2)
        for button in [secondaryButton, mainButton] {
            button.target = self
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        secondaryButton.action = #selector(choose)
        mainButton.action = #selector(main)
        NSLayoutConstraint.activate([
            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsCard.inset),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: controls.leadingAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ state: ToolInstaller.State, for tool: ExternalTool, type: ImageType, rejectedCopy: Bool) {
        let name = tool.rawValue
        var isInstalling = false
        secondaryButton.isHidden = true
        switch state {
        case .needed(.install):
            fill("\(type.title) needs a free tool, \(name)", "\(tool.downloadSize) download with Homebrew", "Install", onInstall)
        case .needed(.repair):
            fill("\(name) is installed but doesn’t work", "\(tool.downloadSize) download with Homebrew", "Repair", onInstall)
        case .needed(.homebrew):
            let hint = isNarrow ? "Use Homebrew or choose a copy" : "Get it with Homebrew, or choose a copy you already have"
            fill("\(type.title) needs a free tool, \(name)", hint, "Get Homebrew") {
                NSWorkspace.shared.open(Homebrew.website)
            }
            secondaryButton.title = "Choose…"
            secondaryButton.isHidden = false
            if rejectedCopy { caption.stringValue = "The copy you chose doesn’t work" }
        case .installing(let phase):
            isInstalling = true
            fill("Installing \(name)", phase.title, "Cancel", onCancel)
        case .failed(let reason):
            fill("Couldn’t install \(name)", reason.replacing("\n", with: " "), "Try Again", onInstall)
            caption.toolTip = reason
        case .ready, .unknown:
            break
        }
        if isInstalling { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        spinner.isHidden = !isInstalling
    }

    private func fill(_ title: String, _ detail: String, _ button: String, _ action: @escaping () -> Void) {
        label.stringValue = title
        caption.stringValue = detail
        caption.toolTip = nil
        mainButton.title = button
        onMain = action
    }

    @objc private func main() { onMain() }
    @objc private func choose() { onChoose() }
}

private extension ExternalTool {
    var downloadSize: String {
        switch self {
        case .cwebp: "3 MB"
        case .cjxl: "25 MB"
        }
    }
}

private extension ToolInstaller.Phase {
    var title: String {
        switch self {
        case .preparing: "Starting Homebrew"
        case .downloading: "Downloading with Homebrew"
        case .installing: "Installing with Homebrew"
        }
    }
}

final class SavingView: NSView {
    private(set) var controls: SavingControls!
    private var cards: [StackedCard] = []

    init(settings: CaptureSettings, tools: SavingTools, estimator: SizeEstimator, update: @escaping SettingsUpdate, onHeight: @escaping () -> Void) {
        super.init(frame: .zero)
        controls = SavingControls(
            widths: .init(name: 361, slider: 204), tools: tools, estimator: estimator,
            update: { change in update { change(&$0.saving) } },
            onChooseTool: { tool, path in update { $0.toolPaths[tool] = path } },
            onLayout: { [weak self] in
                self?.cards.forEach { $0.arrange() }
                onHeight()
            }
        )
        cards = [StackedCard(controls.fileRows), StackedCard(controls.imageRows)]
        for card in cards {
            card.translatesAutoresizingMaskIntoConstraints = false
            addSubview(card)
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsView.sideInset),
                card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsView.sideInset),
            ])
        }
        NSLayoutConstraint.activate([
            cards[0].topAnchor.constraint(equalTo: topAnchor, constant: SettingsView.topInset),
            cards[1].topAnchor.constraint(equalTo: cards[0].bottomAnchor, constant: SettingsView.spacing),
        ])
        show(settings)
    }

    required init?(coder: NSCoder) { nil }

    var height: CGFloat { cards.map(\.height).reduce(0, +) + SettingsView.spacing }

    func show(_ settings: CaptureSettings) {
        controls.show(settings.saving, for: .save)
    }
}
