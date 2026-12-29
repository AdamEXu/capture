import CoreText
import Foundation

actor SizeEstimator {
    // Encoding a whole screen for every step of a slider would lag, so a smaller sample is scaled up.
    private static let sampleSize = CGSize(width: 1600, height: 1000)

    private let encoder: ImageEncoder
    private var source: ExportSource?
    private var known: [EncodingCache.Key: Int] = [:]

    init(encoder: ImageEncoder = .shared) {
        self.encoder = encoder
    }

    // `screen` is in pixels, `screenScale` the backing scale that goes with it.
    func bytes(type: ImageType, quality: Double, scale: SavingScale, screen: CGSize, screenScale: CGFloat) async throws -> Int {
        let output = scale.outputScale(from: screenScale)
        let key = EncodingCache.Key(type: type, quality: type.isLossy ? quality : nil, scale: output)
        let sampleBytes: Int
        if let bytes = known[key] {
            sampleBytes = bytes
        } else {
            try Task.checkCancellation()
            // A fresh source each time, since the cache of a shared one would keep every encoding.
            let image = source?.image ?? Self.makeSample()
            let sample = ExportSource(image: image, scale: screenScale, date: .distantPast)
            source = sample
            sampleBytes = try await encoder.data(for: sample, type: type, quality: quality, scale: scale).count
            known[key] = sampleBytes
        }
        return Int(Double(sampleBytes) * (screen.width * screen.height) / (Self.sampleSize.width * Self.sampleSize.height))
    }

    static func label(for bytes: Int) -> String {
        "About \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)) for a full screen"
    }

    static func makeSample() -> CGImage {
        let size = sampleSize
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )!
        let colors = [
            CGColor(srgbRed: 0.95, green: 0.83, blue: 0.72, alpha: 1), CGColor(srgbRed: 0.35, green: 0.4, blue: 0.72, alpha: 1),
        ]
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])

        let page = CGRect(x: 140, y: 90, width: 1320, height: 820)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.addPath(CGPath(roundedRect: page, cornerWidth: 24, cornerHeight: 24, transform: nil))
        context.fillPath()

        let words = "screenshot window the quick folder of a document and settings value return image in line with example text for every page"
            .split(separator: " ")
        var next = 0
        for (index, y) in stride(from: page.maxY - 70, to: page.minY + 30, by: -34).enumerated() where index % 7 != 6 {
            let line = (0..<(9 + index * 5 % 7)).map { _ in
                next = (next * 31 + 17) % 1009
                return words[next % words.count]
            }.joined(separator: " ")
            let attributes = [
                kCTFontAttributeName: CTFontCreateUIFontForLanguage(.system, 24, nil)!,
                kCTForegroundColorAttributeName: CGColor(srgbRed: 0.1, green: 0.1 + Double(index % 3) * 0.15, blue: 0.15 + Double(index % 4) * 0.15, alpha: 1),
            ] as CFDictionary
            context.textPosition = CGPoint(x: page.minX + 50, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, line as CFString, attributes)!), context)
        }
        return context.makeImage()!
    }
}
