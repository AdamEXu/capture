struct CaptureDisposition: Equatable, Sendable {
    private(set) var done: ExportSet = []

    var saved: Bool { done.contains(.save) }
    var isHandled: Bool { !done.isEmpty }

    mutating func record(_ exports: ExportSet) {
        done.formUnion(exports)
    }

    mutating func retract(_ exports: ExportSet) {
        done.subtract(exports)
    }

    // Saving again would write a second file; copying again only refreshes the clipboard.
    func exports(for action: PreviewAction) -> ExportSet {
        saved ? action.exports.subtracting(.save) : action.exports
    }

    func exportsOnTimeout(_ action: PreviewAction) -> ExportSet {
        isHandled ? [] : action.exports
    }

    var exportsOnReplacement: ExportSet {
        isHandled ? [] : .save
    }
}
