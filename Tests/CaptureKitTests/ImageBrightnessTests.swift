import CoreGraphics
import Testing
@testable import CaptureKit

struct ImageBrightnessTests {
    private func image(width: Int = 200, height: Int = 120, space: CFString = CGColorSpace.sRGB, draw: (CGContext) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: space)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        draw(context)
        return context.makeImage()!
    }

    private func solid(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, width: Int = 200, height: Int = 120, space: CFString = CGColorSpace.sRGB) -> CGImage {
        image(width: width, height: height, space: space) { context in
            context.setFillColor(CGColor(colorSpace: CGColorSpace(name: space)!, components: [red, green, blue, 1])!)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func isClose(_ value: Double, _ expected: Double, tolerance: Double = 0.01) -> Bool {
        abs(value - expected) <= tolerance
    }

    @Test func solidColors() {
        #expect(isClose(ImageBrightness.mean(of: solid(1, 1, 1)), 1))
        #expect(isClose(ImageBrightness.mean(of: solid(0, 0, 0)), 0))
        #expect(isClose(ImageBrightness.mean(of: solid(1, 0, 0)), 0.2126))
        #expect(isClose(ImageBrightness.mean(of: solid(0, 1, 0)), 0.7152))
        #expect(isClose(ImageBrightness.mean(of: solid(0, 0, 1)), 0.0722))
    }

    @Test func toneThreshold() {
        #expect(ImageBrightness.tone(for: solid(128 / 255, 128 / 255, 128 / 255)) == .light)
        #expect(ImageBrightness.tone(for: solid(127 / 255, 127 / 255, 127 / 255)) == .dark)
    }

    @Test func splitImageAverages() {
        let split = image(width: 3024, height: 1964) { context in
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 3024, height: 1964))
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1512, height: 1964))
        }
        #expect(isClose(ImageBrightness.mean(of: split), 0.5, tolerance: 0.02))
    }

    @Test func fineDetailIsAveragedNotSampled() {
        let stripes = image(width: 3000, height: 600) { context in
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 600))
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            for y in stride(from: 0, to: 600, by: 4) { context.fill(CGRect(x: 0, y: y, width: 3000, height: 1)) }
        }
        #expect(isClose(ImageBrightness.mean(of: stripes), 0.75, tolerance: 0.03))
    }

    @Test func displayP3IsConvertedToSRGB() {
        #expect(isClose(ImageBrightness.mean(of: solid(1, 1, 1, space: CGColorSpace.displayP3)), 1))
        #expect(isClose(ImageBrightness.mean(of: solid(0.5, 0.5, 0.5, space: CGColorSpace.displayP3)), 0.5))
        #expect(isClose(ImageBrightness.mean(of: solid(1, 0, 0, space: CGColorSpace.displayP3)), 0.2126))
    }

    @Test func transparentPixelsDoNotDarken() {
        let window = image { context in
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 50, y: 0, width: 100, height: 120))
        }
        #expect(isClose(ImageBrightness.mean(of: window), 1))
        #expect(ImageBrightness.mean(of: image { _ in }) == 0)
    }

    @Test func extremeSizes() {
        #expect(isClose(ImageBrightness.mean(of: solid(1, 1, 1, width: 1, height: 1)), 1))
        #expect(isClose(ImageBrightness.mean(of: solid(1, 1, 1, width: 4000, height: 2)), 1))
    }
}
