import Darwin
import Foundation

struct LoginShell: Sendable {
    static let current = LoginShell(path: userShell)
    private static let marker = "capture-command-output"

    let path: String

    func process(_ command: String, timeLimit: TimeInterval) -> ChildProcess {
        let command = "echo \(Self.marker);\(command)"
        let name = (path as NSString).lastPathComponent
        // csh takes -l only on its own, and bash reads its profile for -l but not for a leading dash.
        let isCShell = name == "csh" || name == "tcsh"
        return ChildProcess(
            executable: path, name: isCShell ? "-\(name)" : nil,
            arguments: (isCShell ? [] : ["-l"]) + ["-c", command], timeLimit: timeLimit
        )
    }

    // Startup files can print too, so only what follows the marker belongs to the command.
    static func commandOutput(in output: Data) -> Data {
        guard let range = output.range(of: Data("\(marker)\n".utf8)) else { return output }
        return Data(output[range.upperBound...])
    }

    func searchPath() async -> [String] {
        let process = process("/usr/bin/printenv PATH", timeLimit: 10)
        guard let result = try? await process.run(), result.succeeded else { return [] }
        let lines = String(decoding: Self.commandOutput(in: result.output), as: UTF8.self).split(separator: "\n")
        return lines.first?.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") } ?? []
    }

    private static var userShell: String {
        let shell = getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) }
        guard let shell, access(shell, X_OK) == 0 else { return "/bin/zsh" }
        return shell
    }
}
