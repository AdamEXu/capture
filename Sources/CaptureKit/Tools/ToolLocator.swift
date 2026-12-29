import Foundation
import Synchronization

enum ToolStatus: Equatable, Sendable {
    case available(String)
    case broken(path: String, reason: String)
    case missing

    var path: String? {
        if case .available(let path) = self { path } else { nil }
    }
}

final class ToolLocator: Sendable {
    static let shared = ToolLocator()

    private struct Entry {
        var chosenPath: String?
        var status: ToolStatus?
        var search: Task<ToolStatus, Never>?
        var searchID = 0
    }

    private let prefixes: [String]
    private let shell: LoginShell
    private let entries = Mutex<[ExternalTool: Entry]>([:])

    init(prefixes: [String] = Homebrew.standardPrefixes, shell: LoginShell = .current) {
        self.prefixes = prefixes
        self.shell = shell
    }

    func cachedStatus(of tool: ExternalTool) -> ToolStatus? {
        entries.withLock { $0[tool]?.status }
    }

    @concurrent
    func status(of tool: ExternalTool) async -> ToolStatus {
        while true {
            let (search, id) = entries.withLock { entries in
                let entry = entries[tool, default: Entry()]
                let search = entry.search ?? startSearch(for: tool, in: &entries)
                return (search, entries[tool]?.searchID)
            }
            let status = await search.value
            let isCurrent = entries.withLock { entries in
                guard entries[tool]?.searchID == id else { return false }
                entries[tool]?.status = status
                return true
            }
            if isCurrent { return status }
        }
    }

    // Does not wait for a search that is only checking the last answer again.
    func knownStatus(of tool: ExternalTool) async -> ToolStatus {
        if let status = cachedStatus(of: tool) { return status }
        return await status(of: tool)
    }

    // A tool that was missing for a moment, as during an upgrade, is found again this way.
    func prepare(_ tool: ExternalTool) async {
        if await knownStatus(of: tool).path == nil { _ = await refresh(tool) }
    }

    // The last answer stays in the cache until the new one is known.
    func refresh(_ tool: ExternalTool) async -> ToolStatus {
        entries.withLock { _ = startSearch(for: tool, in: &$0) }
        return await status(of: tool)
    }

    func setChosenPath(_ path: String?, for tool: ExternalTool) {
        entries.withLock { entries in
            guard entries[tool]?.chosenPath != path else { return }
            entries[tool, default: Entry()].chosenPath = path
            entries[tool]?.status = nil
            _ = startSearch(for: tool, in: &entries)
        }
    }

    private func startSearch(for tool: ExternalTool, in entries: inout [ExternalTool: Entry]) -> Task<ToolStatus, Never> {
        var entry = entries[tool, default: Entry()]
        let chosen = entry.chosenPath
        let search = Task.detached(priority: .userInitiated) { [self] in await find(tool, chosen: chosen) }
        entry.search = search
        entry.searchID += 1
        entries[tool] = entry
        return search
    }

    private func find(_ tool: ExternalTool, chosen: String?) async -> ToolStatus {
        var tried: Set<String> = []
        var broken: ToolStatus?

        func firstWorking(_ paths: [String]) async -> String? {
            for path in paths where FileManager.default.isExecutableFile(atPath: path) {
                guard tried.insert(URL(fileURLWithPath: path).resolvingSymlinksInPath().path).inserted else { continue }
                do {
                    try await tool.check(executable: path)
                    return path
                } catch {
                    broken = broken ?? .broken(path: path, reason: error.localizedDescription)
                }
            }
            return nil
        }

        let name = tool.rawValue
        let known = [chosen].compactMap { $0 } + prefixes.flatMap { ["\($0)/bin/\(name)", "\($0)/opt/\(tool.formula)/bin/\(name)"] }
        if let path = await firstWorking(known) { return .available(path) }
        // Startup files can take seconds, so the shell is only asked when the usual places have nothing.
        if let path = await firstWorking(await shell.searchPath().map { "\($0)/\(name)" }) { return .available(path) }
        return broken ?? .missing
    }
}
