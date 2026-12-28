import CoreGraphics
import Testing
@testable import CaptureKit

struct PreviewLayoutTests {
    struct Example: CustomTestStringConvertible, Sendable {
        let name: String
        let image: CGSize
        let corners: CornerActions
        let growth: PreviewLayout.Growth
        let panel: CGSize
        let imageOrigin: CGPoint
        let buttons: [PreviewCorner: CGPoint]

        var testDescription: String { name }
    }

    private static func only(_ set: PreviewCorner...) -> CornerActions {
        var corners = CornerActions(topLeft: nil, topRight: nil, bottomLeft: nil, bottomRight: nil)
        for corner in set { corners[corner] = .copy }
        return corners
    }

    private static func example(
        _ name: String, _ width: CGFloat, _ height: CGFloat, _ corners: CornerActions, _ growth: PreviewLayout.Growth,
        panel: (CGFloat, CGFloat), image: (CGFloat, CGFloat), _ buttons: [PreviewCorner: (CGFloat, CGFloat)]
    ) -> Example {
        Example(
            name: name, image: CGSize(width: width, height: height), corners: corners, growth: growth,
            panel: CGSize(width: panel.0, height: panel.1), imageOrigin: CGPoint(x: image.0, y: image.1),
            buttons: buttons.mapValues { CGPoint(x: $0.0, y: $0.1) }
        )
    }

    static let examples = [
        example("landscape", 216, 140, CornerActions(), .none, panel: (224, 148), image: (4, 4),
                [.topLeft: (10, 10), .bottomLeft: (10, 110), .bottomRight: (186, 110)]),
        example("wide strip", 216, 44, CornerActions(), .vertical, panel: (224, 116), image: (4, 36),
                [.topLeft: (4, 4), .bottomLeft: (4, 84), .bottomRight: (192, 84)]),
        example("wide strip, one button", 216, 44, only(.bottomRight), .none, panel: (224, 52), image: (4, 4),
                [.bottomRight: (186, 12)]),
        example("tall strip", 44, 140, CornerActions(), .horizontal, panel: (116, 148), image: (36, 4),
                [.topLeft: (4, 4), .bottomLeft: (4, 116), .bottomRight: (84, 116)]),
        example("tiny", 48, 32, CornerActions(), .vertical, panel: (72, 104), image: (12, 36),
                [.topLeft: (4, 4), .bottomLeft: (4, 72), .bottomRight: (40, 72)]),
        example("smallest, one button", 24, 24, only(.topLeft), .vertical, panel: (36, 64), image: (6, 36),
                [.topLeft: (4, 4)]),
        example("small square, one button", 60, 60, only(.topLeft), .none, panel: (68, 68), image: (4, 4),
                [.topLeft: (20, 20)]),
        example("small square, diagonal pair", 60, 60, only(.topLeft, .bottomRight), .vertical, panel: (68, 132), image: (4, 36),
                [.topLeft: (4, 4), .bottomRight: (36, 100)]),
        example("short, top pair", 100, 50, only(.topLeft, .topRight), .none, panel: (108, 58), image: (4, 4),
                [.topLeft: (10, 15), .topRight: (70, 15)]),
        example("narrow, top pair", 60, 100, only(.topLeft, .topRight), .horizontal, panel: (132, 108), image: (36, 4),
                [.topLeft: (4, 4), .topRight: (100, 4)]),
        example("thin, one button", 200, 30, only(.bottomRight), .vertical, panel: (208, 70), image: (4, 4),
                [.bottomRight: (176, 38)]),
        example("no buttons", 24, 24, only(), .none, panel: (32, 32), image: (4, 4), [:]),
    ]

    @Test(arguments: examples)
    func hovered(example: Example) {
        let layout = PreviewLayout.hovered(image: example.image, corners: example.corners)
        #expect(layout.growth == example.growth)
        #expect(layout.panelFrame == CGRect(origin: .zero, size: example.panel))
        #expect(layout.imageFrame == CGRect(origin: example.imageOrigin, size: example.image))
        #expect(Dictionary(uniqueKeysWithValues: layout.buttons.map { ($0.corner, $0.frame.origin) }) == example.buttons)
        #expect(layout.buttons.allSatisfy { $0.frame.size == CGSize(width: 28, height: 28) })
        #expect(layout.buttons.allSatisfy { $0.onBand == (example.growth != .none) })
        #expect(layout.buttons.allSatisfy { $0.action == example.corners[$0.corner] })
    }

    @Test func thresholds() {
        func growth(_ width: CGFloat, _ height: CGFloat, _ corners: CornerActions) -> PreviewLayout.Growth {
            PreviewLayout.hovered(image: CGSize(width: width, height: height), corners: corners).growth
        }
        #expect(growth(40, 40, Self.only(.topLeft)) == .none)
        #expect(growth(39, 100, Self.only(.topLeft)) == .horizontal)
        #expect(growth(100, 39, Self.only(.topLeft)) == .vertical)
        #expect(growth(76, 40, Self.only(.topLeft, .topRight)) == .none)
        #expect(growth(75, 40, Self.only(.topLeft, .topRight)) == .vertical)
        #expect(growth(40, 76, Self.only(.topLeft, .bottomLeft)) == .none)
        #expect(growth(40, 76, Self.only(.topLeft, .bottomRight)) == .none)
        #expect(growth(76, 75, CornerActions()) == .vertical)
        #expect(growth(75, 76, CornerActions()) == .horizontal)
        #expect(growth(76, 76, CornerActions()) == .none)
    }

