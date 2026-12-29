import Foundation
import Testing
@testable import CaptureKit

@MainActor
struct ToolInstallerTests {
    private let fixture: ToolFixture
    private let locator: ToolLocator
    private let installer: ToolInstaller

    init() throws {
        fixture = try ToolFixture()
        let prefixes = [fixture.path("brew")]
        locator = ToolLocator(prefixes: prefixes, shell: try fixture.shell())
        installer = ToolInstaller(tool: .cwebp, locator: locator, prefixes: prefixes)
    }

    private func brew(_ body: String) throws {
        try fixture.script("working", ToolFixture.workingWebP)
        try fixture.script("brew/bin/brew", """
        cd '\(fixture.folder.path)'
        echo "$HOMEBREW_NO_ASK $@" >> log
        \(body)
        """)
    }

    private func installBroken() throws {
        try fixture.script("brew/opt/webp/bin/cwebp", "exit 134")
        try fixture.script("brew/bin/cwebp", "exit 134")
    }

    private func finished() async -> Bool {
        await eventually { !installer.isInstalling }
    }

    @Test func withoutHomebrewThereIsNothingToInstallWith() async {
        #expect(installer.state == .unknown)
        await installer.check()
        #expect(installer.state == .needed(.homebrew))
        installer.install()
        #expect(installer.state == .needed(.homebrew))
    }

    @Test func choosingACopyMakesItReady() async throws {
        await installer.choose(try fixture.script("mine", ToolFixture.workingWebP))
        #expect(installer.state == .ready)
    }

    @Test func installsAndReportsProgress() async throws {
        try brew("""
        echo '==> Fetching downloads for: webp'; sleep 0.2
        echo '==> Pouring webp--1.6.0.bottle.tar.gz'; sleep 0.2
        cp working brew/bin/cwebp
        """)
        await installer.check()
        #expect(installer.state == .needed(.install))
        var states: [ToolInstaller.State] = []
        let observation = installer.observe { states.append($0) }
        installer.install()
        installer.install()
        #expect(await finished())
        observation.cancel()
        #expect(states == [.installing(.preparing), .installing(.downloading), .installing(.installing), .ready])
        #expect(fixture.text("log") == "1 install --formula webp\n")
        #expect(locator.cachedStatus(of: .cwebp)?.path == fixture.path("brew/bin/cwebp"))
    }

    @Test func repairsByUpgrading() async throws {
        try installBroken()
        try brew("cp working brew/bin/cwebp")
        await installer.check()
        #expect(installer.state == .needed(.repair))
        installer.install()
        #expect(await finished())
        #expect(installer.state == .ready)
        #expect(fixture.text("log") == "1 upgrade --formula webp\n")
    }

    @Test func reinstallsWhenUpgradingDoesNotHelp() async throws {
        try installBroken()
        try brew("[ $1 = reinstall ] && cp working brew/bin/cwebp\nexit 0")
        installer.install()
        #expect(await finished())
        #expect(installer.state == .ready)
        #expect(fixture.text("log") == "1 upgrade --formula webp\n1 reinstall --formula webp\n")
    }

    @Test func aFailedInstallShowsHomebrewsErrorAndCanBeRetried() async throws {
        try brew("echo '==> Fetching'; echo 'Error: No internet' >&2; exit 1")
        installer.install()
        #expect(await finished())
        #expect(installer.state == .failed("No internet"))
        #expect(fixture.text("log") == "1 install --formula webp\n")
        try brew("cp working brew/bin/cwebp")
        installer.install()
        #expect(await finished())
        #expect(installer.state == .ready)
    }

    @Test func cancellingStopsHomebrewAndANewInstallWaitsForIt() async throws {
        try brew("""
        trap 'sleep 0.3; echo stopped >> log; exit 130' INT
        echo $$ > pid
        while :; do sleep 0.05; done
        """)
        await installer.check()
        installer.install()
        #expect(await eventually { !fixture.text("pid").isEmpty })
        installer.cancel()
        #expect(installer.state == .needed(.install))
        try FileManager.default.removeItem(atPath: fixture.path("brew/bin/brew"))
        try brew("cp working brew/bin/cwebp")
        installer.install()
        #expect(await finished())
        #expect(installer.state == .ready)
        #expect(!isRunning(fixture.text("pid")))
        #expect(fixture.text("log") == "1 install --formula webp\nstopped\n1 install --formula webp\n")
    }

    @Test func aToolFixedAfterAFailedInstallIsNoticed() async throws {
        try brew("echo 'Error: No internet' >&2; exit 1")
        installer.install()
        #expect(await finished())
        await installer.check(refreshing: true)
        #expect(installer.state == .failed("No internet") && installer.isMissing)
        try fixture.script("brew/bin/cwebp", ToolFixture.workingWebP)
        await installer.check(refreshing: true)
        #expect(installer.state == .ready)
    }
}
