import AppKit

// Drawing a symbol for the first time takes half a millisecond and about 90 KB the system never gives back. So symbols
// are drawn in the background, and only the ones still wanted when their turn comes.
@MainActor
final class SymbolImages {
    nonisolated static let size = NSSize(width: 36, height: 34)
    private nonisolated static let scale: CGFloat = 2
    private static let batchSize = 16
    private static let limit = 800

    var onLoad: () -> Void = {}
    private var images: [String: NSImage] = [:]
    private var wanted: () -> [String] = { [] }
    private var isDrawing = false

    func image(for name: String) -> NSImage? { images[name] }

    func load(_ wanted: @escaping () -> [String]) {
        self.wanted = wanted
        guard !isDrawing, !nextBatch().isEmpty else { return }
        isDrawing = true
        Task {
            while case let batch = nextBatch(), !batch.isEmpty {
                let bitmaps = await Task.detached(priority: .userInitiated) {
                    batch.map { name in autoreleasepool { Self.draw(name) } }
                }.value
                if images.count > Self.limit { images = [:] }
                for (name, bitmap) in zip(batch, bitmaps) {
                    let image = bitmap.map { NSImage(cgImage: $0, size: Self.size) } ?? NSImage(size: Self.size)
                    image.isTemplate = true
                    images[name] = image
                }
                onLoad()
            }
            isDrawing = false
        }
    }

    private func nextBatch() -> [String] {
        Array(wanted().lazy.filter { self.images[$0] == nil }.prefix(Self.batchSize))
    }

    private nonisolated static func draw(_ name: String) -> CGImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        guard
            let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration),
            let context = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        let fit = min(1, size.width / symbol.size.width, size.height / symbol.size.height)
        let fitted = NSSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        symbol.draw(in: NSRect(
            x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
            width: fitted.width, height: fitted.height
        ))
        return context.makeImage()
    }
}
