import Foundation

@MainActor
final class ToolObservation {
    private let onCancel: () -> Void

    fileprivate init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel()
    }
}

@MainActor
final class ToolInstaller {
    enum Need: Equatable {
        case install, repair, homebrew
    }

    enum Phase: Equatable {
        case preparing, downloading, installing

        nonisolated init?(output: Data) {
            let text = String(decoding: output, as: UTF8.self)
            let markers: [(String, Phase)] = [
                ("==> Fetching", .downloading), ("==> Downloading", .downloading),
                ("==> Pouring", .installing), ("==> Installing", .installing),
            ]
            let found = markers.compactMap { marker, phase in
                text.range(of: marker, options: .backwards).map { ($0.lowerBound, phase) }
            }
            guard let last = found.max(by: { $0.0 < $1.0 }) else { return nil }
            self = last.1
        }
    }

    enum State: Equatable {
        case unknown
        case ready
        case needed(Need)
        case installing(Phase)
        case failed(String)
    }

    private static let all = Dictionary(uniqueKeysWithValues: ExternalTool.allCases.map { ($0, ToolInstaller(tool: $0)) })
    static func shared(for tool: ExternalTool) -> ToolInstaller { all[tool]! }

    let tool: ExternalTool
    private(set) var state: State {
        didSet {
            guard state != oldValue else { return }
            for (id, handler) in handlers where handlers.contains(where: { $0.id == id }) { handler(state) }
        }
    }

    private let locator: ToolLocator
    private let prefixes: [String]
    private var handlers: [(id: UUID, handler: @MainActor (State) -> Void)] = []
    private var work: Task<Void, Never>?
    private var installID = 0

    init(tool: ExternalTool, locator: ToolLocator = .shared, prefixes: [String] = Homebrew.standardPrefixes) {
        self.tool = tool
        self.locator = locator
        self.prefixes = prefixes
        state = .unknown
        if let status = locator.cachedStatus(of: tool) { state = state(for: status) }
    }

    var isInstalling: Bool {
        if case .installing = state { true } else { false }
    }

    var isMissing: Bool {
        switch state {
        case .needed, .failed: true
        case .unknown, .ready, .installing: false
        }
    }

    func observe(_ handler: @escaping @MainActor (State) -> Void) -> ToolObservation {
        let id = UUID()
        handlers.append((id, handler))
        return ToolObservation { [weak self] in self?.handlers.removeAll { $0.id == id } }
    }

    func check(refreshing: Bool = false) async {
        let status = refreshing ? await locator.refresh(tool) : await locator.status(of: tool)
        if isInstalling { return }
        // The reason an install failed stays readable until the tool works.
        if refreshing, case .failed = state, status.path == nil { return }
        state = state(for: status)
    }

    func choose(_ path: String) async {
        locator.setChosenPath(path, for: tool)
        await check()
    }

    func install() {
        guard !isInstalling else { return }
        guard let homebrew = Homebrew.find(in: prefixes) else { return state = .needed(.homebrew) }
        let cancelled = work
        installID += 1
        let id = installID
        state = .installing(.preparing)
        work = Task {
            await cancelled?.value
            let failure = await run(homebrew, id: id)
            if Task.isCancelled { return await check(refreshing: true) }
            state = failure.map { .failed($0) } ?? .ready
        }
    }

    func cancel() {
        guard isInstalling else { return }
        work?.cancel()
        state = .needed(need)
    }

    private var need: Need {
        guard let homebrew = Homebrew.find(in: prefixes) else { return .homebrew }
        return homebrew.isInstalled(tool.formula) ? .repair : .install
    }

    private func state(for status: ToolStatus) -> State {
        if case .available = status { .ready } else { .needed(need) }
    }

    // Upgrading does nothing when the newest version is the one that broke, which is when reinstalling helps.
    private func run(_ homebrew: Homebrew, id: Int) async -> String? {
        let commands: [Homebrew.Command] = homebrew.isInstalled(tool.formula) ? [.upgrade, .reinstall] : [.install, .reinstall]
        var failure = "\(tool.rawValue) still doesn't work."
        for command in commands {
            let result: ChildProcess.Result
            do {
                result = try await homebrew.run(command, tool.formula) { [weak self] output in
                    guard let phase = Phase(output: output) else { return }
                    Task { @MainActor in self?.show(phase, id: id) }
                }
            } catch {
                return error.localizedDescription
            }
            let status = await locator.refresh(tool)
            if case .available = status { return nil }
            if !result.succeeded {
                failure = Self.message(from: result)
                if command == .install { break }
            } else if case .broken(_, let reason) = status {
                failure = reason
            }
        }
        return failure
    }

    private func show(_ phase: Phase, id: Int) {
        if isInstalling, installID == id { state = .installing(phase) }
    }

    private static func message(from result: ChildProcess.Result) -> String {
        if result.ending == .timedOut { return "Homebrew took too long." }
        let summary = ToolOutput.summary(result.output)
        let errors = String(decoding: result.output, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("Error:") }
        let message = errors.last.map { $0.dropFirst("Error:".count).trimmingCharacters(in: .whitespaces) } ?? summary
        return message.isEmpty ? "Homebrew couldn't install it." : message
    }
}
