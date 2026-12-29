import Darwin
import Foundation

struct ChildProcess: Sendable {
    enum Ending: Equatable, Sendable {
        case exited(Int32)
        case signalled(Int32)
        case timedOut
    }

    struct Result: Sendable {
        let ending: Ending
        let output: Data

        var succeeded: Bool { ending == .exited(0) }
    }

    let executable: String
    var name: String?
    var arguments: [String] = []
    var environment = ChildProcess.environment
    var directory = NSHomeDirectory()
    var timeLimit: TimeInterval = 60
    var outputLimit = 64 * 1024
    var stopSignal = SIGTERM
    var stopGrace: TimeInterval = 0.5
    var quitSignal = SIGKILL
    var live = LiveProcesses.shared
    var onOutput: (@Sendable (Data) -> Void)?

    // Standard output and standard error share one stream, in the order they were written; past the limit only the end is kept.
    @concurrent
    func run() async throws -> Result {
        let running = RunningProcess(self)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { running.start($0) }
        } onCancel: {
            running.cancel()
        }
    }

    static let environment = environment(from: ProcessInfo.processInfo.environment)

    static func environment(from own: [String: String]) -> [String: String] {
        var environment = own.filter { key, _ in
            !key.hasPrefix("Malloc") && !key.hasPrefix("DYLD_") && key != "__CFBundleIdentifier" && key != "XPC_SERVICE_NAME"
        }
        let inherited = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        var path = inherited.split(separator: ":").map(String.init)
        for prefix in Homebrew.standardPrefixes where !path.contains("\(prefix)/bin") { path.append("\(prefix)/bin") }
        environment["PATH"] = path.joined(separator: ":")
        environment["TERM"] = environment["TERM"] ?? "dumb"
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"
        return environment
    }
}

private final class RunningProcess: @unchecked Sendable {
    private static let chunkSize = 64 * 1024

    private let process: ChildProcess
    private let queue = DispatchQueue(label: "capture.process", qos: .userInitiated)
    private var continuation: CheckedContinuation<ChildProcess.Result, any Error>?
    private var pid: pid_t = 0
    private var pipeEnd: Int32 = -1
    private var output = Data()
    private var reader: (any DispatchSourceRead)?
    private var exit: (any DispatchSourceProcess)?
    private var isCancelled = false
    private var isTimedOut = false
    private var isFinished = false

    init(_ process: ChildProcess) {
        self.process = process
    }

    func start(_ continuation: CheckedContinuation<ChildProcess.Result, any Error>) {
        queue.async { [self] in
            guard !isCancelled else { return continuation.resume(throwing: CancellationError()) }
            do {
                try spawn()
            } catch {
                return continuation.resume(throwing: error)
            }
            self.continuation = continuation
            watch()
        }
    }

    func cancel() {
        queue.async { [self] in
            isCancelled = true
            stop()
        }
    }

    private func watch() {
        let reader = DispatchSource.makeReadSource(fileDescriptor: pipeEnd, queue: queue)
        reader.setEventHandler { [self] in _ = read() }
        reader.setCancelHandler { [pipeEnd] in close(pipeEnd) }
        self.reader = reader
        reader.activate()

        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        exit.setEventHandler { [self] in finish() }
        self.exit = exit
        exit.activate()

        queue.asyncAfter(deadline: .now() + process.timeLimit) { [weak self] in
            guard let self, !isFinished, !isCancelled else { return }
            isTimedOut = true
            stop()
        }
    }

    private func stop() {
        guard pid > 0, !isFinished else { return }
        kill(-pid, process.stopSignal)
        if process.stopSignal == process.quitSignal { process.live.remove(pid) }
        queue.asyncAfter(deadline: .now() + process.stopGrace) { [weak self] in
            guard let self, !isFinished else { return }
            kill(-pid, SIGKILL)
        }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        // The group id can't be reused until its leader is reaped, so what is left of the group goes first.
        if isCancelled || isTimedOut { kill(-pid, SIGKILL) }
        process.live.remove(pid)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1, errno == EINTR {}
        // A background child can hold the pipe open and keep writing, so the end of the stream is not waited for.
        for _ in 0..<64 where !read() { break }
        reader?.cancel()
        exit?.cancel()
        reader = nil
        exit = nil

        let signal = status & 0x7f
        let ending: ChildProcess.Ending = if isTimedOut { .timedOut } else if signal != 0 { .signalled(signal) } else { .exited((status >> 8) & 0xff) }
        if isCancelled {
            continuation?.resume(throwing: CancellationError())
        } else {
            continuation?.resume(returning: .init(ending: ending, output: output.suffix(process.outputLimit)))
        }
        continuation = nil
    }

    private func read() -> Bool {
        guard let reader, !reader.isCancelled else { return false }
        var chunk = Data(count: Self.chunkSize)
        let count = chunk.withUnsafeMutableBytes { Darwin.read(pipeEnd, $0.baseAddress, $0.count) }
        if count < 0 { return errno == EINTR }
        guard count > 0 else {
            reader.cancel()
            return false
        }
        chunk.removeSubrange(count...)
        output.append(chunk)
        if output.count > process.outputLimit * 2 { output = Data(output.suffix(process.outputLimit)) }
        process.onOutput?(chunk)
        return true
    }

    private func spawn() throws {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { throw failure(errno) }
        defer { close(ends[1]) }
        for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
        _ = fcntl(ends[0], F_SETFL, O_NONBLOCK)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, ends[1], 1)
        posix_spawn_file_actions_adddup2(&actions, ends[1], 2)
        posix_spawn_file_actions_addchdir(&actions, process.directory)

        // A new session is also a new process group, and has no terminal that a password prompt could wait on.
        // Signals are reset because capture ignores some of them and children would inherit that.
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var signals = sigset_t()
        sigfillset(&signals)
        posix_spawnattr_setsigdefault(&attributes, &signals)
        sigemptyset(&signals)
        posix_spawnattr_setsigmask(&attributes, &signals)
        let flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT
        posix_spawnattr_setflags(&attributes, Int16(flags))

        var environment = process.environment
        environment["PWD"] = process.directory
        let arguments = ([process.name ?? process.executable] + process.arguments).map { strdup($0) } + [nil]
        let variables = environment.map { strdup("\($0)=\($1)") } + [nil]
        defer { (arguments + variables).forEach { free($0) } }

        var child: pid_t = 0
        let error = posix_spawn(&child, process.executable, &actions, &attributes, arguments, variables)
        guard error == 0 else {
            close(ends[0])
            throw failure(error)
        }
        pid = child
        process.live.add(child, signal: process.quitSignal)
        pipeEnd = ends[0]
    }

    private func failure(_ code: Int32) -> ToolError {
        let name = (process.executable as NSString).lastPathComponent
        return ToolError(message: "\(name) couldn't be started: \(String(cString: strerror(code)))")
    }
}
