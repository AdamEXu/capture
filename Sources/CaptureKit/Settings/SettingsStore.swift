import Foundation

@MainActor
final class SettingsStore {
    static let shared = SettingsStore(defaults: .standard)

    private static let closeAfterExportKey = "previewCloseAfterExport"
    private static let hideAfterKey = "previewHideAfter"
    private static let timeoutActionKey = "previewTimeoutAction"
    private static let noAction = "none"

    private let defaults: UserDefaults
    private var handlers: [(id: UUID, handler: @MainActor (CaptureSettings) -> Void)] = []
    private(set) var settings: CaptureSettings

    init(defaults: UserDefaults) {
        self.defaults = defaults
        settings = Self.read(defaults)
    }

    func update(_ change: (inout CaptureSettings) -> Void) {
        let old = settings
        var new = settings
        change(&new)
        guard new != old else { return }
        settings = new
        write(new, replacing: old)
        for (id, handler) in handlers where handlers.contains(where: { $0.id == id }) {
            handler(settings)
        }
    }

    func observe(_ handler: @escaping @MainActor (CaptureSettings) -> Void) -> SettingsObservation {
        let id = UUID()
        handlers.append((id, handler))
        return SettingsObservation { [weak self] in self?.handlers.removeAll { $0.id == id } }
    }

    private func write(_ new: CaptureSettings, replacing old: CaptureSettings) {
        for corner in PreviewCorner.allCases where new.corners[corner] != old.corners[corner] {
            defaults.set(new.corners[corner]?.rawValue ?? Self.noAction, forKey: Self.key(for: corner))
        }
        if new.closesAfterExport != old.closesAfterExport { defaults.set(new.closesAfterExport, forKey: Self.closeAfterExportKey) }
        if new.hideDelay != old.hideDelay { defaults.set(new.hideDelay.storedValue, forKey: Self.hideAfterKey) }
        if new.timeoutAction != old.timeoutAction { defaults.set(new.timeoutAction.rawValue, forKey: Self.timeoutActionKey) }
    }

    private static func read(_ defaults: UserDefaults) -> CaptureSettings {
        var settings = CaptureSettings()
        for corner in PreviewCorner.allCases {
            guard let stored = defaults.object(forKey: key(for: corner)) as? String else { continue }
            if stored == noAction {
                settings.corners[corner] = nil
            } else if let action = PreviewAction(rawValue: stored) {
                settings.corners[corner] = action
            }
        }
        if let closes = defaults.object(forKey: closeAfterExportKey) as? Bool { settings.closesAfterExport = closes }
        settings.hideDelay = HideDelay(storedValue: defaults.object(forKey: hideAfterKey) as? Int)
        if let stored = defaults.object(forKey: timeoutActionKey) as? String, let action = TimeoutAction(rawValue: stored) {
            settings.timeoutAction = action
        }
        return settings
    }

    private static func key(for corner: PreviewCorner) -> String {
        switch corner {
        case .topLeft: "previewCornerTopLeft"
        case .topRight: "previewCornerTopRight"
        case .bottomLeft: "previewCornerBottomLeft"
        case .bottomRight: "previewCornerBottomRight"
        }
    }
}

@MainActor
final class SettingsObservation {
    private let onCancel: () -> Void

    fileprivate init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel()
    }
}
