import AppKit

final class NameField: EditedField {
    private var lastSelection: NSRange?
    private var nameEditor: NameEditor { editor as! NameEditor }

    init() {
        super.init(editor: NameEditor(usingTextLayoutManager: false))
        font = NameText.font
        allowsEditingTextAttributes = true
        setAccessibilityLabel("Name")
    }

    required init?(coder: NSCoder) { nil }

    var template: NameTemplate {
        get { NameText.template(from: currentEditor() == nil ? attributedStringValue : editor.attributedString()) }
        set {
            guard newValue != template else { return }
            lastSelection = nil
            attributedStringValue = NameText.attributed(newValue)
            if currentEditor() != nil { clearUndo() }
        }
    }

    func insert(_ token: NameToken) {
        if currentEditor() == nil {
            let selection = lastSelection
            window?.makeFirstResponder(self)
            let length = editor.attributedString().length
            editor.setSelectedRange(selection.flatMap { $0.upperBound <= length ? $0 : nil } ?? NSRange(location: length, length: 0))
        }
        editor.insertText(NameText.pill(token), replacementRange: editor.selectedRange())
        editor.scrollRangeToVisible(editor.selectedRange())
    }

    override func configureEditor() {
        editor.turnOffSubstitutions()
        editor.isRichText = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        lastSelection = editor.selectedRange()
        super.textDidEndEditing(notification)
    }

    override func accessibilityValue() -> String? { NameText.spoken(template) }
}

@MainActor
enum NameText {
    nonisolated static var font: NSFont { .systemFont(ofSize: 13) }
    static var attributes: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: NSColor.controlTextColor] }

    static func attributed(_ template: NameTemplate) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for part in template.parts {
            switch part {
            case .text(let text): result.append(NSAttributedString(string: text, attributes: attributes))
            case .token(let token): result.append(pill(token))
            }
        }
        return result
    }

    static func pill(_ token: NameToken) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.attachmentCell = NamePillCell(token)
        let result = NSMutableAttributedString(attachment: attachment)
        result.addAttributes(attributes, range: NSRange(location: 0, length: result.length))
        return result
    }

    static func template(from text: NSAttributedString) -> NameTemplate {
        var parts: [NameTemplate.Part] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let cell = (value as? NSTextAttachment)?.attachmentCell as? NamePillCell {
                parts += Array(repeating: .token(cell.token), count: range.length)
            } else {
                parts.append(.text((text.string as NSString).substring(with: range)))
            }
        }
        return NameTemplate(parts: parts)
    }

    static func spoken(_ template: NameTemplate) -> String {
        template.parts.map { part in
            switch part {
            case .text(let text): text
            case .token(let token): token.title
            }
        }.joined(separator: " ").replacing(#/\s+/#, with: " ")
    }
}

final class NameEditor: NSTextView {
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { NameText.attributes }
        set {}
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string else { return false }
        return pboard.setString(NameText.template(from: attributedString().attributedSubstring(from: selectedRange())).text, forType: .string)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let text = pboard.string(forType: .string) else { return false }
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        insertText(NameText.attributed(NameTemplate(line)), replacementRange: selectedRange())
        return true
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        needsDisplay = true
    }

    override func didChangeText() {
        if undoManager?.isUndoing != true, undoManager?.isRedoing != true, replaceTypedToken() { return }
        super.didChangeText()
    }

    private func replaceTypedToken() -> Bool {
        for token in NameToken.allCases {
            let range = (string as NSString).range(of: NameTemplate(parts: [.token(token)]).text)
            guard range.location != NSNotFound else { continue }
            insertText(NameText.pill(token), replacementRange: range)
            return true
        }
        return false
    }
}

private final class NamePillCell: NSTextAttachmentCell {
    private nonisolated static let height: CGFloat = 18
    private nonisolated static let padding: CGFloat = 6
    private nonisolated static let margin: CGFloat = 1.5

    let token: NameToken

    init(_ token: NameToken) {
        self.token = token
        super.init(textCell: token.title)
        setAccessibilityLabel(token.title)
    }

    required init(coder: NSCoder) { fatalError() }

    // NSCell copies its memory as it is, which would release the token's storage twice if it held a reference.
    override func copy(with zone: NSZone? = nil) -> Any { NamePillCell(token) }

    private nonisolated var pillText: NSAttributedString {
        NSAttributedString(string: token.title, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.controlTextColor])
    }

    // A pill is taller than the line it reports, so that lines with and without one have their text at the same height.
    override func cellSize() -> NSSize {
        NSSize(width: ceil(pillText.size().width) + (Self.padding + Self.margin) * 2, height: ceil(NameText.font.ascender - NameText.font.descender))
    }

    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: NameText.font.descender) }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        draw(in: cellFrame, isSelected: false)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex: Int, layoutManager: NSLayoutManager) {
        let view = controlView as? NSTextView
        draw(in: cellFrame, isSelected: view?.window?.firstResponder === view && view?.selectedRange().contains(characterIndex) == true)
    }

    private func draw(in frame: NSRect, isSelected: Bool) {
        let pill = NSRect(x: frame.minX + Self.margin, y: frame.midY - Self.height / 2, width: frame.width - Self.margin * 2, height: Self.height)
        let fill = isSelected ? NSColor.controlAccentColor : .controlAccentColor.withAlphaComponent(0.2)
        fill.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        let text = NSMutableAttributedString(attributedString: pillText)
        if isSelected { text.addAttribute(.foregroundColor, value: NSColor.alternateSelectedControlTextColor, range: NSRange(location: 0, length: text.length)) }
        text.draw(at: NSPoint(x: pill.minX + Self.padding, y: pill.midY - text.size().height / 2))
    }
}
