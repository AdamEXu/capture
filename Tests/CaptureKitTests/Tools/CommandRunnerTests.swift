import CoreGraphics
import Foundation
import Testing
@testable import CaptureKit

struct CommandRunnerTests {
    private func run(_ command: String, timeLimit: TimeInterval = 60, shell: LoginShell = .current) async throws -> CGImage? {
        switch try await CommandRunner.run(command, on: ToolFixture.image(), scale: 2, timeLimit: timeLimit, shell: shell) {
        case .image(let image): image
        case .noOutput: nil
        }
    }

    private func message(_ command: String, timeLimit: TimeInterval = 60, shell: LoginShell = .current) async -> String? {
        do {
            _ = try await run(command, timeLimit: timeLimit, shell: shell)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @Test func returnsTheChangedImage() async throws {
        let image = try #require(try await run("/usr/bin/sips -z 5 10 {input} --out {output}"))
        #expect(image.width == 10)
        #expect(image.height == 5)
        #expect(image.colorSpace?.name == CGColorSpace.displayP3)
    }

    @Test func inputRecordsTheScale() async throws {
        let fixture = try ToolFixture()
        _ = try await run("/usr/bin/sips -g dpiWidth {input} > '\(fixture.path("dpi"))'")
        #expect(fixture.text("dpi").contains("dpiWidth: 144"))
    }

    @Test(arguments: ["true", "", "   ", "cat {input} > /dev/null"])
    func writingNothingIsNotAFailure(command: String) async throws {
        #expect(try await run(command) == nil)
    }

    @Test func failureReportsWhatTheCommandPrinted() async throws {
        #expect(await message("echo 'bad option' >&2; cp {input} {output}; exit 3") == "bad option")
        #expect(await message("exit 3") == "The command failed with exit code 3.")
        #expect(await message("no-such-program {input}")?.contains("command not found") == true)
    }

    @Test(arguments: ["echo nonsense > {output}", "touch {output}", "mkdir {output}", "head -c 60 {input} > {output}"])
    func unreadableOutputIsAFailure(command: String) async {
        #expect(await message(command) == "The command didn't write an image that can be read.")
    }

    @Test func hangingCommandsAreStopped() async {
        #expect(await message("sleep 60", timeLimit: 0.5) == "The command took longer than 1 seconds.")
    }

    @Test func startupOutputIsLeftOutOfTheError() async throws {
        let fixture = try ToolFixture()
        let shell = try fixture.shell(startup: "echo Welcome back")
        #expect(await message("echo oops; exit 1", shell: shell) == "oops")
        #expect(await message("exit 1", shell: shell) == "The command failed with exit code 1.")
    }

    @Test(arguments: ["/bin/zsh", "/bin/bash", "/bin/sh", "/bin/dash", "/bin/tcsh", "/bin/csh"])
    func worksInEveryShell(path: String) async throws {
        let shell = LoginShell(path: path)
        #expect(try await run("cp {input} {output}", shell: shell)?.width == 20)
        #expect(await message("echo oops;exit 4", shell: shell) == "oops")
        #expect(await shell.searchPath().contains("/usr/bin"))
    }

    @Test func temporaryFilesAreRemovedHoweverItEnds() async throws {
        let fixture = try ToolFixture()
        let log = fixture.path("log")
        _ = try? await run("echo {input} >> '\(log)'; cp {input} {output}")
        _ = try? await run("echo {input} >> '\(log)'; exit 1")
        _ = try? await run("echo {input} >> '\(log)'; sleep 60", timeLimit: 1)
        let task = Task { try await run("echo {input} >> '\(log)'; sleep 60") }
        #expect(await eventually { fixture.text("log").split(separator: "\n").count == 4 })
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let paths = fixture.text("log").split(separator: "\n").map(String.init)
        #expect(paths.count == 4)
        for path in paths {
            #expect(path.wholeMatch(of: #/[A-Za-z0-9/._-]+/#) != nil)
            #expect(!FileManager.default.fileExists(atPath: (path as NSString).deletingLastPathComponent))
        }
    }

    @Test func foldersThatWouldNeedQuotingAreAvoided() async throws {
        let fixture = try ToolFixture()
        try await ScratchFolder.with(in: fixture.folder.path) { folder in
            #expect(folder.path.hasPrefix("/private/tmp/capture-"))
        }
    }

    @Test(arguments: [0.3, 0.5, 0.95, 0.9999])
    func anImageCutShortIsAFailure(part: Double) async throws {
        let png = try #require(ScratchPNG.encode(SamplePreviewImage.make(dark: false), scale: 2))
        #expect(ScratchPNG.decode(png) != nil)
        #expect(ScratchPNG.decode(png.prefix(Int(Double(png.count) * part))) == nil)
    }

    @Test func aDamagedImageIsAFailure() throws {
        var png = try #require(ScratchPNG.encode(SamplePreviewImage.make(dark: false), scale: 2))
        let middle = png.count / 2
        png.replaceSubrange(middle..<(middle + 64), with: Data(count: 64))
        #expect(ScratchPNG.decode(png) == nil)
    }

    @Test func anotherTypeOfImageIsNamedAsTheProblem() async {
        #expect(await message("/usr/bin/sips -s format jpeg {input} --out {output}")
            == "The command wrote another type of image, but {output} has to be a PNG file.")
    }

    @Test func foldersLeftBehindArePurged() async throws {
        let fixture = try ToolFixture()
        let stale = fixture.path("capture-\(UUID().uuidString)"), fresh = fixture.path("capture-\(UUID().uuidString)"), other = fixture.path("capture-notes")
        for path in [stale, fresh, other] { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
        for path in [stale, other] { try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -700)], ofItemAtPath: path) }
        TemporaryFiles.purge(olderThan: 600, scratchIn: [fixture.folder])
        #expect(await eventually { !FileManager.default.fileExists(atPath: stale) })
        #expect(FileManager.default.fileExists(atPath: fresh) && FileManager.default.fileExists(atPath: other))
    }
}
