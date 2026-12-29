import CoreGraphics
import Foundation
import Synchronization

typealias CommandRun = @Sendable (_ command: String, _ image: CGImage, _ scale: CGFloat) async throws -> CommandRunner.Outcome

struct ExportSource: Sendable {
    let image: CGImage
    let scale: CGFloat
    let date: Date
    var app: Task<String?, Never>?
    let encodings = EncodingCache()
    let commands = CommandResults()

    func pixelSize(at scale: SavingScale) -> CGSize {
        let factor = scale.outputScale(from: self.scale) / self.scale
        guard factor < 1 else { return CGSize(width: image.width, height: image.height) }
        return CGSize(width: max((CGFloat(image.width) * factor).rounded(), 1), height: max((CGFloat(image.height) * factor).rounded(), 1))
    }

    // The image a command made is kept, so a retry of a later step does not run the command again.
    func changed(by command: String, reusing reuses: Bool, run: @escaping CommandRun) async throws -> ExportSource {
        let changed = try await commands.result(of: command, reusing: reuses) { [image, scale, date, app] in
            switch try await run(command, image, scale) {
            case .image(let image): ExportSource(image: image, scale: scale, date: date, app: app)
            case .noOutput: nil
            }
        }
        return changed ?? self
    }
}

actor EncodingCache {
    struct Key: Hashable {
        let type: ImageType
        let quality: Double?
        let scale: CGFloat
    }

    private var tasks: [Key: Task<Data, Error>] = [:]

    func data(for key: Key, encode: @escaping @Sendable () async throws -> Data) async throws -> Data {
        if let task = tasks[key] { return try await task.value }
        let task = Task.detached(priority: .userInitiated, operation: encode)
        tasks[key] = task
        do {
            return try await task.value
        } catch {
            tasks[key] = nil
            throw error
        }
    }
}

final class CommandResults: Sendable {
    // Nil stands for the original: a result that led back to its own source would keep the screenshot in memory.
    typealias Run = Task<ExportSource?, any Error>

    private struct State {
        var kept: [String: Run] = [:]
        var running: Set<Run> = []
    }

    private let state = Mutex(State())

    func result(
        of command: String, reusing reuses: Bool, run: @escaping @Sendable () async throws -> ExportSource?
    ) async throws -> ExportSource? {
        let task = state.withLock { state in
            if reuses, let kept = state.kept[command] { return kept }
            let task = Run.detached(priority: .userInitiated, operation: run)
            state.running.insert(task)
            if reuses { state.kept[command] = task }
            return task
        }
        let result = await task.result
        state.withLock { state in
            state.running.remove(task)
            if case .failure = result, state.kept[command] == task { state.kept[command] = nil }
        }
        return try result.get()
    }

    func stop() {
        state.withLock { $0.running }.forEach { $0.cancel() }
    }
}
