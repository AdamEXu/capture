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

    func exportsOnTimeout(_ action: TimeoutAction) -> ExportSet {
        isHandled ? [] : action.exports
    }

    var exportsOnReplacement: ExportSet {
        isHandled ? [] : .save
    }
}
