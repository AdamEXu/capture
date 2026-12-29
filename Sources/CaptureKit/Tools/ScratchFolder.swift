import Foundation

enum ScratchFolder {
    private static let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-")

    private static let prefix = "capture-"
    private static let fallbackParent = "/private/tmp"

    static let parents = [NSTemporaryDirectory(), fallbackParent].map { URL(fileURLWithPath: $0, isDirectory: true) }

    static func isScratch(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
    }

    // Paths from here go into shell commands unquoted.
    static func with<T>(in parent: String = NSTemporaryDirectory(), _ body: (URL) async throws -> T) async throws -> T {
        let isSafe = parent.hasPrefix("/") && parent.unicodeScalars.allSatisfy(safe.contains)
        let folder = URL(fileURLWithPath: isSafe ? parent : fallbackParent, isDirectory: true)
            .appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await body(folder)
    }
}
