import Foundation
import ImageIO

struct EncodingFailure: LocalizedError {
    let type: ImageType

    var errorDescription: String? { "The image couldn't be turned into \(type.titleWithArticle) file." }
}

// It must not need the main thread, which may be waiting for a drag file.
typealias ExternalEncoder = @Sendable (_ png: Data, _ quality: Double) async throws -> Data

struct ExportSource: Sendable {
    let image: CGImage
    let scale: CGFloat
    let date: Date
    var app: Task<String?, Never>?
    let encodings = EncodingCache()

    func pixelSize(at scale: SavingScale) -> CGSize {
        let factor = scale.outputScale(from: self.scale) / self.scale
        guard factor < 1 else { return CGSize(width: image.width, height: image.height) }
        return CGSize(width: max((CGFloat(image.width) * factor).rounded(), 1), height: max((CGFloat(image.height) * factor).rounded(), 1))
    }
}

actor EncodingCache {
    struct Key: Hashable {
        let type: ImageType
        let quality: Double?
        let scale: CGFloat
    }

    private var tasks: [Key: Task<Data, Error>] = [:]

    func data(for key: Key, encode: @escaping @Sendable () async throws -> Data) async throws -> Data {
        if let task = tasks[key] { return try await task.value }
        let task = Task.detached(priority: .userInitiated, operation: encode)
        tasks[key] = task
        do {
            return try await task.value
        } catch {
            tasks[key] = nil
            throw error
        }
    }
}

struct ImageEncoder: Sendable {
    static let shared = ImageEncoder()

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

enum TemporaryFiles {
    private static let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("capture", isDirectory: true)

    static func makeDirectory() throws -> URL {
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // Receivers can read a dropped file after the drag session ends, so only stale files are removed.
    static func purge(olderThan age: TimeInterval) {
        DispatchQueue.global(qos: .utility).async {
            let manager = FileManager.default
            guard let entries = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
            let cutoff = Date(timeIntervalSinceNow: -age)
            for entry in entries {
                let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if modified < cutoff { try? manager.removeItem(at: entry) }
            }
        }
    }
}
