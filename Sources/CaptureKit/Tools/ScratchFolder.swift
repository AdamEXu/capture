import Foundation

enum ScratchFolder {
    private static let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-")

    // Paths from here go into shell commands unquoted.
    static func with<T>(in parent: String = NSTemporaryDirectory(), _ body: (URL) async throws -> T) async throws -> T {
        let isSafe = parent.hasPrefix("/") && parent.unicodeScalars.allSatisfy(safe.contains)
        let folder = URL(fileURLWithPath: isSafe ? parent : "/private/tmp", isDirectory: true)
            .appendingPathComponent("capture-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await body(folder)
    }
}
