struct CaptureDisposition: Equatable, Sendable {
    private(set) var done: ExportSet = []
    private(set) var failed: ExportSet = []
    private var saves: [SavingSettings] = []

    var saved: Bool { done.contains(.save) }
    // A copy only lasts until the next one, so it does not make up for a save that failed.
    var isHandled: Bool { saved || (!done.isEmpty && !failed.contains(.save)) }

    mutating func began(_ request: ExportRequest) {
        add(request.exports, request.saving)
    }

    mutating func ended(_ request: ExportRequest, failed failures: ExportSet) {
        if failures.contains(.save) { saves.removeAll { $0 == request.saving } }
        done.subtract(saves.isEmpty ? failures : failures.subtracting(.save))
        let finished = request.exports.subtracting(failures)
        add(finished, request.saving)
        failed = failed.union(failures).subtracting(finished)
    }

    private mutating func add(_ exports: ExportSet, _ saving: SavingSettings) {
        done.formUnion(exports)
        if exports.contains(.save), !saves.contains(saving) { saves.append(saving) }
    }

    // Saving the same way again would write a second file; copying again only refreshes the clipboard.
    func request(for action: PreviewAction, saving: SavingSettings) -> ExportRequest {
        ExportRequest(exports: saves.contains(saving) ? action.exports.subtracting(.save) : action.exports, saving: saving)
    }

    func exportsOnTimeout(_ action: PreviewAction) -> ExportSet {
        isHandled ? [] : action.exports
    }

    var exportsOnReplacement: ExportSet {
        isHandled ? [] : .save
    }
}
