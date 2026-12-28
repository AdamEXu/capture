import AppKit
import Carbon.HIToolbox
import os

@MainActor
final class CaptureController: NSObject {
    private enum Kind: Int32 {
        case region = 0
        case screen = 1
    }

    private typealias CaptureEntry = @convention(c) (Int32, Bool, Double) -> Void
    private typealias SettingsEntry = @convention(c) () -> Void
    private typealias QuitEntry = @convention(c) (@escaping @convention(block) (Bool) -> Void) -> Bool

    private let onNeedsPermission: () -> Void
    private var hotkeys: Hotkeys?
    private var library: UnsafeMutableRawPointer?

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
        guard let symbol = symbol("capture_run") else { return }
        unsafeBitCast(symbol, to: CaptureEntry.self)(kind.rawValue, toClipboard, time)
    }

    func showSettings() {
        guard let symbol = symbol("capture_show_settings") else { return }
        unsafeBitCast(symbol, to: SettingsEntry.self)()
    }

    func prepareToQuit(then reply: @escaping (Bool) -> Void) -> Bool {
        guard library != nil, let symbol = symbol("capture_prepare_to_quit") else { return true }
        return unsafeBitCast(symbol, to: QuitEntry.self)(reply)
    }

    private func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        guard let library = loadLibrary(), let symbol = dlsym(library, name) else {
            Logger.capture.error("Could not load CaptureKit: \(dlerror().map { String(cString: $0) } ?? "no bundle")")
            return nil
        }
        return symbol
    }

    // CaptureKit is a separate dylib so ScreenCaptureKit and the capture UI cost nothing until first used.
    private func loadLibrary() -> UnsafeMutableRawPointer? {
        if let library { return library }
        guard let url = Bundle.main.privateFrameworksURL?.appendingPathComponent("libCaptureKit.dylib") else { return nil }
        library = dlopen(url.path, RTLD_NOW | RTLD_LOCAL)
        return library
    }
}
