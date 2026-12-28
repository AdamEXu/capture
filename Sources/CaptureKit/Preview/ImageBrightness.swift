import CoreGraphics

enum ButtonTone: Sendable { case light, dark }

enum ImageBrightness {
    private static let sampleSide: CGFloat = 64

    static func tone(for image: CGImage) -> ButtonTone {
        mean(of: image) > 0.5 ? .light : .dark
    }

    // Weighted by alpha so the transparent corners of a window capture do not darken the result.
    static func mean(of image: CGImage) -> Double {
        let fit = min(sampleSide / CGFloat(max(image.width, image.height)), 1)
        let width = max(Int((CGFloat(image.width) * fit).rounded()), 1)
        let height = max(Int((CGFloat(image.height) * fit).rounded()), 1)
        // Converting a full Display P3 screenshot to sRGB costs about 50 ms, so it is shrunk in its own color space first.
        let small = image.colorSpace.flatMap { draw(image, width: width, height: height, space: $0)?.makeImage() } ?? image
        guard let context = draw(small, width: width, height: height, space: CGColorSpace(name: CGColorSpace.sRGB)!),
              let data = context.data else { return 0 }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var red = 0, green = 0, blue = 0, alpha = 0
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            red += Int(bytes[offset])
            green += Int(bytes[offset + 1])
            blue += Int(bytes[offset + 2])
            alpha += Int(bytes[offset + 3])
        }
        guard alpha > 0 else { return 0 }
        return (0.2126 * Double(red) + 0.7152 * Double(green) + 0.0722 * Double(blue)) / Double(alpha)
    }

    private static func draw(_ image: CGImage, width: Int, height: Int, space: CGColorSpace) -> CGContext? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }
}
