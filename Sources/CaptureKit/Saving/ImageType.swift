import ImageIO

enum ImageType: String, CaseIterable, Sendable {
    case png, jpeg, heic, avif, webp
    case jpegXL = "jxl"

    static let builtIn = [png, jpeg, heic, avif].filter(\.isWrittenBySystem)
    static let external = [webp, jpegXL]

    private static let systemTypes = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])

    var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .avif: "AVIF"
        case .webp: "WebP"
        case .jpegXL: "JPEG XL"
        }
    }

    var titleWithArticle: String { "\(self == .avif ? "an" : "a") \(title)" }

    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }

    var identifier: String {
        switch self {
        case .png: "public.png"
        case .jpeg: "public.jpeg"
        case .heic: "public.heic"
        case .avif: "public.avif"
        case .webp: "org.webmproject.webp"
        case .jpegXL: "public.jpeg-xl"
        }
    }

    var isLossy: Bool { self != .png }
    var isExternal: Bool { tool != nil }

    var tool: ExternalTool? {
        switch self {
        case .webp: .cwebp
        case .jpegXL: .cjxl
        case .png, .jpeg, .heic, .avif: nil
        }
    }
    var isWrittenBySystem: Bool { !isExternal && Self.systemTypes.contains(identifier) }
}
