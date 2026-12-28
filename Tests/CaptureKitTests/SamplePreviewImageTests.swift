import Testing
@testable import CaptureKit

struct SamplePreviewImageTests {
    @Test(arguments: [(false, ButtonTone.light), (true, .dark)])
    func matchesTheAppearanceItIsDrawnFor(dark: Bool, tone: ButtonTone) {
        let image = SamplePreviewImage.make(dark: dark)
        #expect(image.width == 584)
        #expect(image.height == 378)
        #expect(ImageBrightness.tone(for: image) == tone)
    }
}
