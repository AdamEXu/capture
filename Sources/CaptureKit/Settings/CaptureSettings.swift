import Foundation

enum PreviewAction: String, CaseIterable, Sendable {
    case save, copy, discard

    var title: String {
        switch self {
        case .save: "Save"
        case .copy: "Copy"
        case .discard: "Discard"
        }
    }

    var symbolName: String {
        switch self {
        case .save: "square.and.arrow.down"
        case .copy: "doc.on.doc"
        case .discard: "xmark"
        }
    }

    var exports: ExportSet {
        switch self {
        case .save: .save
        case .copy: .copy
        case .discard: []
        }
    }

    var symbolPointSize: CGFloat {
        switch self {
        case .save, .discard: 14
        case .copy: 13
        }
    }

    var toolTip: String {
        switch self {
        case .save: "Save to Desktop (⌘S)"
        case .copy: "Copy (⌘C)"
        case .discard: "Discard (Esc)"
        }
    }
}

enum PreviewCorner: String, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
}

struct CornerActions: Equatable, Sendable {
    var topLeft: PreviewAction? = .discard
    var topRight: PreviewAction?
    var bottomLeft: PreviewAction? = .save
    var bottomRight: PreviewAction? = .copy

    subscript(corner: PreviewCorner) -> PreviewAction? {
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

    var assigned: [(corner: PreviewCorner, action: PreviewAction)] {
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

struct ExportSet: OptionSet, Sendable {
    let rawValue: Int
    static let save = ExportSet(rawValue: 1)
    static let copy = ExportSet(rawValue: 2)
}

enum TimeoutAction: String, CaseIterable, Sendable {
    case save, copy, saveAndCopy, discard

    var title: String {
        switch self {
        case .save: PreviewAction.save.title
        case .copy: PreviewAction.copy.title
        case .saveAndCopy: "Save and Copy"
        case .discard: PreviewAction.discard.title
        }
    }

    var symbolName: String {
        switch self {
        case .save: PreviewAction.save.symbolName
        case .copy: PreviewAction.copy.symbolName
        case .saveAndCopy: "square.and.arrow.down.on.square"
        case .discard: PreviewAction.discard.symbolName
        }
    }

    var exports: ExportSet {
        switch self {
        case .save: .save
        case .copy: .copy
        case .saveAndCopy: [.save, .copy]
        case .discard: []
        }
    }
}

struct CaptureSettings: Equatable, Sendable {
    var corners = CornerActions()
    var closesAfterExport = true
    var hideDelay = HideDelay.default
    var timeoutAction = TimeoutAction.save
}
