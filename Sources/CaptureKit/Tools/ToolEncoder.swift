import Foundation

struct ToolEncoder: Sendable {
    static let shared = ToolEncoder(locator: .shared)

    let locator: ToolLocator

    @concurrent
    func encode(png: Data, with tool: ExternalTool, quality: Double) async throws -> Data {
        guard let path = await locator.knownStatus(of: tool).path else {
            throw ToolError(message: "\(tool.rawValue) isn't working on this Mac.")
        }
        do {
            return try await tool.encode(png: png, quality: quality, executable: path)
        } catch let error as ToolError {
            // The tool may have been removed or broken since it was found, so the next save looks again.
            _ = await locator.refresh(tool)
            throw error
        }
    }
}
