import Foundation

@MainActor
final class SettingsStore {
    static let shared = {
        let store = SettingsStore(defaults: .standard)
        ToolLocator.shared.follow(store)
        return store
    }()

    private static let closeAfterExportKey = "previewCloseAfterExport"
    private static let hideAfterKey = "previewHideAfter"
    private static let timeoutActionKey = "previewTimeoutAction"
    private static let customActionsKey = "customActions"
    private static let savingKey = "saving"
    private static let toolPathsKey = "toolPaths"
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
        new.dropMissingActions()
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
            defaults.set(new.corners[corner]?.storedValue ?? Self.noAction, forKey: Self.key(for: corner))
        }
        if new.closesAfterExport != old.closesAfterExport { defaults.set(new.closesAfterExport, forKey: Self.closeAfterExportKey) }
        if new.hideDelay != old.hideDelay { defaults.set(new.hideDelay.storedValue, forKey: Self.hideAfterKey) }
        if new.timeoutAction != old.timeoutAction { defaults.set(new.timeoutAction.storedValue, forKey: Self.timeoutActionKey) }
        if new.customActions != old.customActions { defaults.set(new.customActions.map(\.stored), forKey: Self.customActionsKey) }
        if new.saving != old.saving { defaults.set(new.saving.stored, forKey: Self.savingKey) }
        if new.toolPaths != old.toolPaths {
            defaults.set(Dictionary(uniqueKeysWithValues: new.toolPaths.map { ($0.rawValue, $1) }), forKey: Self.toolPathsKey)
        }
    }

    private static func read(_ defaults: UserDefaults) -> CaptureSettings {
        var settings = CaptureSettings()
        for corner in PreviewCorner.allCases {
            guard let stored = defaults.object(forKey: key(for: corner)) as? String else { continue }
            settings.corners[corner] = stored == noAction ? nil : ActionID(storedValue: stored)
        }
        if let closes = defaults.object(forKey: closeAfterExportKey) as? Bool { settings.closesAfterExport = closes }
        settings.hideDelay = HideDelay(storedValue: defaults.object(forKey: hideAfterKey) as? Int)
        if let stored = defaults.object(forKey: timeoutActionKey) as? String { settings.timeoutAction = ActionID(storedValue: stored) }
        if let stored = defaults.object(forKey: customActionsKey) as? [Any] { settings.customActions = customActions(from: stored) }
        settings.saving = SavingSettings(stored: defaults.object(forKey: savingKey))
        for (name, path) in defaults.dictionary(forKey: toolPathsKey) ?? [:] {
            if let tool = ExternalTool(rawValue: name), let path = path as? String { settings.toolPaths[tool] = path }
        }
        settings.dropMissingActions()
        return settings
    }

    private static func customActions(from stored: [Any]) -> [CustomAction] {
        var taken: Set = ["", noAction]
        taken.formUnion(PreviewAction.builtIn.map(\.id.storedValue))
        return stored.compactMap(CustomAction.init(stored:)).filter { taken.insert($0.id).inserted }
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

extension ToolLocator {
    @MainActor @discardableResult
    func follow(_ store: SettingsStore) -> SettingsObservation {
        var known = store.settings.toolPaths
        for (tool, path) in known { setChosenPath(path, for: tool) }
        return store.observe { settings in
            for tool in ExternalTool.allCases where settings.toolPaths[tool] != known[tool] {
                self.setChosenPath(settings.toolPaths[tool], for: tool)
            }
            known = settings.toolPaths
        }
    }
}

private extension CustomAction {
    init?(stored: Any) {
        guard let fields = stored as? [String: Any], let id = fields["id"] as? String else { return nil }
        self.init(
            id: id, name: fields["name"] as? String ?? "", symbolName: fields["symbol"] as? String ?? Self.fallbackSymbolName,
            saves: fields["save"] as? Bool ?? false, copies: fields["copy"] as? Bool ?? false,
            discards: fields["discard"] as? Bool ?? false
        )
        runsCommand = fields["runsCommand"] as? Bool ?? false
        command = fields["command"] as? String ?? ""
        ownSaving = fields["saving"].map(SavingSettings.init(stored:))
        usesDefaultSaving = ownSaving == nil || fields["usesDefaultSaving"] as? Bool ?? true
    }

    var stored: [String: Any] {
        var fields: [String: Any] = ["id": id, "name": name, "symbol": symbolName, "save": saves, "copy": copies, "discard": discards]
        if runsCommand { fields["runsCommand"] = true }
        if !command.isEmpty { fields["command"] = command }
        if !usesDefaultSaving { fields["usesDefaultSaving"] = false }
        if let ownSaving { fields["saving"] = ownSaving.stored }
        return fields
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