    @Test func thumbnailSizes() {
        #expect(PreviewLayout.thumbnailSize(pixelWidth: 3024, pixelHeight: 1964, scale: 2) == CGSize(width: 216, height: 140))
        #expect(PreviewLayout.thumbnailSize(pixelWidth: 600, pixelHeight: 120, scale: 1) == CGSize(width: 216, height: 43))
        #expect(PreviewLayout.thumbnailSize(pixelWidth: 120, pixelHeight: 600, scale: 1) == CGSize(width: 28, height: 140))
        #expect(PreviewLayout.thumbnailSize(pixelWidth: 360, pixelHeight: 180, scale: 2) == CGSize(width: 180, height: 90))
        #expect(PreviewLayout.thumbnailSize(pixelWidth: 10, pixelHeight: 10, scale: 1) == CGSize(width: 24, height: 24))
    }

    @Test(arguments: [PreviewMetrics.standard, PreviewMetrics(scale: 1.35)])
    func invariants(metrics: PreviewMetrics) {
        let sides: [CGFloat] = [24, 31, 39, 40, 53, 54, 75, 76, 102, 103, 140, 216]
        let choices: [PreviewAction?] = [nil, .save, .copy, .discard]
        var failures: [String] = []
        for index in 0..<256 {
            let corners = CornerActions(
                topLeft: choices[index & 3], topRight: choices[index >> 2 & 3],
                bottomLeft: choices[index >> 4 & 3], bottomRight: choices[index >> 6 & 3]
            )
            for width in sides {
                for height in sides {
                    let image = CGSize(width: width, height: height)
                    let problems = violations(image: image, corners: corners, metrics: metrics)
                    failures += problems.map { "\($0) at \(width)x\(height), corners \(index)" }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }

    private func violations(image: CGSize, corners: CornerActions, metrics: PreviewMetrics) -> [String] {
        let rest = PreviewLayout.resting(image: image, metrics: metrics)
        let layout = PreviewLayout.hovered(image: image, corners: corners, metrics: metrics)
        var problems: [String] = []
        if layout.buttons.count != corners.assigned.count { problems.append("missing button") }
        if layout.imageFrame.size != image { problems.append("image resized") }
        if !layout.panelFrame.contains(layout.imageFrame) { problems.append("image outside panel") }
        if layout.panelFrame.width < rest.panelFrame.width || layout.panelFrame.height < rest.panelFrame.height {
            problems.append("smaller than rest")
        }
        for (index, button) in layout.buttons.enumerated() {
            if button.onBand {
                if !layout.panelFrame.contains(button.frame) { problems.append("button outside panel") }
                if layout.imageFrame.intersects(button.frame) { problems.append("band button over image") }
            } else if !layout.imageFrame.contains(button.frame) {
                problems.append("button outside image")
            }
            for other in layout.buttons.dropFirst(index + 1) where other.frame.intersects(button.frame) {
                problems.append("overlapping buttons")
            }
        }
        return problems
    }

    @Test func alignedMovesEverythingTogether() {
        let layout = PreviewLayout.hovered(image: CGSize(width: 216, height: 44), corners: CornerActions())
        let aligned = layout.aligned(bottomRightIn: CGSize(width: 300, height: 200))
        #expect(aligned.panelFrame == CGRect(x: 76, y: 84, width: 224, height: 116))
        #expect(aligned.imageFrame == CGRect(x: 80, y: 120, width: 216, height: 44))
        #expect(aligned.buttons.map(\.frame) == layout.buttons.map { $0.frame.offsetBy(dx: 76, dy: 84) })
        #expect(aligned.growth == layout.growth)
    }

    @Test func imageSlidesOnlyForBottomAndRightBands() {
        func slide(_ image: CGSize, _ corners: CornerActions) -> CGVector {
            let host = PreviewLayout.hovered(image: image, corners: corners).panelFrame.size
            let rest = PreviewLayout.resting(image: image).aligned(bottomRightIn: host).imageFrame
            let hovered = PreviewLayout.hovered(image: image, corners: corners).imageFrame
            return CGVector(dx: hovered.minX - rest.minX, dy: hovered.minY - rest.minY)
        }
        #expect(slide(CGSize(width: 216, height: 44), CornerActions()) == CGVector(dx: 0, dy: -32))
        #expect(slide(CGSize(width: 216, height: 30), Self.only(.topLeft)) == .zero)
        #expect(slide(CGSize(width: 44, height: 140), CornerActions()) == CGVector(dx: -32, dy: 0))
        #expect(slide(CGSize(width: 30, height: 140), Self.only(.topLeft)) == .zero)
    }

    @Test func metrics() {
        let standard = PreviewMetrics.standard
        #expect([standard.band, standard.singleClearance, standard.pairClearance] == [36, 40, 76])
        #expect([1, 2].map(standard.minimumBandSpan) == [36, 72])

        let scaled = PreviewMetrics(scale: 1.35)
        #expect([scaled.frame, scaled.button, scaled.inset, scaled.bandPadding, scaled.gap] == [5.5, 38, 8, 5.5, 11])
        #expect([scaled.outerRadius, scaled.imageRadius, scaled.iconScale] == [16, 11, 1.35])
    }
}
