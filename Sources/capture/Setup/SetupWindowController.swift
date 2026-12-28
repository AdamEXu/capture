import AppKit

@MainActor
enum SetupState {
    private static let completeKey = "setupComplete"

    static var isComplete: Bool {
        get { UserDefaults.standard.bool(forKey: completeKey) }
        set { UserDefaults.standard.set(newValue, forKey: completeKey) }
    }
}

@MainActor
final class SetupWindowController: NSObject, NSWindowDelegate {
    private static let contentWidth: CGFloat = 520
    private static let margin: CGFloat = 24
    private static let textWidth: CGFloat = contentWidth - margin * 2 - 32 - 20 - 12

    private static let sectionGap: CGFloat = 22
    private static let cardInset: CGFloat = 10

    private let window: NSWindow
    private let onClose: () -> Void
    private let onRelaunch: () -> Void
    private var observer: ShortcutsObserver?

    private let screenBadge = StatusBadge(diameter: 20)
    private let screenDetail = SetupUI.paragraph("", width: textWidth)
    private var grantButton: NSButton!
    private var relaunchButton: NSButton!

    private let shortcutsBadge = StatusBadge(diameter: 20)
    private let shortcutsDetail = SetupUI.paragraph("", width: textWidth)
    private var shortcutBadges: [Int: StatusBadge] = [:]
    private var turnOffButton: NSButton!
    private var turnOffFailed = false

    private let loginBadge = StatusBadge(diameter: 20)
    private let loginDetail = SetupUI.paragraph("", width: textWidth - 66)
    private let loginSwitch = NSSwitch()

    private let scrollEdges = [SetupUI.separator(), SetupUI.separator()]

