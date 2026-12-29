struct CaptureDisposition: Equatable, Sendable {
    private struct Version: Equatable {
        let saving: SavingSettings
        let command: String?

        init(_ request: ExportRequest) {
            saving = request.saving
            command = request.command
        }
    }

    private(set) var done: ExportSet = []
    private(set) var failed: ExportSet = []
    private var saves: [Version] = []
    private var failedSave = ActionID.save
    private var saveFailedInCommand = false
    private var commandsRun: Set<String> = []
    private var commandFailed = false

    var saved: Bool { done.contains(.save) }
    var hasFailed: Bool { commandFailed || !failed.isEmpty }
    // A copy only lasts until the next one, so it does not make up for a save that failed.
    var isHandled: Bool { saved || (!done.isEmpty && !failed.contains(.save)) }

    mutating func began(_ request: ExportRequest) {
        add(request.exports, of: request)
        if request.isCommandOnly, let command = request.command { commandsRun.insert(command) }
    }

    mutating func ended(_ request: ExportRequest, _ failure: ExportFailure?) {
        let failures = failure?.exports ?? []
        if failures.contains(.save) {
            saves.removeAll { $0 == Version(request) }
            failedSave = request.action
            saveFailedInCommand = failure?.command != nil
        }
        done.subtract(saves.isEmpty ? failures : failures.subtracting(.save))
        let finished = request.exports.subtracting(failures)
        add(finished, of: request)
        failed = failed.union(failures).subtracting(finished)
        if request.isCommandOnly, let command = request.command {
            commandFailed = failure != nil
            if commandFailed { commandsRun.remove(command) }
        } else if !finished.isEmpty {
            commandFailed = false
        }
    }

    private mutating func add(_ exports: ExportSet, of request: ExportRequest) {
        done.formUnion(exports)
        if exports.contains(.save), !saves.contains(Version(request)) { saves.append(Version(request)) }
    }

    // Saving the same way again would write a second file; copying again only refreshes the clipboard.
    func remaining(of request: ExportRequest) -> ExportRequest {
        guard saves.contains(Version(request)) else { return request }
        var remaining = request
        remaining.exports.remove(.save)
        if remaining.exports.isEmpty { remaining.command = nil }
        return remaining
    }

    func requestOnTimeout(_ request: ExportRequest) -> ExportRequest? {
        let wasRun = request.isCommandOnly && request.command.map(commandsRun.contains) == true
        return isHandled || wasRun || request.isEmpty ? nil : request
    }

    func requestOnReplacement(_ settings: CaptureSettings) -> ExportRequest? {
        isHandled ? nil : saveRequest(settings)
    }

    func saveRequest(_ settings: CaptureSettings) -> ExportRequest {
        settings.request(for: failed.contains(.save) ? failedSave : .save, exports: .save)
    }

    // Running a command that just failed again would only cancel every quit.
    func saveRequestOnQuit(_ settings: CaptureSettings) -> ExportRequest {
        var request = saveRequest(settings)
        if failed.contains(.save), saveFailedInCommand { request.command = nil }
        return request
    }
}
