import Foundation
import ImageIO

struct EncodingFailure: LocalizedError {
    let type: ImageType

    var errorDescription: String? { "The image couldn't be turned into \(type.titleWithArticle) file." }
}

// It must not need the main thread, which may be waiting for a drag file.
typealias ExternalEncoder = @Sendable (_ png: Data, _ quality: Double) async throws -> Data

struct ImageEncoder: Sendable {
    static let shared = ImageEncoder(locator: .shared)

    // Gives nil for as long as the tool for a type does not work.
    var external: @Sendable (ImageType) async -> ExternalEncoder? = { _ in nil }

    func usableType(for saving: SavingSettings) async -> ImageType {
        for type in [saving.type, saving.fallbackType] where await canWrite(type) { return type }
        return .png
    }

    func data(for source: ExportSource, type: ImageType, quality: Double, scale: SavingScale) async throws -> Data {
        let output = scale.outputScale(from: source.scale)
        let key = EncodingCache.Key(type: type, quality: type.isLossy ? quality : nil, scale: output)
        return try await source.encodings.data(for: key) {
            guard type.isExternal else {
                guard let image = Self.resized(source.image, to: source.pixelSize(at: scale)),
                      let data = Self.encode(image, type: type, quality: quality, scale: output)
                else { throw EncodingFailure(type: type) }
                return data
            }
            guard let encoder = await external(type) else { throw EncodingFailure(type: type) }
            let png = try await data(for: source, type: .png, quality: quality, scale: scale)
            return try await encoder(png, quality)
        }
    }

    // A tool can stop working between two saves, and the type before it is still written then.
    func encode(_ source: ExportSource, _ saving: SavingSettings) async throws -> (type: ImageType, data: Data) {
        let type = await usableType(for: saving)
        do {
            return (type, try await data(for: source, type: type, quality: saving.quality, scale: saving.scale))
        } catch {
            let fallback = await usableType(for: saving)
            guard fallback != type else { throw error }
            return (fallback, try await data(for: source, type: fallback, quality: saving.quality, scale: saving.scale))
        }
    }

    private func canWrite(_ type: ImageType) async -> Bool {
        type.isExternal ? await external(type) != nil : type.isWrittenBySystem
    }

    private static func resized(_ image: CGImage, to size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height)
        guard width != image.width || height != image.height else { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    // DPI records the backing scale so Retina captures open at their on-screen size.
    private static func encode(_ image: CGImage, type: ImageType, quality: Double, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        let dpi = 72 * scale
        var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if type.isLossy { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

extension ImageEncoder {
    init(locator: ToolLocator) {
        let encoder = ToolEncoder(locator: locator)
        external = { type in
            guard let tool = type.tool, await locator.knownStatus(of: tool).path != nil else { return nil }
            return { try await encoder.encode(png: $0, with: tool, quality: $1) }
        }
    }
}

enum TemporaryFiles {
    private static let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("capture", isDirectory: true)

    static func makeDirectory() throws -> URL {
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // Receivers can read a dropped file after the drag session ends, so only stale files are removed.
    // Scratch folders only stay behind when capture ends in the middle of a command.
    static func purge(olderThan age: TimeInterval, scratchIn parents: [URL] = ScratchFolder.parents) {
        DispatchQueue.global(qos: .utility).async {
            let manager = FileManager.default
            func entries(of folder: URL) -> [URL] {
                (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            }
            let cutoff = Date(timeIntervalSinceNow: -age)
            for entry in entries(of: root) + parents.flatMap(entries).filter(ScratchFolder.isScratch) {
                let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if modified < cutoff { try? manager.removeItem(at: entry) }
            }
        }
    }
}