    init(onClose: @escaping () -> Void, onRelaunch: @escaping () -> Void) {
        self.onClose = onClose
        self.onRelaunch = onRelaunch
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 600),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        super.init()
        window.title = "capture Setup"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = makeContent()
        refresh()
        window.center()
        fitWindow(clamping: true)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensDidChange), name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    func show() {
        refresh()
        startWatching()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        kill(getppid(), SetupProcess.readySignal)
    }

    private func makeContent() -> NSView {
        let cards = SetupUI.stack(
            [makeScreenRecordingCard(), makeShortcutsCard(), makeLoginCard()],
            axis: .vertical, spacing: 14, alignment: .leading
        )
        for card in cards.arrangedSubviews {
            card.widthAnchor.constraint(equalToConstant: Self.contentWidth - Self.margin * 2).isActive = true
        }
        let header = makeHeader()
        let footer = makeFooter()
        let scroll = SetupUI.scrollView(cards, insets: NSEdgeInsets(top: Self.cardInset, left: Self.margin, bottom: Self.cardInset, right: 0))
        let root = NSView()
        for view in [header, scroll, footer] + scrollEdges {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        // Below windowSizeStayPut, so it sets the fitting size without ever resizing the window.
        let natural = scroll.heightAnchor.constraint(equalTo: scroll.documentView!.heightAnchor)
        natural.priority = .windowSizeStayPut - 10
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: Self.contentWidth),
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 36),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Self.sectionGap - Self.cardInset),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            natural,
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: Self.sectionGap - Self.cardInset),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            root.bottomAnchor.constraint(equalTo: footer.bottomAnchor, constant: Self.margin),
            scrollEdges[0].topAnchor.constraint(equalTo: scroll.topAnchor),
            scrollEdges[1].bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
        ])
        for edge in scrollEdges {
            edge.leadingAnchor.constraint(equalTo: root.leadingAnchor).isActive = true
            edge.trailingAnchor.constraint(equalTo: root.trailingAnchor).isActive = true
        }
        return root
    }

    private func makeHeader() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let title = SetupUI.label("Set up capture", size: 22, weight: .bold)
        let subtitle = SetupUI.paragraph(
            "A few quick steps so capture can take over screenshots.",
            width: Self.contentWidth - Self.margin * 2 - 64 - 16, size: 13
        )
        let text = SetupUI.stack([title, subtitle], axis: .vertical, spacing: 4, alignment: .leading)
        return SetupUI.stack([icon, text], axis: .horizontal, spacing: 16, alignment: .centerY)
    }

    private func makeScreenRecordingCard() -> NSView {
        grantButton = SetupUI.button("Grant Access…", target: self, action: #selector(grantScreenRecording))
        relaunchButton = SetupUI.button("Relaunch capture", target: self, action: #selector(relaunch))
        let buttons = SetupUI.stack([grantButton, relaunchButton], axis: .horizontal, spacing: 8, alignment: .centerY)
        let content = stepContent(title: "Screen Recording", detail: screenDetail, extra: [buttons])
        return SetupUI.card(badge: screenBadge, content: content)
    }

    private func makeShortcutsCard() -> NSView {
        var rows: [NSView] = []
        for shortcut in ScreenshotShortcuts.all {
            let badge = StatusBadge(diameter: 14)
            shortcutBadges[shortcut.id] = badge
            let keys = SetupUI.label(shortcut.keys, size: 12, weight: .medium)
            keys.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            keys.alignment = .left
            keys.widthAnchor.constraint(equalToConstant: 42).isActive = true
            let title = SetupUI.label(shortcut.title, size: 12, color: .secondaryLabelColor)
            rows.append(SetupUI.stack([badge, keys, title], axis: .horizontal, spacing: 8, alignment: .centerY))
        }
        let list = SetupUI.stack(rows, axis: .vertical, spacing: 6, alignment: .leading)

        turnOffButton = SetupUI.button("Turn Off for Me", target: self, action: #selector(turnOffShortcuts))
        let openSettings = SetupUI.button("Open Keyboard Settings…", target: self, action: #selector(openKeyboardSettings))
        let buttons = SetupUI.stack([turnOffButton, openSettings], axis: .horizontal, spacing: 8, alignment: .centerY)
        let manual = SetupUI.paragraph(
            "To do it by hand, click Keyboard Shortcuts…, choose Screenshots, and uncheck the items above.",
            width: Self.textWidth, size: 11
        )

        let content = stepContent(title: "Turn off macOS screenshot shortcuts", detail: shortcutsDetail, extra: [list, buttons, manual])
        content.setCustomSpacing(12, after: shortcutsDetail)
        content.setCustomSpacing(12, after: list)
        return SetupUI.card(badge: shortcutsBadge, content: content)
    }

    private func makeLoginCard() -> NSView {
        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)
        let content = stepContent(title: "Open at login", detail: loginDetail, extra: [])
        return SetupUI.card(badge: loginBadge, content: content, accessory: loginSwitch)
    }

    private func makeFooter() -> NSView {
        let hint = SetupUI.label("You can reopen setup from the menu bar.", size: 11, color: .tertiaryLabelColor)
        let done = SetupUI.button("Done", target: self, action: #selector(finish), prominence: .primary)
        done.keyEquivalent = "\r"
        done.widthAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
        let footer = SetupUI.stack([hint], axis: .horizontal, spacing: 8, alignment: .centerY)
        footer.addView(done, in: .trailing)
        return footer
    }

    private func stepContent(title: String, detail: NSTextField, extra: [NSView]) -> NSStackView {
        let heading = SetupUI.label(title, size: 13, weight: .semibold)
        let content = SetupUI.stack([heading, detail] + extra, axis: .vertical, spacing: 8, alignment: .leading)
        content.setCustomSpacing(3, after: heading)
        return content
    }

    private func startWatching() {
        guard observer == nil else { return }
        observer = ShortcutsObserver { [weak self] in
            self?.refreshShortcuts()
        }
    }

    private func refresh() {
        refreshScreenRecording()
        refreshShortcuts()
        refreshLogin()
    }

    private func fitWindow(clamping: Bool = false) {
        guard let content = window.contentView, let screen = window.screen ?? .main else { return }
        let natural = window.frameRect(forContentRect: NSRect(origin: .zero, size: content.fittingSize)).size
        let frame = SetupWindowFrame.fitting(natural: natural, current: window.frame, visible: screen.visibleFrame)
        for edge in scrollEdges { edge.isHidden = frame.height >= natural.height }
        guard frame != window.frame, clamping || frame.size != window.frame.size else { return }
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private func fitAfterDrag() {
        guard NSEvent.pressedMouseButtons == 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.fitAfterDrag() }
            return
        }
        fitWindow()
    }

    @objc private func screensDidChange() {
        fitWindow(clamping: true)
    }

    private func refreshScreenRecording() {
        let granted = ScreenRecording.isGranted
        let requested = ScreenRecording.wasRequested
        screenBadge.isDone = granted
        grantButton.isEnabled = !granted
        grantButton.title = requested ? "Open Settings…" : "Grant Access…"
        relaunchButton.isHidden = granted || !requested
        screenDetail.stringValue = granted
            ? "capture can see the screen."
            : requested
                ? "Turn on capture in the list, then relaunch to apply it."
                : "capture needs this to see what is on screen."
        fitWindow()
    }

    private func refreshShortcuts() {
        let states = ScreenshotShortcuts.enabledStates()
        var allOff = true
        for (id, badge) in shortcutBadges {
            let off = states[id] == false
            badge.isDone = off
            allOff = allOff && off
        }
        shortcutsBadge.isDone = allOff
        turnOffButton.isEnabled = !allOff
        if allOff { turnOffFailed = false }
        shortcutsDetail.textColor = turnOffFailed ? .systemRed : .secondaryLabelColor
        shortcutsDetail.stringValue = allOff
            ? "All five are off, so the keys are free for capture."
            : turnOffFailed
                ? "That did not work. Turn them off in Keyboard Settings instead."
                : "Frees these keys so capture can use them."
        fitWindow()
    }

    private func refreshLogin() {
        let state = LoginItem.state
        loginBadge.isDone = state == .enabled
        loginSwitch.state = state == .disabled ? .off : .on
        loginDetail.stringValue = switch state {
        case .enabled: "capture starts when you log in."
        case .disabled: "Start capture automatically when you log in."
        case .needsApproval: "Allow capture in Login Items settings to finish."
        }
        fitWindow()
    }

    @objc private func grantScreenRecording() {
        ScreenRecording.request()
        refreshScreenRecording()
    }

    @objc private func relaunch() {
        onRelaunch()
    }

    @objc private func turnOffShortcuts() {
        turnOffButton.isEnabled = false
        ScreenshotShortcuts.disableAll { [weak self] ok in
            guard let self else { return }
            turnOffFailed = !ok
            refreshShortcuts()
        }
    }

    @objc private func openKeyboardSettings() {
        KeyboardSettings.open()
    }

    @objc private func toggleLogin() {
        if LoginItem.state == .needsApproval {
            LoginItem.openSettings()
        } else {
            LoginItem.setEnabled(loginSwitch.state == .on)
        }
        refreshLogin()
    }

    @objc private func finish() {
        SetupState.isComplete = true
        window.close()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        fitAfterDrag()
    }

    func windowWillClose(_ notification: Notification) {
        observer?.invalidate()
        observer = nil
        window.delegate = nil
        onClose()
    }
}
