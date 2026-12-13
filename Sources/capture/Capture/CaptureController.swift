import AppKit
import Carbon.HIToolbox
import os

@MainActor
final class CaptureController: NSObject {
    private enum Kind: Int32 {
        case region = 0
        case screen = 1
    }

    private typealias Entry = @convention(c) (Int32, Bool, Double) -> Void

    private let onNeedsPermission: () -> Void
    private var hotkeys: Hotkeys?
    private var entry: Entry?

    init(onNeedsPermission: @escaping () -> Void) {
        self.onNeedsPermission = onNeedsPermission
        super.init()
        let save = cmdKey | shiftKey
        let copy = save | controlKey
        hotkeys = Hotkeys([
            .init(keyCode: kVK_ANSI_4, modifiers: save) { [weak self] in self?.run(.region, toClipboard: false, at: $0) },
            .init(keyCode: kVK_ANSI_3, modifiers: save) { [weak self] in self?.run(.screen, toClipboard: false, at: $0) },
            .init(keyCode: kVK_ANSI_4, modifiers: copy) { [weak self] in self?.run(.region, toClipboard: true, at: $0) },
            .init(keyCode: kVK_ANSI_3, modifiers: copy) { [weak self] in self?.run(.screen, toClipboard: true, at: $0) },
        ])
    }

    func menuItems() -> [NSMenuItem] {
        var items = [
            item("Capture Region", key: "4", action: #selector(captureRegion)),
            item("Capture Screen", key: "3", action: #selector(captureScreen)),
        ]
        if let unavailable = hotkeys?.unavailable, !unavailable.isEmpty {
            let note = NSMenuItem(title: "Some shortcuts are in use by another app", action: nil, keyEquivalent: "")
            note.isEnabled = false
            items.append(note)
        }
        return items
    }

    private func item(_ title: String, key: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = [.command, .shift]
        item.target = self
        return item
    }

    @objc private func captureRegion() {
        run(.region, toClipboard: false, at: ProcessInfo.processInfo.systemUptime)
    }

    @objc private func captureScreen() {
        run(.screen, toClipboard: false, at: ProcessInfo.processInfo.systemUptime)
    }

    private func run(_ kind: Kind, toClipboard: Bool, at time: TimeInterval) {
        guard CGPreflightScreenCaptureAccess() else {
            onNeedsPermission()
            return
        }
        loadEntry()?(kind.rawValue, toClipboard, time)
    }

    // CaptureKit is a separate dylib so ScreenCaptureKit and the capture UI cost nothing until the first capture.
    private func loadEntry() -> Entry? {
        if let entry { return entry }
        guard let url = Bundle.main.privateFrameworksURL?.appendingPathComponent("libCaptureKit.dylib"),
              let handle = dlopen(url.path, RTLD_NOW | RTLD_LOCAL),
              let symbol = dlsym(handle, "capture_run")
        else {
            Logger.capture.error("Could not load CaptureKit: \(dlerror().map { String(cString: $0) } ?? "no bundle")")
            return nil
        }
        entry = unsafeBitCast(symbol, to: Entry.self)
        return entry
    }
}
