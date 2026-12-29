import AppKit

final class CommandField: EditedField {
    private static let textFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    init() {
        super.init(editor: CommandEditor(usingTextLayoutManager: false))
        font = Self.textFont
        placeholderString = "magick {input} -resize 50% {output}"
        setAccessibilityLabel("Command")
    }

    required init?(coder: NSCoder) { nil }

    var command: String {
        get { currentEditor()?.string ?? stringValue }
        set {
            guard newValue != command else { return }
            let text = NSMutableAttributedString(string: newValue, attributes: [.font: Self.textFont, .foregroundColor: NSColor.labelColor])
            for range in Self.placeholders(in: newValue) { text.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: range) }
            attributedStringValue = text
            if currentEditor() != nil {
                clearUndo()
                highlight()
            }
        }
    }

    override func configureEditor() {
        editor.turnOffSubstitutions()
        highlight()
    }

    override func textDidChange(_ notification: Notification) {
        highlight()
        super.textDidChange(notification)
    }

    override func textDidEndEditing(_ notification: Notification) {
        let text = command
        super.textDidEndEditing(notification)
        stringValue = ""
        command = text
    }

    private func highlight() {
        guard let layoutManager = editor.layoutManager else { return }
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: (editor.string as NSString).length))
        for range in Self.placeholders(in: editor.string) {
            layoutManager.addTemporaryAttribute(.foregroundColor, value: NSColor.controlAccentColor, forCharacterRange: range)
        }
    }

    private static func placeholders(in text: String) -> [NSRange] {
        text.ranges(of: #/\{(input|output)\}/#).map { NSRange($0, in: text) }
    }
}

final class CommandEditor: NSTextView {
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let text = pboard.string(forType: .string) else { return false }
        insertText(Self.singleLine(text), replacementRange: selectedRange())
        return true
    }

    static func singleLine(_ text: String) -> String {
        guard text.contains(where: \.isNewline) else { return text }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacing(#/[ \t]*\\\n[ \t]*/#, with: " ")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        return lines.dropFirst().reduce(lines.first ?? "") { joined, line in
            joined + (joined.contains(#/([|&;({]|\b(do|then|else))$/#) ? " " : "; ") + line
        }
    }
}
