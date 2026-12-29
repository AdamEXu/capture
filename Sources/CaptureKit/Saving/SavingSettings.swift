import Foundation

enum SavingScale: String, CaseIterable, Sendable {
    case retina, standard

    var title: String {
        switch self {
        case .retina: "Retina (2x)"
        case .standard: "Standard (1x)"
        }
    }

    func outputScale(from scale: CGFloat) -> CGFloat {
        self == .standard ? min(scale, 1) : scale
    }
}

struct SavingSettings: Equatable, Sendable {
    static let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path
    static let defaultQuality = 0.75

    private var folderPath = desktop
    var name = NameTemplate.default
    private(set) var type = ImageType.png
    private(set) var fallbackType = ImageType.png
    var quality = defaultQuality
    var scale = SavingScale.retina

    var location: URL {
        get { URL(fileURLWithPath: folderPath, isDirectory: true) }
        set { folderPath = newValue.standardizedFileURL.path }
    }

    // `fallbackType` is written for as long as `type` needs a tool that does not work.
    mutating func choose(_ new: ImageType, isAvailable: (ImageType) -> Bool = \.isWrittenBySystem) {
        if isAvailable(type) { fallbackType = type }
        type = new
    }
}

extension SavingSettings {
    init(stored: Any?) {
        self.init()
        guard let fields = stored as? [String: Any] else { return }
        if let path = (fields["location"] as? NSString)?.expandingTildeInPath, path.hasPrefix("/") { folderPath = path }
        if let text = fields["name"] as? String { name = NameTemplate(text) }
        if let stored = (fields["type"] as? String).flatMap(ImageType.init) { type = stored }
        if let stored = (fields["fallbackType"] as? String).flatMap(ImageType.init) { fallbackType = stored }
        if let stored = fields["quality"] as? Double, (0...1).contains(stored) { quality = stored }
        if let stored = (fields["scale"] as? String).flatMap(SavingScale.init) { scale = stored }
    }

    var stored: [String: Any] {
        [
            "location": (folderPath as NSString).abbreviatingWithTildeInPath, "name": name.text, "type": type.rawValue,
            "fallbackType": fallbackType.rawValue, "quality": quality, "scale": scale.rawValue,
        ]
    }
}
