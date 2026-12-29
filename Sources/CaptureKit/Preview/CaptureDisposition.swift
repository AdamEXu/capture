struct CaptureDisposition: Equatable, Sendable {
    private(set) var done: ExportSet = []
    private(set) var failed: ExportSet = []

    var saved: Bool { done.contains(.save) }
    // A copy only lasts until the next one, so it does not make up for a save that failed.
    var isHandled: Bool { saved || (!done.isEmpty && !failed.contains(.save)) }

    mutating func began(_ exports: ExportSet) {
        done.formUnion(exports)
    }

    mutating func ended(_ exports: ExportSet, failed failures: ExportSet) {
        let finished = exports.subtracting(failures)
        done = done.subtracting(failures).union(finished)
        failed = failed.union(failures).subtracting(finished)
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
