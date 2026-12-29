import CoreGraphics
import Foundation

enum CommandRunner {
    enum Outcome: Sendable {
        case image(CGImage)
        case noOutput
    }

    static let timeLimit: TimeInterval = 60

    @concurrent
    static func run(
        _ command: String, on image: CGImage, scale: CGFloat,
        timeLimit: TimeInterval = timeLimit, shell: LoginShell = .current
    ) async throws -> Outcome {
        guard !command.allSatisfy(\.isWhitespace) else { return .noOutput }
        return try await ScratchFolder.with { folder in
            let input = folder.appendingPathComponent("input.png"), output = folder.appendingPathComponent("output.png")
            if command.contains("{input}") {
                guard let data = ScratchPNG.encode(image, scale: scale) else {
                    throw ToolError(message: "The image couldn't be turned into a PNG file.")
                }
                try data.write(to: input)
            }
            let filled = command
                .replacingOccurrences(of: "{input}", with: input.path)
                .replacingOccurrences(of: "{output}", with: output.path)
            let result = try await shell.process(filled, timeLimit: timeLimit).run()
            if let failure = failure(of: result, timeLimit: timeLimit) { throw failure }
            guard FileManager.default.fileExists(atPath: output.path) else { return .noOutput }
            let data = (try? Data(contentsOf: output)) ?? Data()
            guard let changed = ScratchPNG.decode(data) else {
                throw ToolError(message: ScratchPNG.isOtherImage(data)
                    ? "The command wrote another type of image, but {output} has to be a PNG file."
                    : "The command didn't write an image that can be read.")
            }
            return .image(changed)
        }
    }

    private static func failure(of result: ChildProcess.Result, timeLimit: TimeInterval) -> ToolError? {
        let fallback: String
        switch result.ending {
        case .exited(0): return nil
        case .exited(let code): fallback = "The command failed with exit code \(code)."
        case .signalled(let signal): fallback = "The command was ended by signal \(signal)."
        case .timedOut: return ToolError(message: "The command took longer than \(Int(timeLimit.rounded(.up))) seconds.")
        }
        let output = ToolOutput.summary(LoginShell.commandOutput(in: result.output))
        return ToolError(message: output.isEmpty ? fallback : output)
    }
}
