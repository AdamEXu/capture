import AppKit
import ImageIO
import UniformTypeIdentifiers
import os

enum ImageFormat {
    case png

    var fileExtension: String {
        switch self {
        case .png: "png"
        }
    }

    var type: UTType {
        switch self {
        case .png: .png
        }
    }
}

typealias Exporter = @MainActor (_ exports: ExportSet, _ capture: Capture, _ onFinish: @escaping @MainActor (_ failed: ExportSet) -> Void) -> Void

enum ImageExport {
    static let format = ImageFormat.png
    private static let queue = DispatchQueue(label: "capture.export", qos: .userInitiated)

    static let perform: Exporter = { exports, capture, onFinish in
        guard !exports.isEmpty else { return onFinish([]) }
        let image = capture.image, scale = capture.scale
        let name = fileName(for: capture.date)
        queue.async {
            let data = encode(image, scale: scale)
            let saved = !exports.contains(.save) || data.map { save($0, name: name) } == true
            DispatchQueue.main.async {
                let copied = !exports.contains(.copy) || data.map(copy) == true
                var failed: ExportSet = []
                if !saved { failed.insert(.save) }
                if !copied { failed.insert(.copy) }
                if !failed.isEmpty { NSSound.beep() }
                onFinish(failed)
            }
        }
    }

    private static func copy(_ data: Data) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setData(data, forType: NSPasteboard.PasteboardType(format.type.identifier))
    }

    private static func save(_ data: Data, name: String) -> Bool {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let url = uniqueURL(in: desktop, name: name)
        do {
            try data.write(to: url, options: .withoutOverwriting)
            return true
        } catch {
            Logger.capture.error("Saving \(url.path) failed: \(error.localizedDescription)")
            return false
        }
    }

    static func prepareDragFile(_ capture: Capture) -> PendingFile {
        let pending = PendingFile()
        let image = capture.image, scale = capture.scale
        let name = fileName(for: capture.date)
        pending.group.enter()
        queue.async {
            defer { pending.group.leave() }
            guard let data = encode(image, scale: scale) else { return }
            let directory = dragDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let url = directory.appendingPathComponent(name).appendingPathExtension(format.fileExtension)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try data.write(to: url)
                pending.value = (url, data)
            } catch {
                Logger.capture.error("Writing drag file failed: \(error.localizedDescription)")
            }
        }
        return pending
    }

    // Receivers can read a dropped file after the drag session ends, so only stale files are removed.
    static func purgeDragFiles(olderThan age: TimeInterval) {
        queue.async {
            let manager = FileManager.default
            guard let entries = try? manager.contentsOfDirectory(at: dragDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
            let cutoff = Date(timeIntervalSinceNow: -age)
            for entry in entries {
                let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if modified < cutoff { try? manager.removeItem(at: entry) }
            }
        }
    }

    private static var dragDirectory: URL {
        URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("capture", isDirectory: true)
    }

    static func fileName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Capture \(formatter.string(from: date))"
    }

    private static func uniqueURL(in directory: URL, name: String) -> URL {
        var url = directory.appendingPathComponent(name).appendingPathExtension(format.fileExtension)
        var index = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(name) (\(index))").appendingPathExtension(format.fileExtension)
            index += 1
        }
        return url
    }

    // DPI records the backing scale so Retina captures open at their on-screen size.
    private static func encode(_ image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else { return nil }
        let dpi = 72 * scale
        let properties = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

final class PendingFile: @unchecked Sendable {
    fileprivate let group = DispatchGroup()
    fileprivate var value: (url: URL, data: Data)?

    func wait() -> (url: URL, data: Data)? {
        group.wait()
        return value
    }
}
