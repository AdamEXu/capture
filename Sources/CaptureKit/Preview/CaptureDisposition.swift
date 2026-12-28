struct CaptureDisposition: Equatable, Sendable {
    var saved = false
    var copied = false

    var isHandled: Bool { saved || copied }

    func exportsOnTimeout(_ action: TimeoutAction) -> ExportSet {
        isHandled ? [] : action.exports
    }

    var exportsOnReplacement: ExportSet {
        isHandled ? [] : .save
    }
}
