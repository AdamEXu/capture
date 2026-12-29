import Foundation

struct ToolError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
}

enum ToolOutput {
    private static let headLines = 3
    private static let tailLines = 5
    private static let lineLength = 300

    // Programs put the reason either first, followed by usage text, or last, after progress, so both ends are kept.
    static func summary(_ output: Data) -> String {
        let text = String(decoding: output, as: UTF8.self)
            .replacing(#/\u{1B}\[[0-9;?]*[A-Za-z]/#, with: "")
        let lines = text.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces).prefix(lineLength) }
            .filter { !$0.isEmpty }
        guard lines.count > headLines + tailLines else { return lines.joined(separator: "\n") }
        return (lines.prefix(headLines) + ["…"] + lines.suffix(tailLines)).joined(separator: "\n")
    }
}
