import Foundation

struct SymbolCatalogue: Sendable {
    struct Symbol: Sendable {
        let name: String
        let words: [String]
        let keywords: [String]
        // Localised and right-to-left variants: found by their exact name, left out of everything else.
        let isVariant: Bool
        let isSuggested: Bool
        // A filled symbol ranks between its outline and anything with a longer name.
        let complexity: Int
    }

    struct Category: Sendable, Equatable {
        let title: String
        let symbolName: String
        let names: [String]
    }

    static let systemDirectory = URL(
        fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources", isDirectory: true
    )

    let symbols: [Symbol]
    let categories: [Category]
    let isComplete: Bool
    private let aliases: [String: String]
    private let indices: [String: Int]

    static let suggestedOnly = SymbolCatalogue(names: suggestedNames, isComplete: false)

    static func load(
        from directory: URL = systemDirectory,
        systemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> SymbolCatalogue {
        func read<T>(_ file: String, as type: T.Type) -> T? {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(file)) else { return nil }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? T
        }
        let availability = read("name_availability.plist", as: [String: Any].self)
        let years = availability?["symbols"] as? [String: String] ?? [:]
        let aliases = read("name_aliases.strings", as: [String: String].self) ?? [:]
        let listed = read("symbol_order.plist", as: [String].self) ?? years.keys.filter { aliases[$0] == nil }.sorted()

        let releases = availability?["year_to_release"] as? [String: [String: String]] ?? [:]
        let availableYears = releases.mapValues { release in
            release["macOS"].map { isReleased($0, on: systemVersion) } ?? true
        }
        let names = listed.filter { name in years[name].flatMap { availableYears[$0] } ?? true }
        guard !names.isEmpty else { return suggestedOnly }

        return SymbolCatalogue(
            names: names,
            keywords: read("symbol_search.plist", as: [String: [String]].self) ?? [:],
            aliases: aliases,
            categoryKeys: read("symbol_categories.plist", as: [String: [String]].self) ?? [:],
            categoryList: read("categories.plist", as: [[String: String]].self) ?? [],
            isComplete: true
        )
    }

