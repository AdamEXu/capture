import AppKit
import os

struct ExportFailure: Equatable, Sendable {
    var save: String?
    var copy: String?

    var exports: ExportSet {
        var exports: ExportSet = []
        if save != nil { exports.insert(.save) }
        if copy != nil { exports.insert(.copy) }
        return exports
    }
}

struct ExportRequest: Equatable, Sendable {
    var exports: ExportSet
    var saving: SavingSettings
}

typealias Exporter = @MainActor (_ request: ExportRequest, _ capture: Capture, _ onFinish: @escaping @MainActor (ExportFailure?) -> Void) -> Void

@MainActor
enum ImageExport {
    // Encodings finish out of order, and an older copy must not replace a newer one.
    private final class CopyOrder {
        var requested = 0
        var copied = 0
    }

    static let perform = exporter(to: .general)

    static func exporter(
        to pasteboard: NSPasteboard, encoder: ImageEncoder = .shared, onFailure: @escaping @MainActor () -> Void = { NSSound.beep() }
    ) -> Exporter {
        let order = CopyOrder()
        return { request, capture, onFinish in
            guard !request.exports.isEmpty else { return onFinish(nil) }
            let source = capture.source, saving = request.saving
            order.requested += 1
            let number = order.requested
            Task {
                async let saveFailure = request.exports.contains(.save) ? save(source, saving, encoder) : nil
                var failure = ExportFailure()
                if request.exports.contains(.copy) {
                    failure.copy = await copy(source, saving, encoder, to: pasteboard, order: order, number: number)
                }
                failure.save = await saveFailure
                guard !failure.exports.isEmpty else { return onFinish(nil) }
                onFailure()
                onFinish(failure)
            }
        }
    }

    private static func copy(
        _ source: ExportSource, _ saving: SavingSettings, _ encoder: ImageEncoder,
        to pasteboard: NSPasteboard, order: CopyOrder, number: Int
    ) async -> String? {
        do {
            let data = try await encoder.data(for: source, type: .png, quality: saving.quality, scale: saving.scale)
            guard number > order.copied else { return nil }
            pasteboard.clearContents()
            guard pasteboard.setData(data, forType: .png) else { return "The clipboard didn't accept the image." }
            order.copied = number
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private nonisolated static func save(_ source: ExportSource, _ saving: SavingSettings, _ encoder: ImageEncoder) async -> String? {
        do {
            let type = await encoder.usableType(for: saving)
            async let values = nameValues(for: source, saving)
            let data = try await encoder.data(for: source, type: type, quality: saving.quality, scale: saving.scale)
            _ = try write(data, named: saving.name, await values, type: type, in: saving.location)
            return nil
        } catch {
            Logger.capture.error("Saving to \(saving.location.path) failed: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    private nonisolated static func nameValues(for source: ExportSource, _ saving: SavingSettings) async -> NameValues {
        let app = saving.name.uses(.app) ? await source.app?.value : nil
        return NameValues(date: source.date, app: app, pixelSize: source.pixelSize(at: saving.scale))
    }

    nonisolated static func write(_ data: Data, named template: NameTemplate, _ values: NameValues, type: ImageType, in folder: URL) throws -> URL {
        var counter = template.nextCounter(for: values, in: folder)
        var path = template.path(for: values, counter: counter)
        var copy = 1
        while true {
            let directory = path.dropLast().reduce(folder) { $0.appendingPathComponent($1, isDirectory: true) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = path[path.count - 1] + (copy > 1 ? " (\(copy))" : "")
            let url = directory.appendingPathComponent("\(name).\(type.fileExtension)", isDirectory: false)
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                counter += 1
                let next = template.path(for: values, counter: counter)
                if next == path { copy += 1 }
                path = next
            }
        }
    }

    static func prepareDragFile(_ capture: Capture, _ saving: SavingSettings, encoder: ImageEncoder = .shared) -> PendingFile {
        let pending = PendingFile()
        let source = capture.source
        pending.group.enter()
        Task.detached(priority: .userInitiated) {
            defer { pending.group.leave() }
            do {
                let type = await encoder.usableType(for: saving)
                async let values = nameValues(for: source, saving)
                let data = try await encoder.data(for: source, type: type, quality: saving.quality, scale: saving.scale)
                let counter = await saving.name.nextCounter(for: values, in: saving.location)
                let name = await saving.name.path(for: values, counter: counter).last!
                let url = try TemporaryFiles.makeDirectory().appendingPathComponent("\(name).\(type.fileExtension)", isDirectory: false)
                try data.write(to: url)
                pending.value = DragFile(url: url, data: data, type: type)
            } catch {
                Logger.capture.error("Writing drag file failed: \(error.localizedDescription)")
            }
        }
        return pending
    }
}

struct DragFile: Sendable {
    let url: URL
    let data: Data
    let type: ImageType

    @MainActor
    var pasteboardItem: NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
        return item
    }
}

final class PendingFile: @unchecked Sendable {
    fileprivate let group = DispatchGroup()
    fileprivate var value: DragFile?

    func wait(atMost limit: TimeInterval = .infinity) -> DragFile? {
        let deadline: DispatchTime = limit == .infinity ? .distantFuture : .now() + limit
        return group.wait(timeout: deadline) == .success ? value : nil
    }
}
