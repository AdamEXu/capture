import Foundation
import ImageIO
import Testing
@testable import CaptureKit

struct ToolLocatorTests {
    private let fixture: ToolFixture

    init() throws { fixture = try ToolFixture() }

    private func locator(shell: LoginShell? = nil) throws -> ToolLocator {
        ToolLocator(prefixes: [fixture.path("brew")], shell: try shell ?? fixture.shell())
    }

    @Test func missingUntilInstalled() async throws {
        let locator = try locator()
        #expect(locator.cachedStatus(of: .cwebp) == nil)
        #expect(await locator.status(of: .cwebp) == .missing)
        let path = try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        #expect(await locator.status(of: .cwebp) == .missing)
        #expect(await locator.refresh(.cwebp) == .available(path))
        #expect(locator.cachedStatus(of: .cwebp) == .available(path))
    }

    @Test func theAnswerIsCachedAndShared() async throws {
        try fixture.script("brew/bin/cwebp", "echo x >> '\(fixture.path("runs"))'\n\(ToolFixture.workingWebP)")
        let locator = try locator()
        await withTaskGroup { group in
            for _ in 0..<8 { group.addTask { _ = await locator.status(of: .cwebp) } }
        }
        #expect(fixture.text("runs") == "x\n")
    }

    @Test func aToolThatDoesNotRunIsBroken() async throws {
        let path = try fixture.script("brew/bin/cwebp", "echo 'Library not loaded' >&2; exit 134")
        #expect(try await locator().status(of: .cwebp) == .broken(path: path, reason: "Library not loaded"))
    }

    @Test func aProgramThatIsNotTheToolIsBroken() async throws {
        let path = try fixture.script("brew/bin/cwebp", "exit 0")
        #expect(try await locator().status(of: .cwebp) == .broken(path: path, reason: "cwebp couldn't convert the image."))
    }

    @Test func fallsBackToTheShellPathPastStartupOutput() async throws {
        try fixture.script("brew/bin/cwebp", "exit 1")
        let path = try fixture.script("elsewhere/cwebp", ToolFixture.workingWebP)
        let shell = try fixture.shell(startup: "echo /not/a:/path; sleep 1", path: "relative:\(fixture.path("elsewhere")):/usr/bin")
        #expect(try await locator(shell: shell).status(of: .cwebp) == .available(path))
    }

    @Test func aFormulaThatIsNotLinkedIsFound() async throws {
        let path = try fixture.script("brew/opt/webp/bin/cwebp", ToolFixture.workingWebP)
        #expect(try await locator().status(of: .cwebp) == .available(path))
    }

    @Test func theChosenPathWinsAndCanBeCleared() async throws {
        let usual = try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        let chosen = try fixture.script("my tools/webp converter", ToolFixture.workingWebP)
        let locator = try locator()
        #expect(await locator.status(of: .cwebp) == .available(usual))
        locator.setChosenPath(chosen, for: .cwebp)
        #expect(await locator.status(of: .cwebp) == .available(chosen))
        locator.setChosenPath(nil, for: .cwebp)
        #expect(await locator.status(of: .cwebp) == .available(usual))
    }

    @Test func aFailedEncodeLooksForTheToolAgain() async throws {
        let path = try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        let locator = try locator(), encoder = ToolEncoder(locator: locator)
        #expect(try await encoder.encode(png: Data(), with: .cwebp, quality: 1) == Data("RIFF0000WEBP".utf8))
        try FileManager.default.removeItem(atPath: path)
        await #expect(throws: ToolError.self) { try await encoder.encode(png: Data(), with: .cwebp, quality: 1) }
        #expect(locator.cachedStatus(of: .cwebp) == .missing)
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/cwebp")))
    func realWebP() async throws {
        let png = try #require(ScratchPNG.encode(SamplePreviewImage.make(dark: false), scale: 2))
        let encoder = ToolEncoder(locator: ToolLocator())
        let small = try await encoder.encode(png: png, with: .cwebp, quality: 0.1)
        let large = try await encoder.encode(png: png, with: .cwebp, quality: 1)
        #expect(small.count < large.count)
        #expect(ScratchPNG.decode(large)?.width == 584)

        let wide = try #require(ScratchPNG.encode(ToolFixture.image(), scale: 2))
        let converted = try await encoder.encode(png: wide, with: .cwebp, quality: 0.8)
        #expect(ScratchPNG.decode(converted)?.colorSpace?.name == CGColorSpace.displayP3)
    }

    // Holds whether the installed cjxl works or not, since a Homebrew upgrade can change that at any time.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/cjxl")))
    func realJPEGXL() async throws {
        let locator = ToolLocator()
        switch await locator.status(of: .cjxl) {
        case .available:
            let png = try #require(ScratchPNG.encode(ToolFixture.image(), scale: 2))
            let data = try await ToolEncoder(locator: locator).encode(png: png, with: .cjxl, quality: 0.8)
            #expect(ScratchPNG.decode(data)?.width == 20)
        case .broken(let path, let reason):
            #expect(path == "/opt/homebrew/bin/cjxl")
            #expect(reason.contains("Library not loaded"))
        case .missing:
            Issue.record("cjxl is installed but was not found")
        }
    }
}