    init(
        names: [String], keywords: [String: [String]] = [:], aliases: [String: String] = [:],
        categoryKeys: [String: [String]] = [:], categoryList: [[String: String]] = [], isComplete: Bool = true
    ) {
        let known = Set(names)
        let aliases = aliases.filter { known.contains($0.value) && !known.contains($0.key) }
        let suggested = Self.suggestedNames.map { aliases[$0] ?? $0 }.filter(known.contains)
        let suggestedSet = Set(suggested)

        var extraKeywords: [String: [String]] = [:]
        for (keyword, targets) in Self.synonyms {
            for target in targets {
                let name = aliases[target] ?? target
                extraKeywords[name, default: []].append(keyword)
                extraKeywords[name + ".fill", default: []].append(keyword)
            }
        }
        for (alias, name) in aliases {
            extraKeywords[name, default: []] += Self.words(in: alias)
        }

        symbols = names.map { name in
            let words = Self.words(in: name)
            let own = (keywords[name] ?? []).flatMap { $0.lowercased().split(separator: " ").map(String.init) }
            return Symbol(
                name: name, words: words, keywords: own + (extraKeywords[name] ?? []),
                isVariant: Self.isVariant(name, words: words, known: known), isSuggested: suggestedSet.contains(name),
                complexity: words.count * 2 - (words.contains("fill") ? 1 : 0)
            )
        }
        indices = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })
        self.aliases = aliases
        self.isComplete = isComplete

        // Arrows and numbers sort first by name, so in most categories they would push the real subject off the top.
        var members: [String: [String]] = [:]
        var trailing: [String: [String]] = [:]
        var uncategorised: [String] = []
        let topics = categoryList.compactMap { entry -> (key: String, icon: String)? in
            guard let key = entry["key"], !Self.nonTopicKeys.contains(key) else { return nil }
            return (key, entry["icon"] ?? "square.grid.2x2")
        }
        let topicKeys = Set(topics.map(\.key))
        for symbol in symbols where !symbol.isVariant {
            let keys = (categoryKeys[symbol.name] ?? []).filter(topicKeys.contains)
            if keys.isEmpty { uncategorised.append(symbol.name) }
            let isArrow = keys.contains("arrows") || symbol.words[0] == "arrow"
            let isNumber = symbol.name.first?.isNumber == true
            for key in keys {
                if isArrow && key != "arrows" || isNumber && key != "indices" && key != "math" {
                    trailing[key, default: []].append(symbol.name)
                } else {
                    members[key, default: []].append(symbol.name)
                }
            }
        }
        var categories = [Category(title: "Suggested", symbolName: "sparkles", names: suggested)]
        categories += topics.map {
            Category(
                title: Self.categoryTitles[$0.key] ?? $0.key.capitalized, symbolName: $0.icon,
                names: (members[$0.key] ?? []) + (trailing[$0.key] ?? [])
            )
        }
        if isComplete {
            categories.append(Category(
                title: topics.isEmpty ? "All Symbols" : "More", symbolName: "ellipsis.circle", names: uncategorised
            ))
        }
        self.categories = categories.filter { !$0.names.isEmpty }
    }

    func canonicalName(_ name: String) -> String {
        aliases[name] ?? name
    }

    func contains(_ name: String) -> Bool {
        indices[canonicalName(name)] != nil
    }

    static func words(in name: String) -> [String] {
        name.split(separator: ".").map(String.init)
    }

    private static func isReleased(_ release: String, on system: OperatingSystemVersion) -> Bool {
        let parts = release.split(separator: ".").map { Int($0) ?? 0 } + [0, 0]
        return (parts[0], parts[1]) <= (system.majorVersion, system.minorVersion)
    }

    private static func isVariant(_ name: String, words: [String], known: Set<String>) -> Bool {
        guard words.count > 1, let last = words.last else { return false }
        if last == "rtl" { return true }
        return scriptSuffixes.contains(last) && known.contains(words.dropLast().joined(separator: "."))
    }

    private static let scriptSuffixes: Set<String> = [
        "ar", "bn", "el", "gu", "he", "hi", "ja", "km", "kn", "ko", "ml", "mni", "mr", "my", "or", "pa", "ru", "sat",
        "si", "ta", "te", "th", "zh",
    ]

    // These group symbols by how they can be drawn or when they arrived, not by subject.
    private static let nonTopicKeys: Set<String> = ["all", "whatsnew", "draw", "variable", "multicolor"]

    private static let categoryTitles = [
        "communication": "Communication", "weather": "Weather", "maps": "Maps", "objectsandtools": "Objects & Tools",
        "devices": "Devices", "cameraandphotos": "Camera & Photos", "gaming": "Gaming", "connectivity": "Connectivity",
        "transportation": "Transportation", "automotive": "Automotive", "accessibility": "Accessibility",
        "privacyandsecurity": "Privacy & Security", "human": "Human", "home": "Home", "fitness": "Fitness",
        "nature": "Nature", "editing": "Editing", "textformatting": "Text Formatting", "media": "Media",
        "keyboard": "Keyboard", "commerce": "Commerce", "time": "Time", "health": "Health", "shapes": "Shapes",
        "arrows": "Arrows", "indices": "Letters & Numbers", "math": "Math",
    ]

    private static let suggestedNames = [
        "square.and.arrow.down", "square.and.arrow.down.on.square", "square.and.arrow.down.fill", "square.and.arrow.up",
        "document.on.document", "document.on.document.fill", "document.on.clipboard", "clipboard",
        "tray.and.arrow.down", "tray.full", "folder", "folder.badge.plus",
        "externaldrive", "icloud.and.arrow.up", "paperplane", "link",
        "scissors", "trash", "xmark", "xmark.circle",
        "checkmark", "checkmark.circle", "plus.circle", "arrow.right.circle",
        "photo", "photo.on.rectangle", "camera", "camera.viewfinder",
        "crop", "rectangle.dashed", "macwindow", "desktopcomputer",
        "star", "heart", "bookmark", "flag",
        "tag", "pin", "bolt", "sparkles",
    ]

    private static let synonyms = [
        "archive": ["archivebox", "tray.full"],
        "bin": ["trash"],
        "cancel": ["xmark", "xmark.circle"],
        "capture": ["camera.viewfinder", "camera", "rectangle.dashed", "crop"],
        "cloud": ["icloud", "icloud.and.arrow.up"],
        "copy": ["document.on.document", "document.on.clipboard", "plus.square.on.square"],
        "cut": ["scissors"],
        "delete": ["trash", "xmark.bin"],
        "discard": ["trash", "xmark", "xmark.circle"],
        "disk": ["externaldrive", "internaldrive"],
        "done": ["checkmark", "checkmark.circle"],
        "duplicate": ["plus.square.on.square", "document.on.document"],
        "edit": ["pencil", "square.and.pencil"],
        "email": ["envelope"],
        "favorite": ["star", "heart"],
        "favourite": ["star", "heart"],
        "fast": ["bolt", "hare"],
        "garbage": ["trash"],
        "image": ["photo", "photo.on.rectangle"],
        "like": ["heart", "hand.thumbsup"],
        "magic": ["sparkles", "wand.and.stars"],
        "marquee": ["rectangle.dashed"],
        "ok": ["checkmark", "checkmark.circle"],
        "paste": ["document.on.clipboard", "clipboard"],
        "picture": ["photo", "photo.on.rectangle"],
        "print": ["printer"],
        "quick": ["bolt", "hare"],
        "region": ["rectangle.dashed", "crop"],
        "save": ["square.and.arrow.down", "tray.and.arrow.down", "externaldrive"],
        "screen": ["desktopcomputer", "display", "macwindow", "camera.viewfinder"],
        "screenshot": ["camera.viewfinder", "photo", "rectangle.dashed", "macwindow", "crop"],
        "settings": ["gearshape", "slider.horizontal.3"],
        "share": ["square.and.arrow.up", "paperplane"],
        "snip": ["scissors", "crop"],
        "url": ["link"],
        "window": ["macwindow"],
    ]
}
