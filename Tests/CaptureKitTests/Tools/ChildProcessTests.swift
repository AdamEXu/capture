import Foundation
import Synchronization
import Testing
@testable import CaptureKit

struct ChildProcessTests {
    private func sh(_ command: String) -> ChildProcess {
        ChildProcess(executable: "/bin/sh", arguments: ["-c", command])
    }

    @Test func returnsOutputInOrderAndTheExitCode() async throws {
        let result = try await sh("echo one; echo two >&2; echo three; exit 7").run()
        #expect(result.ending == .exited(7))
        #expect(String(decoding: result.output, as: UTF8.self) == "one\ntwo\nthree\n")
    }

    @Test func largeOutputNeitherBlocksNorGrows() async throws {
        let result = try await sh("head -c 20000000 /dev/zero; echo end").run()
        #expect(result.succeeded)
        #expect(result.output.count == 64 * 1024)
        #expect(result.output.suffix(4) == Data("end\n".utf8))
    }

    @Test func timeLimitKillsTheWholeGroup() async throws {
        let fixture = try ToolFixture()
        var process = sh("trap '' TERM; sleep 60 & echo $! > pid; wait; sleep 60")
        process.directory = fixture.folder.path
        process.timeLimit = 0.3
        process.stopGrace = 0.2
        let start = ContinuousClock.now
        let result = try await process.run()
        #expect(result.ending == .timedOut)
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(!fixture.text("pid").isEmpty)
        #expect(await eventually { !isRunning(fixture.text("pid")) })
    }

    @Test func cancellingKillsTheWholeGroupAndLeavesNoZombie() async throws {
        let fixture = try ToolFixture()
        var process = sh("echo $$ > leader; sleep 60 & echo $! > pid; wait")
        process.directory = fixture.folder.path
        let task = Task { [process] in try await process.run() }
        #expect(await eventually { !fixture.text("pid").isEmpty })
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!isRunning(fixture.text("leader")))
        #expect(await eventually { !isRunning(fixture.text("pid")) })
    }

    @Test func alreadyCancelledNeverStarts() async throws {
        let fixture = try ToolFixture()
        var process = sh("touch started")
        process.directory = fixture.folder.path
        let task = Task { [process] in
            while !Task.isCancelled { await Task.yield() }
            return try await process.run()
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!fixture.exists("started"))
    }

    @Test func aBackgroundChildHoldingThePipeDoesNotDelayTheResult() async throws {
        let start = ContinuousClock.now
        let result = try await sh("sleep 5 & echo done").run()
        #expect(result.succeeded)
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func reportsSignalsAndMissingPrograms() async throws {
        #expect(try await sh("kill -9 $$").run().ending == .signalled(SIGKILL))
        await #expect(throws: ToolError(message: "nothing couldn't be started: No such file or directory")) {
            try await ChildProcess(executable: "/nowhere/nothing").run()
        }
    }

    @Test func ignoredSignalsAreNotInherited() async throws {
        let previous = signal(SIGUSR1, SIG_IGN)
        defer { signal(SIGUSR1, previous) }
        #expect(try await sh("kill -USR1 $$; echo survived").run().ending == .signalled(SIGUSR1))
    }

    @Test func leaksNoDescriptors() async throws {
        let result = try await sh("ls /dev/fd | wc -l").run()
        #expect(Int(String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))! <= 5)
    }

    @Test func manyAtOnce() async throws {
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<60 {
                group.addTask {
                    let result = try await sh("echo \(index)").run()
                    return result.succeeded && result.output == Data("\(index)\n".utf8)
                }
            }
            for try await isRight in group { #expect(isRight) }
        }
    }

    @Test func environmentIsFitForCommandLineTools() {
        let environment = ChildProcess.environment(from: [
            "MallocSpaceEfficient": "1", "DYLD_INSERT_LIBRARIES": "x", "HOME": "/Users/someone", "PATH": "/usr/bin:/bin",
        ])
        #expect(environment == [
            "HOME": "/Users/someone", "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin", "TERM": "dumb", "LANG": "en_US.UTF-8",
        ])
    }

    @Test func longOutputIsSummarisedFromBothEnds() {
        let lines = (1...50).map { "\u{1B}[31mline \($0)\u{1B}[0m" }.joined(separator: "\n")
        #expect(ToolOutput.summary(Data(lines.utf8)) == "line 1\nline 2\nline 3\n…\nline 46\nline 47\nline 48\nline 49\nline 50")
        #expect(ToolOutput.summary(Data("  one\r\n\n two ".utf8)) == "one\ntwo")
    }

    @Test func quittingEndsWhatIsStillRunning() async throws {
        let fixture = try ToolFixture(), live = LiveProcesses()
        func start(_ name: String, _ body: String, quitSignal: Int32) -> Task<ChildProcess.Result, any Error> {
            var process = ChildProcess(executable: "/bin/sh", arguments: ["-c", "\(body); echo $$ > '\(fixture.path(name))'; while :; do sleep 0.05; done"])
            process.quitSignal = quitSignal
            process.live = live
            return Task { [process] in try await process.run() }
        }
        let command = start("command", "trap '' TERM", quitSignal: SIGKILL)
        let brew = start("brew", "trap 'exit 130' INT", quitSignal: SIGINT)
        #expect(await eventually { !fixture.text("command").isEmpty && !fixture.text("brew").isEmpty })
        live.end()
        #expect(try await command.value.ending == .signalled(SIGKILL))
        #expect(try await brew.value.ending == .exited(130))
        #expect(!isRunning(fixture.text("command")) && !isRunning(fixture.text("brew")))
    }
}
