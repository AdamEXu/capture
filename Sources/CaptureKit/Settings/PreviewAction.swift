import AppKit

struct ExportSet: OptionSet, Sendable {
    let rawValue: Int
    static let save = ExportSet(rawValue: 1)
    static let copy = ExportSet(rawValue: 2)
}

enum ActionID: Hashable, Sendable {
    case save, copy, discard
    case custom(String)

    init(storedValue: String) {
        switch storedValue {
        case "save": self = .save
        case "copy": self = .copy
        case "discard": self = .discard
        default: self = .custom(storedValue)
        }
    }

    var storedValue: String {
        switch self {
        case .save: "save"
        case .copy: "copy"
        case .discard: "discard"
        case .custom(let id): id
        }
    }
}

struct CustomAction: Identifiable, Equatable, Sendable {
    static let fallbackSymbolName = "bolt"

    // Versions without custom actions stored this id for their Save and Copy timer choice, so it must not change.
    static let saveAndCopy = CustomAction(
        id: "saveAndCopy", name: "Save and Copy", symbolName: "square.and.arrow.down.on.square", saves: true, copies: true
    )

    let id: String
    var name: String
    var symbolName: String
    var saves: Bool
    var copies: Bool
    var discards: Bool

    init(
        id: String = UUID().uuidString, name: String, symbolName: String = fallbackSymbolName,
        saves: Bool = false, copies: Bool = false, discards: Bool = false
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.saves = saves
        self.copies = copies
        self.discards = discards
    }

    var actionID: ActionID { .custom(id) }
}

struct PreviewAction: Equatable, Sendable {
    static let save = PreviewAction(
        id: .save, title: "Save", symbolName: "square.and.arrow.down", toolTip: "Save to Desktop (⌘S)", exports: .save
    )
    static let copy = PreviewAction(
        id: .copy, title: "Copy", symbolName: "doc.on.doc", symbolPointSize: 13, toolTip: "Copy (⌘C)", exports: .copy
    )
    static let discard = PreviewAction(
        id: .discard, title: "Discard", symbolName: "xmark", toolTip: "Discard (Esc)", discards: true
    )
    static let builtIn = [save, copy, discard]

    let id: ActionID
    let title: String
    let symbolName: String
    var symbolPointSize: CGFloat = 14
    let toolTip: String
    var exports: ExportSet = []
    var discards = false

    @MainActor
    var image: NSImage? {
        NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: CustomAction.fallbackSymbolName, accessibilityDescription: nil)
    }
}

extension PreviewAction {
    init(_ custom: CustomAction) {
        var exports: ExportSet = []
        if custom.saves { exports.insert(.save) }
        if custom.copies { exports.insert(.copy) }
        self.init(
            id: custom.actionID, title: custom.name, symbolName: custom.symbolName, toolTip: custom.name,
            exports: exports, discards: custom.discards
        )
    }
}
