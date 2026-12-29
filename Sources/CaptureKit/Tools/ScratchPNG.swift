import CoreGraphics
import Foundation
import ImageIO
import zlib

enum ScratchPNG {
    // Nobody keeps these files, so they trade a little size for a filter that encodes more than twice as fast.
    static func encode(_ image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale,
            kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGCompressionFilter: IMAGEIO_PNG_FILTER_SUB],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func decode(_ data: Data) -> CGImage? {
        guard isIntact(data), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    static func isOtherImage(_ data: Data) -> Bool {
        guard !data.starts(with: signature), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }

    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    // ImageIO reports a file that was cut short or damaged as complete, and leaves the missing part blank.
    private static func isIntact(_ data: Data) -> Bool {
        guard data.starts(with: signature) else { return false }
        return data.withUnsafeBytes { bytes in
            func number(at offset: Int) -> Int { Int(UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
            var offset = signature.count
            while offset + 12 <= bytes.count {
                let length = number(at: offset), end = offset + 12 + length
                guard end <= bytes.count else { return false }
                let body = UnsafeRawBufferPointer(rebasing: bytes[(offset + 4)..<(end - 4)])
                guard crc32_z(0, body.bindMemory(to: UInt8.self).baseAddress, body.count) == number(at: end - 4) else { return false }
                if body.starts(with: "IEND".utf8) { return true }
                offset = end
            }
            return false
        }
    }
}
