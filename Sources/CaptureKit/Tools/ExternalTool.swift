import CoreGraphics
import Foundation

enum ExternalTool: String, CaseIterable, Sendable {
    case cwebp, cjxl

    var formula: String {
        switch self {
        case .cwebp: "webp"
        case .cjxl: "jpeg-xl"
        }
    }

    // cwebp drops the colour profile unless told otherwise. cjxl's effort 4 beat its default of 7 on
    // screenshots in both time and size.
    private func arguments(input: String, output: String, quality: Double) -> [String] {
        let quality = String(Int((min(max(quality, 0), 1) * 100).rounded()))
        return switch self {
        case .cwebp: ["-quiet", "-mt", "-metadata", "icc", "-q", quality, input, "-o", output]
        case .cjxl: ["--quiet", "-e", "4", "-q", quality, input, output]
        }
    }

    private func recognises(_ data: Data) -> Bool {
        switch self {
        case .cwebp: data.starts(with: Data("RIFF".utf8)) && data.dropFirst(8).starts(with: Data("WEBP".utf8))
        case .cjxl: data.starts(with: [0xFF, 0x0A]) || data.starts(with: [0, 0, 0, 0x0C, 0x4A, 0x58, 0x4C, 0x20])
        }
    }

    @concurrent
    func encode(png: Data, quality: Double, executable: String, timeLimit: TimeInterval = 60) async throws -> Data {
        try await ScratchFolder.with { folder in
            let input = folder.appendingPathComponent("input.png"), output = folder.appendingPathComponent("output")
            try png.write(to: input)
            let result = try await ChildProcess(
                executable: executable, arguments: arguments(input: input.path, output: output.path, quality: quality),
                timeLimit: timeLimit
            ).run()
            if result.ending == .timedOut {
                throw ToolError(message: "\(rawValue) took longer than \(Int(timeLimit.rounded(.up))) seconds.")
            }
            guard result.succeeded, let data = try? Data(contentsOf: output), recognises(data) else {
                let output = ToolOutput.summary(result.output)
                throw ToolError(message: output.isEmpty ? "\(rawValue) couldn't convert the image." : output)
            }
            return data
        }
    }

    func check(executable: String) async throws {
        _ = try await encode(png: Self.sample, quality: 0.5, executable: executable, timeLimit: 10)
    }

    private static let sample: Data = {
        let context = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return context?.makeImage().flatMap { ScratchPNG.encode($0, scale: 1) } ?? Data()
    }()
}
