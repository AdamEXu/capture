import CoreGraphics

enum SamplePreviewImage {
    static let pixelSize = CGSize(width: 584, height: 378)

    static func make(dark: Bool) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(pixelSize.width), height: Int(pixelSize.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.translateBy(x: 0, y: pixelSize.height)
        context.scaleBy(x: 1, y: -1)
        let palette = dark ? Palette.dark : Palette.light
        drawBackdrop(in: context, palette: palette)
        drawDocument(in: context, palette: palette)
        return context.makeImage()!
    }

    private static func drawBackdrop(in context: CGContext, palette: Palette) {
        let size = pixelSize
        fill(CGPath(rect: CGRect(origin: .zero, size: size), transform: nil), in: context, palette.sky,
             from: .zero, to: CGPoint(x: size.width, y: size.height))

        let far = CGMutablePath()
        far.move(to: CGPoint(x: 0, y: 236))
        far.addCurve(to: CGPoint(x: 584, y: 96), control1: CGPoint(x: 190, y: 90), control2: CGPoint(x: 360, y: 300))
        far.addLine(to: CGPoint(x: 584, y: 378))
        far.addLine(to: CGPoint(x: 0, y: 378))
        far.closeSubpath()
        fill(far, in: context, palette.far, from: CGPoint(x: 80, y: 120), to: CGPoint(x: 500, y: 378))

        let near = CGMutablePath()
        near.move(to: CGPoint(x: 130, y: 378))
        near.addCurve(to: CGPoint(x: 584, y: 182), control1: CGPoint(x: 270, y: 210), control2: CGPoint(x: 430, y: 390))
        near.addLine(to: CGPoint(x: 584, y: 378))
        near.closeSubpath()
        fill(near, in: context, palette.near, from: CGPoint(x: 240, y: 378), to: CGPoint(x: 584, y: 200))
    }

    private static func drawDocument(in context: CGContext, palette: Palette) {
        let page = CGRect(x: 116, y: 54, width: 352, height: 262)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
        fillBar(page, radius: 14, color: palette.page, in: context)
        context.restoreGState()

        for (index, color) in [Palette.close, Palette.minimize, Palette.zoom].enumerated() {
            context.setFillColor(color)
            context.fillEllipse(in: CGRect(x: page.minX + 14 + CGFloat(index) * 16, y: page.minY + 13, width: 10, height: 10))
        }

        let left = page.minX + 32
        fillBar(CGRect(x: left, y: page.minY + 50, width: 132, height: 14), radius: 7, color: palette.heading, in: context)
        var y = page.minY + 84
        for group in [[272, 248, 164], [260, 284, 212]] as [[CGFloat]] {
            for width in group {
                fillBar(CGRect(x: left, y: y, width: width, height: 8), radius: 4, color: palette.text, in: context)
                y += 20
            }
            y += 16
        }
    }

    private static func fillBar(_ rect: CGRect, radius: CGFloat, color: CGColor, in context: CGContext) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(color)
        context.fillPath()
    }

    private static func fill(_ path: CGPath, in context: CGContext, _ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    private struct Palette {
        let sky: [CGColor]
        let far: [CGColor]
        let near: [CGColor]
        let page: CGColor
        let heading: CGColor
        let text: CGColor

        static let close = color(0xFF5F57)
        static let minimize = color(0xFEBC2E)
        static let zoom = color(0x28C840)

        static let light = Palette(
            sky: [color(0xF3E3CC), color(0xE9C9B4)],
            far: [color(0xD9B7B4), color(0x9FA3CB)],
            near: [color(0x8C93C4), color(0xC9D3E6)],
            page: color(0xFFFFFF), heading: color(0x3A3A3C), text: color(0xD1D1D6)
        )
        static let dark = Palette(
            sky: [color(0x2B2748), color(0x171A33)],
            far: [color(0x3F3A6B), color(0x1B2347)],
            near: [color(0x141B3A), color(0x4A5C8C)],
            page: color(0x1E1E20), heading: color(0xD1D1D6), text: color(0x4A4A4E)
        )

        private static func color(_ hex: Int) -> CGColor {
            func component(_ shift: Int) -> CGFloat { CGFloat(hex >> shift & 0xFF) / 255 }
            return CGColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: 1)
        }
    }
}
