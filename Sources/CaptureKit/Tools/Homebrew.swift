import Foundation

struct Homebrew: Equatable, Sendable {
    static let website = URL(string: "https://brew.sh")!
    static let standardPrefixes = ["/opt/homebrew", "/usr/local"]

    enum Command: String, Sendable {
        case install, upgrade, reinstall
    }

    let prefix: String

    private var executable: String { "\(prefix)/bin/brew" }

    static func find(in prefixes: [String] = standardPrefixes) -> Homebrew? {
        prefixes.map(Homebrew.init).first { FileManager.default.isExecutableFile(atPath: $0.executable) }
    }

    func isInstalled(_ formula: String) -> Bool {
        FileManager.default.fileExists(atPath: "\(prefix)/opt/\(formula)")
    }

    func run(_ command: Command, _ formula: String, onOutput: @escaping @Sendable (Data) -> Void) async throws -> ChildProcess.Result {
        var environment = ChildProcess.environment
        // The variable rather than --yes, which older versions of Homebrew reject.
        environment["HOMEBREW_NO_ASK"] = "1"
        environment["HOMEBREW_NO_COLOR"] = "1"
        environment["HOMEBREW_NO_EMOJI"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        environment["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        // Homebrew puts the previous version back when interrupted, which can take a moment.
        return try await ChildProcess(
            executable: executable, arguments: [command.rawValue, "--formula", formula], environment: environment,
            timeLimit: 30 * 60, stopSignal: SIGINT, stopGrace: 10, quitSignal: SIGINT, onOutput: onOutput
        ).run()
    }
}
