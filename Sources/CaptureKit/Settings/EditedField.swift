import AppKit

// A text field that brings its own field editor instead of borrowing the window's.
class EditedField: NSTextField {
    override class var cellClass: AnyClass? {
        get { EditedFieldCell.self }
        set {}
    }

    let editor: NSTextView
    var onChange: () -> Void = {}

    init(editor: NSTextView) {
        self.editor = editor
        super.init(frame: .zero)
        editor.isFieldEditor = true
        editor.allowsUndo = true
        isEditable = true
        isSelectable = true
        isBezeled = true
        bezelStyle = .roundedBezel
        usesSingleLineMode = true
        cell?.isScrollable = true
        cell?.wraps = false
    }

    required init?(coder: NSCoder) { nil }

    fileprivate func editorDidStart() { configureEditor() }

    func configureEditor() {}

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        onChange()
    }

    override func textDidEndEditing(_ notification: Notification) {
        clearUndo()
        super.textDidEndEditing(notification)
    }

    // Undo works on ranges of the text it was recorded for, and would damage any other.
    func clearUndo() { editor.undoManager?.removeAllActions() }
}

private final class EditedFieldCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        (controlView as? EditedField)?.editor
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect, in: controlView, editor: editor, delegate: delegate, event: event)
        (controlView as? EditedField)?.editorDidStart()
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: rect, in: controlView, editor: editor, delegate: delegate, start: start, length: length)
        (controlView as? EditedField)?.editorDidStart()
    }
}

extension NSTextView {
    func turnOffSubstitutions() {
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        inlinePredictionType = .no
        writingToolsBehavior = .none
    }
}
