import AppKit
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
        #expect(ToolFixture.decode(large)?.width == 584)

        let wide = try #require(ScratchPNG.encode(ToolFixture.image(), scale: 2))
        let converted = try await encoder.encode(png: wide, with: .cwebp, quality: 0.8)
        #expect(ToolFixture.decode(converted)?.colorSpace?.name == CGColorSpace.displayP3)
    }

    // Holds whether the installed cjxl works or not, since a Homebrew upgrade can change that at any time.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/cjxl")))
    func realJPEGXL() async throws {
        let locator = ToolLocator()
        switch await locator.status(of: .cjxl) {
        case .available:
            let png = try #require(ScratchPNG.encode(ToolFixture.image(), scale: 2))
            let data = try await ToolEncoder(locator: locator).encode(png: png, with: .cjxl, quality: 0.8)
            #expect(ToolFixture.decode(data)?.width == 20)
        case .broken(let path, let reason):
            #expect(path == "/opt/homebrew/bin/cjxl")
            #expect(reason.contains("Library not loaded"))
        case .missing:
            Issue.record("cjxl is installed but was not found")
        }
    }

    @Test func savesFallBackAsSoonAsTheToolStopsWorking() async throws {
        let path = try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        let locator = try locator()
        let encoder = ImageEncoder(locator: locator)
        var saving = SavingSettings()
        saving.choose(.jpeg)
        saving.choose(.webp)
        let working = try await encoder.encode(ExportSource(image: ToolFixture.image(), scale: 2, date: Date()), saving)
        #expect(working.type == .webp && working.data == Data("RIFF0000WEBP".utf8))
        try FileManager.default.removeItem(atPath: path)
        #expect(try await encoder.encode(ExportSource(image: ToolFixture.image(), scale: 2, date: Date()), saving).type == .jpeg)
        #expect(await encoder.usableType(for: saving) == .jpeg)
        try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        #expect(await encoder.usableType(for: saving) == .jpeg)
        await locator.prepare(.cwebp)
        #expect(await encoder.usableType(for: saving) == .webp)
    }

    @Test func savesDoNotWaitForAToolToBeLookedForAgain() async throws {
        let locator = try locator(shell: try fixture.shell(startup: "[ -e '\(fixture.path("slow"))' ] && { touch '\(fixture.path("asked"))'; sleep 2; }"))
        #expect(await locator.status(of: .cwebp) == .missing)
        try fixture.script("slow", "")
        let search = Task { await locator.prepare(.cwebp) }
        #expect(await eventually { fixture.exists("asked") })
        let start = ContinuousClock.now
        #expect(await locator.knownStatus(of: .cwebp) == .missing)
        #expect(ContinuousClock.now - start < .seconds(1))
        await search.value
    }

    @MainActor
    @Test func aDragCanWaitForAToolOnTheMainThread() throws {
        try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        var saving = SavingSettings()
        saving.choose(.webp)
        let capture = Capture(image: ToolFixture.image(), scale: 2, screen: try #require(NSScreen.screens.first), date: Date())
        let pending = ImageExport.prepareDragFile(capture, saving, encoder: ImageEncoder(locator: try locator()))
        let file = try #require(pending.wait(atMost: 10))
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        #expect(file.type == .webp && file.url.pathExtension == "webp")
    }

    @MainActor
    @Test func pathsFromTheSettingsAreUsedAndRemembered() async throws {
        let suite = NSTemporaryDirectory() + "capture.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(atPath: suite + ".plist")
        }
        let chosen = try fixture.script("my tools/cwebp", ToolFixture.workingWebP)
        let store = SettingsStore(defaults: defaults), locator = try locator()
        let observation = locator.follow(store)
        defer { observation.cancel() }
        store.update { $0.toolPaths[.cwebp] = chosen }
        #expect(await locator.status(of: .cwebp) == .available(chosen))

        let reopened = SettingsStore(defaults: defaults), next = try self.locator()
        #expect(reopened.settings.toolPaths == [.cwebp: chosen])
        next.follow(reopened).cancel()
        #expect(await next.status(of: .cwebp) == .available(chosen))
        store.update { $0.toolPaths = [:] }
        #expect(await locator.status(of: .cwebp) == .missing)
    }

    @Test func theInstalledToolWritesWebP() async throws {
        let locator = ToolLocator()
        guard await locator.status(of: .cwebp).path != nil else { return }
        var saving = SavingSettings()
        saving.choose(.webp)
        saving.scale = .standard
        let source = ExportSource(image: ToolFixture.image(width: 80, height: 60), scale: 2, date: Date())
        let (type, data) = try await ImageEncoder(locator: locator).encode(source, saving)
        let image = try #require(ToolFixture.decode(data))
        #expect(type == .webp && image.width == 40 && image.height == 30)
        #expect(image.colorSpace?.name == CGColorSpace.displayP3)
    }
}
