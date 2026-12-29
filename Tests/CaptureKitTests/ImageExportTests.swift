import AppKit
import ImageIO
import Testing
@testable import CaptureKit

@MainActor
final class ImageExportTests {
    private actor Calls {
        var types: [String] = []
        func add(_ name: String) { types.append(name) }
    }

    private struct ToolFailure: LocalizedError { var errorDescription: String? { "The tool broke" } }

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("capture.tests.\(UUID().uuidString)", isDirectory: true)
    private let pasteboard = NSPasteboard(name: NSPasteboard.Name("capture.tests.\(UUID().uuidString)"))
    private let screen: NSScreen

    init() throws {
        _ = NSApplication.shared
        screen = try #require(NSScreen.screens.first)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private func makeCapture(width: Int = 400, height: Int = 300, scale: CGFloat = 2, app: String? = "Notes") throws -> Capture {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        context.setFillColor(try #require(CGColor(colorSpace: space, components: [1, 0, 0, 1])))
        context.fill(CGRect(x: 100, y: 100, width: width - 100, height: height - 100))
        context.setFillColor(try #require(CGColor(colorSpace: space, components: [0, 0, 0, 0.5])))
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        return Capture(image: try #require(context.makeImage()), scale: scale, screen: screen, date: Date(timeIntervalSince1970: 0), app: Task.detached { app })
    }

    private func settings(_ type: ImageType = .png, name: String = "shot", scale: SavingScale = .retina) -> SavingSettings {
        var saving = SavingSettings()
        saving.location = folder
        saving.choose(type)
        saving.name = NameTemplate(name)
        saving.scale = scale
        return saving
    }

    private func export(_ exports: ExportSet, _ capture: Capture, _ saving: SavingSettings, encoder: ImageEncoder = ImageEncoder()) async -> ExportFailure? {
        let exporter = ImageExport.exporter(to: pasteboard, encoder: encoder, onFailure: {})
        return await withCheckedContinuation { continuation in
            exporter(ExportRequest(exports: exports, saving: saving), capture) { continuation.resume(returning: $0) }
        }
    }

    private var files: [String] {
        (FileManager.default.subpaths(atPath: folder.path) ?? []).sorted()
    }

    private func read(_ name: String) throws -> (image: CGImage, properties: [CFString: Any]) {
        let data = try Data(contentsOf: folder.appendingPathComponent(name))
        return try read(data)
    }

    private func read(_ data: Data) throws -> (image: CGImage, properties: [CFString: Any]) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        return (try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)), properties)
    }

    private func color(_ image: CGImage, x: Int, y: Int) throws -> [CGFloat] {
        let color = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y))
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
    }

    @Test(arguments: ImageType.builtIn)
    func systemTypesKeepTheProfileAndResolution(type: ImageType) async throws {
        #expect(await export(.save, try makeCapture(), settings(type)) == nil)
        #expect(files == ["shot.\(type.fileExtension)"])
        let (image, properties) = try read(files[0])
        #expect(image.width == 400 && image.height == 300)
        #expect(properties[kCGImagePropertyDPIWidth] as? Double == 144)
        #expect(properties[kCGImagePropertyProfileName] as? String == "Display P3")
        let corner = try color(image, x: 20, y: 280), clear = try color(image, x: 20, y: 20)
        if type == .jpeg {
            #expect(clear.allSatisfy { $0 > 0.97 })
            #expect(corner[..<3].allSatisfy { abs($0 - 0.5) < 0.05 } && corner[3] == 1)
        } else {
            #expect(clear[3] < 0.03 && abs(corner[3] - 0.5) < 0.05)
        }
    }

    @Test func allSystemTypesAreOffered() {
        #expect(ImageType.builtIn == [.png, .jpeg, .heic, .avif])
    }

    @Test func standardScaleHalvesARetinaCapture() async throws {
        #expect(await export([.save, .copy], try makeCapture(width: 401), settings(name: "{size}", scale: .standard)) == nil)
        #expect(files == ["201x150.png"])
        let copied = try #require(pasteboard.data(forType: .png))
        for (image, properties) in [try read(files[0]), try read(copied)] {
            #expect(image.width == 201 && image.height == 150)
            #expect(properties[kCGImagePropertyDPIWidth] as? Double == 72)
            #expect(properties[kCGImagePropertyProfileName] as? String == "Display P3")
        }
        let plain = try makeCapture(scale: 1)
        #expect(plain.source.pixelSize(at: .standard) == CGSize(width: 400, height: 300))
    }

    @Test func lowerQualityMakesSmallerFiles() async throws {
        let source = ExportSource(image: SizeEstimator.makeSample(), scale: 2, date: Date())
        for type in ImageType.builtIn where type.isLossy {
            let low = try await ImageEncoder().data(for: source, type: type, quality: 0.2, scale: .retina)
            let high = try await ImageEncoder().data(for: source, type: type, quality: 0.9, scale: .retina)
            #expect(low.count < high.count)
        }
    }

    @Test func copyIsAlwaysAPNG() async throws {
        #expect(await export([.save, .copy], try makeCapture(), settings(.jpeg)) == nil)
        let jpeg = NSPasteboard.PasteboardType("public.jpeg")
        #expect(pasteboard.data(forType: .png) != nil && pasteboard.data(forType: jpeg) == nil)
        #expect(files == ["shot.jpg"])
    }

    @Test func anEncodingIsMadeOnce() async throws {
        let cache = EncodingCache(), calls = Calls()
        let key = EncodingCache.Key(type: .png, quality: nil, scale: 2)
        let encode: @Sendable () async throws -> Data = {
            await calls.add("encode")
            try await Task.sleep(for: .milliseconds(20))
            return Data([1])
        }
        async let first = cache.data(for: key, encode: encode)
        async let second = cache.data(for: key, encode: encode)
        #expect(try await [first, second, cache.data(for: key, encode: encode)] == Array(repeating: Data([1]), count: 3))
        #expect(await calls.types.count == 1)
    }

    @Test func aFailedEncodingIsTriedAgain() async throws {
        let cache = EncodingCache()
        let key = EncodingCache.Key(type: .webp, quality: 1, scale: 2)
        await #expect(throws: ToolFailure.self) { try await cache.data(for: key) { throw ToolFailure() } }
        #expect(try await cache.data(for: key) { Data([2]) } == Data([2]))
    }

    @Test func copyThenSaveAndDragShareOneEncoding() async throws {
        let calls = Calls()
        let encoder = ImageEncoder(external: { type in
            { png, quality in
                await calls.add("\(type) \(quality)")
                return png + Data([0])
            }
        })
        let capture = try makeCapture(), saving = settings(.webp)
        #expect(await export([.save, .copy], capture, saving, encoder: encoder) == nil)
        let written = try Data(contentsOf: folder.appendingPathComponent("shot.webp"))
        #expect(written == pasteboard.data(forType: .png).map { $0 + Data([0]) })
        let file = try #require(ImageExport.prepareDragFile(capture, saving, encoder: encoder).wait())
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        #expect(file.url.lastPathComponent == "shot.webp" && file.data == written)
        #expect(await calls.types == ["webp 0.75"])
    }

    @Test func aTypeWithoutItsToolKeepsTheOneBefore() async throws {
        var saving = settings(.jpeg)
        saving.choose(.webp)
        saving.choose(.jpegXL)
        #expect(saving.fallbackType == .jpeg)
        #expect(await export(.save, try makeCapture(), saving) == nil)
        #expect(files == ["shot.jpg"])
    }

    @Test func aBrokenToolFailsTheSaveButNotTheCopy() async throws {
        let encoder = ImageEncoder(external: { _ in { _, _ in throw ToolFailure() } })
        #expect(await export([.save, .copy], try makeCapture(), settings(.webp), encoder: encoder) == ExportFailure(save: "The tool broke"))
        #expect(files.isEmpty && pasteboard.data(forType: .png) != nil)
    }

    @Test func anOlderCopyDoesNotReplaceANewerOne() async throws {
        let exporter = ImageExport.exporter(to: pasteboard, encoder: ImageEncoder(), onFailure: {})
        let slow = Capture(image: SizeEstimator.makeSample(), scale: 2, screen: screen, date: Date())
        let quick = try makeCapture(width: 120, height: 120)
        await withCheckedContinuation { continuation in
            var left = 2
            for capture in [slow, quick] {
                exporter(ExportRequest(exports: .copy, saving: SavingSettings()), capture) { _ in
                    left -= 1
                    if left == 0 { continuation.resume() }
                }
            }
        }
        #expect(try read(try #require(pasteboard.data(forType: .png))).image.width == 120)
    }

    @Test func filesNeverReplaceEachOther() async throws {
        for _ in 1...3 { #expect(await export(.save, try makeCapture(), settings()) == nil) }
        #expect(files == ["shot (2).png", "shot (3).png", "shot.png"])
    }

    @Test func simultaneousSavesAllLand() async throws {
        let captures = try (1...6).map { _ in try makeCapture() }, saving = settings()
        let exporter = ImageExport.exporter(to: pasteboard, encoder: ImageEncoder(), onFailure: {})
        await withCheckedContinuation { continuation in
            var left = captures.count
            for capture in captures {
                exporter(ExportRequest(exports: .save, saving: saving), capture) { failure in
                    #expect(failure == nil)
                    left -= 1
                    if left == 0 { continuation.resume() }
                }
            }
        }
        #expect(files.count == 6)
    }

    @Test func slashesMakeFolders() async throws {
        #expect(await export(.save, try makeCapture(app: "A/B"), settings(name: "{app}/x/shot")) == nil)
        #expect(files == ["A-B", "A-B/x", "A-B/x/shot.png"])
    }

    @Test func theCounterContinuesFromTheHighestNumberInItsFolder() async throws {
        let saving = settings(name: "{app}/{counter} {size}")
        #expect(await export(.save, try makeCapture(), saving) == nil)
        for name in ["004 400x300.jpg", "009 1x1.png", "20260101 400x300.png"] {
            try Data().write(to: folder.appendingPathComponent("Notes/\(name)"))
        }
        #expect(await export(.save, try makeCapture(), saving) == nil)
        #expect(await export(.save, try makeCapture(app: "Mail"), saving) == nil)
        #expect(files.filter { $0.hasSuffix("400x300.png") } == [
            "Mail/001 400x300.png", "Notes/001 400x300.png", "Notes/005 400x300.png", "Notes/20260101 400x300.png",
        ])
    }

    @Test func aCounterInAFolderNameMakesANewFolder() async throws {
        for _ in 1...2 { #expect(await export(.save, try makeCapture(), settings(name: "Set {counter}/shot")) == nil) }
        #expect(files == ["Set 001", "Set 001/shot.png", "Set 002", "Set 002/shot.png"])
    }

    @Test func aMissingFolderIsMadeAndABlockedOneGivesTheSystemsReason() async throws {
        var saving = settings()
        saving.location = folder.appendingPathComponent("new/deep")
        #expect(await export(.save, try makeCapture(), saving) == nil)
        #expect(files.last == "new/deep/shot.png")
        saving.location = folder.appendingPathComponent("new/deep/shot.png")
        let failure = await export(.save, try makeCapture(), saving)
        #expect(failure?.save?.isEmpty == false && failure?.copy == nil)
    }

    @Test func aLinkedFolderWorks() async throws {
        let real = folder.appendingPathComponent("real"), link = folder.appendingPathComponent("link")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        var saving = settings()
        saving.location = link
        #expect(await export(.save, try makeCapture(), saving) == nil)
        #expect(files.contains("real/shot.png"))
    }

    @Test func aDraggedFileHasTheDefaultNameAndType() async throws {
        let file = try #require(ImageExport.prepareDragFile(try makeCapture(), settings(.heic, name: "{app}/{app} {size}", scale: .standard)).wait())
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        #expect(file.url.lastPathComponent == "Notes 200x150.heic" && files.isEmpty)
        let item = file.pasteboardItem
        #expect(item.string(forType: .fileURL) == file.url.absoluteString)
        #expect(item.data(forType: NSPasteboard.PasteboardType("public.heic")) == file.data)
    }

    @Test func estimatesFollowTheSettings() async throws {
        let estimator = SizeEstimator(encoder: ImageEncoder())
        let screen = CGSize(width: 3456, height: 2234)
        func bytes(_ type: ImageType, _ quality: Double, _ scale: SavingScale = .retina) async throws -> Int {
            try await estimator.bytes(type: type, quality: quality, scale: scale, screen: screen, screenScale: 2)
        }
        let low = try await bytes(.jpeg, 0.3), high = try await bytes(.jpeg, 0.9), half = try await bytes(.jpeg, 0.9, .standard)
        #expect(low < high && half < high)
        #expect(try await bytes(.jpeg, 0.3) == low)
        #expect(SizeEstimator.label(for: 1_200_000) == "About 1.2 MB for a full screen")
    }

    @Test func theAppIsTheOneInTheMiddleOfTheSelection() {
        func window(_ app: String, _ frame: CGRect) -> PickableWindow { PickableWindow(id: 1, frame: frame, app: app) }
        let windows = [
            window("Notes", CGRect(x: 0, y: 0, width: 100, height: 100)), window("Safari", CGRect(x: 50, y: 0, width: 500, height: 500)),
        ]
        #expect(PickableWindow.app(under: CGRect(x: 0, y: 0, width: 60, height: 60), in: windows) == "Notes")
        #expect(PickableWindow.app(under: CGRect(x: 50, y: 50, width: 300, height: 300), in: windows) == "Safari")
        #expect(PickableWindow.app(under: CGRect(x: 0, y: 90, width: 20, height: 300), in: windows) == "Notes")
        #expect(PickableWindow.app(under: CGRect(x: 900, y: 900, width: 20, height: 30), in: windows) == nil)
        let display = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        #expect(PickableWindow.app(filling: display, frontmost: "Safari", in: windows) == "Safari")
        #expect(PickableWindow.app(filling: display, frontmost: "Mail", in: windows) == "Notes")
        #expect(PickableWindow.app(filling: display.offsetBy(dx: 2000, dy: 0), frontmost: "Safari", in: windows) == nil)
    }
}
