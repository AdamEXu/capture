import Foundation

enum PreviewCorner: String, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
}

struct CornerActions: Equatable, Sendable {
    var topLeft: ActionID? = .discard
    var topRight: ActionID?
    var bottomLeft: ActionID? = .save
    var bottomRight: ActionID? = .copy

    subscript(corner: PreviewCorner) -> ActionID? {
        get {
            switch corner {
            case .topLeft: topLeft
            case .topRight: topRight
            case .bottomLeft: bottomLeft
            case .bottomRight: bottomRight
            }
        }
        set {
            switch corner {
            case .topLeft: topLeft = newValue
            case .topRight: topRight = newValue
            case .bottomLeft: bottomLeft = newValue
            case .bottomRight: bottomRight = newValue
            }
        }
    }

    var assigned: [(corner: PreviewCorner, action: ActionID)] {
        PreviewCorner.allCases.compactMap { corner in self[corner].map { (corner, $0) } }
    }
}

enum HideDelay: Equatable, Sendable {
    case immediately
    case seconds(Int)
    case never

    static let choices = [5, 10, 15, 20, 30, 45, 60, 120, 300]
    static let `default` = HideDelay.seconds(15)

    init(storedValue: Int?) {
        switch storedValue {
        case 0: self = .immediately
        case -1: self = .never
        case let value? where Self.choices.contains(value): self = .seconds(value)
        default: self = .default
        }
    }

    var storedValue: Int {
        switch self {
        case .immediately: 0
        case .seconds(let seconds): seconds
        case .never: -1
        }
    }

    var title: String {
        switch self {
        case .immediately: "Immediately"
        case .seconds(60): "1 minute"
        case .seconds(let seconds) where seconds > 60: "\(seconds / 60) minutes"
        case .seconds(let seconds): "\(seconds) seconds"
        case .never: "Never"
        }
    }

    var interval: TimeInterval? {
        if case .seconds(let seconds) = self { TimeInterval(seconds) } else { nil }
    }
}

struct CaptureSettings: Equatable, Sendable {
    var corners = CornerActions()
    var closesAfterExport = true
    var hideDelay = HideDelay.default
    var timeoutAction = ActionID.save
    var customActions = [CustomAction.saveAndCopy]
    var saving = SavingSettings()
    var toolPaths: [ExternalTool: String] = [:]

    func saving(for id: ActionID) -> SavingSettings {
        customActions.first { $0.actionID == id }?.saving(defaults: saving) ?? saving
    }

    func request(for id: ActionID, exports: ExportSet) -> ExportRequest {
        let command = customActions.first { $0.actionID == id }?.activeCommand
        return ExportRequest(exports: exports, saving: saving(for: id), command: command, action: id)
    }

    func request(for action: PreviewAction) -> ExportRequest {
        request(for: action.id, exports: action.exports)
    }

    var externalTools: Set<ExternalTool> {
        Set(([.save] + customActions.map(\.actionID)).compactMap { saving(for: $0).type.tool })
    }

    // In menu order, with a separator between groups.
    var actionGroups: [[PreviewAction]] {
        var save = PreviewAction.save
        save.toolTip = "Save to \(saving.location.lastPathComponent) (⌘S)"
        return [[save, .copy, .discard], customActions.map(PreviewAction.init)].filter { !$0.isEmpty }
    }

    var actions: [PreviewAction] { actionGroups.flatMap { $0 } }

    func action(_ id: ActionID) -> PreviewAction? {
        actions.first { $0.id == id }
    }

    var resolvedTimeoutAction: PreviewAction { action(timeoutAction) ?? .save }

    mutating func dropMissingActions() {
        let known = Set(actions.map(\.id))
        for (corner, id) in corners.assigned where !known.contains(id) { corners[corner] = nil }
        if !known.contains(timeoutAction) { timeoutAction = .save }
    }
}
