import Foundation

struct SymbolCatalogue: Sendable {
    struct Symbol: Sendable {
        let name: String
        let words: [String]
        let keywords: [String]
        // The app's own words for the symbol, with its place among the symbols each one finds.
        let synonyms: [String: Int]
        let oldWords: [String]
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

        var synonyms: [String: [String: Int]] = [:]
        for (words, targets) in Self.synonyms {
            let outlines = Self.names(in: targets).map { aliases[$0] ?? $0 }
            for (place, name) in (outlines + outlines.map { $0 + ".fill" }).enumerated() {
                for word in Self.names(in: words) { synonyms[name, default: [:]][word] = place }
            }
        }
        var oldWords: [String: [String]] = [:]
        for (alias, name) in aliases {
            oldWords[name, default: []] += Self.words(in: alias)
        }

        symbols = names.map { name in
            let words = Self.words(in: name)
            let own = (keywords[name] ?? []).flatMap { $0.lowercased().split(separator: " ").map(String.init) }
            return Symbol(
                name: name, words: words, keywords: own, synonyms: synonyms[name] ?? [:],
                oldWords: oldWords[name] ?? [],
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

    private static func names(in list: String) -> [String] {
        list.split(separator: " ").map(String.init)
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

    // The words of each entry find its symbols, best first.
    static let synonyms = [
        "about information": "info.circle info",
        "ai": "sparkles brain",
        "aim bullseye focus": "scope target viewfinder",
        "airdrop": "dot.radiowaves.left.and.right",
        "alert": "bell exclamationmark.triangle",
        "analytics graph statistic stats": "chart.bar chart.line.uptrend.xyaxis chart.pie",
        "annotate markup": "pencil.tip.crop.circle highlighter pencil.and.outline",
        "archive": "archivebox tray.full",
        "area marquee region select selection": "rectangle.dashed crop",
        "article blog": "newspaper text.page",
        "audio sound": "speaker.wave.2 waveform",
        "award prize win": "trophy medal rosette",
        "baby": "figure.child stroller",
        "back": "arrow.left chevron.left backward",
        "backup": "externaldrive.badge.timemachine icloud.and.arrow.up clock.arrow.circlepath",
        "bank": "building.columns banknote",
        "bin dustbin garbage rubbish throw": "trash",
        "bluetooth": "wave.3.right antenna.radiowaves.left.and.right",
        "blur": "drop eye.slash",
        "border frame": "rectangle rectangle.dashed",
        "browser internet web website": "globe safari network",
        "business job office work": "briefcase building.2",
        "buy shop store": "cart bag storefront",
        "calculator math": "plus.forwardslash.minus function x.squareroot",
        "call": "phone",
        "cancel quit wrong": "xmark xmark.circle",
        "capture": "camera.viewfinder camera rectangle.dashed crop",
        "cash money": "dollarsign.circle banknote creditcard",
        "celebrate": "party.popper balloon.2",
        "censor obscure pixelate": "mosaic eye.slash",
        "chat talk": "bubble.left.and.bubble.right bubble.left message",
        "chemistry experiment lab test": "testtube.2 flask atom",
        "city factory": "building.2",
        "clone duplicate": "plus.square.on.square document.on.document",
        "cloud": "icloud icloud.and.arrow.up",
        "code developer": "chevron.left.forwardslash.chevron.right curlybraces terminal",
        "cog": "gearshape gear",
        "cold": "snowflake thermometer.snowflake",
        "color colour theme": "paintpalette eyedropper paintbrush",
        "combine join": "arrow.triangle.merge link",
        "comment feedback review": "text.bubble bubble.left star.bubble",
        "computer desktop": "desktopcomputer laptopcomputer",
        "config configure options preferences settings": "gearshape slider.horizontal.3",
        "contact": "person.crop.circle person.text.rectangle",
        "copy": "document.on.document document.on.clipboard plus.square.on.square square.and.arrow.down.on.square",
        "cut": "scissors",
        "danger error fail failed problem warning": "exclamationmark.triangle exclamationmark.circle",
        "dark night": "moon moon.stars",
        "data database": "cylinder.split.1x2 server.rack",
        "debug": "ant ladybug",
        "delete": "trash xmark.bin",
        "delivery package parcel": "shippingbox truck.box",
        "design": "paintbrush paintpalette ruler",
        "discard": "trash xmark xmark.circle",
        "discount price sale": "tag percent",
        "disk drive storage": "externaldrive internaldrive",
        "doctor hospital medicine": "cross.case stethoscope pills",
        "done finish ok okay success tick yes": "checkmark checkmark.circle",
        "down": "arrow.down chevron.down",
        "draw sketch": "scribble pencil.and.scribble hand.draw",
        "eat restaurant": "fork.knife",
        "edit": "pencil square.and.pencil",
        "electric": "bolt powerplug",
        "email": "envelope",
        "equals": "equal",
        "event schedule": "calendar calendar.badge.clock clock",
        "exit": "rectangle.portrait.and.arrow.right xmark",
        "fast quick": "bolt hare",
        "favorite favourite": "star heart",
        "file pdf": "document text.page folder",
        "filter funnel": "line.3.horizontal.decrease line.3.horizontal.decrease.circle",
        "find magnifier": "magnifyingglass",
        "fire": "flame",
        "fix repair tool tools": "wrench.and.screwdriver hammer wrench.adjustable",
        "flash lightning": "bolt bolt.circle",
        "flight plane travel": "airplane suitcase",
        "flower nature plant": "leaf tree",
        "font": "textformat",
        "goal": "target flag flag.checkered",
        "gps navigation": "location map",
        "graduate learn": "graduationcap book",
        "group team user": "person person.2 person.3",
        "gym weight": "dumbbell scalemass",
        "hamburger menu": "line.3.horizontal filemenu.and.selection",
        "happy laugh": "face.smiling",
        "health": "heart.text.square cross.case",
        "home": "house",
        "hot": "flame thermometer.sun",
        "idea": "lightbulb",
        "image picture": "photo photo.on.rectangle",
        "insect": "ant ladybug",
        "invisible": "eye.slash",
        "invoice": "text.page dollarsign.circle",
        "label": "tag",
        "launch rocket": "paperplane",
        "left": "arrow.left chevron.left",
        "lens": "camera.aperture camera",
        "light": "lightbulb sun.max",
        "like": "heart hand.thumbsup",
        "loop": "repeat",
        "magic": "sparkles wand.and.stars",
        "man": "person figure.stand",
        "marker": "highlighter pencil.tip",
        "monitor": "display desktopcomputer",
        "move": "arrow.up.and.down.and.arrow.left.and.right folder",
        "next skip": "forward.end arrow.right",
        "note sticky": "note.text square.and.pencil",
        "ocr": "text.viewfinder",
        "order": "arrow.up.arrow.down list.number",
        "outbox": "tray.and.arrow.up tray.full",
        "paste": "document.on.clipboard clipboard",
        "pay payment": "creditcard dollarsign.circle banknote",
        "physics": "atom",
        "pinned": "pin",
        "pinpoint": "mappin pin scope",
        "place": "mappin mappin.and.ellipse map",
        "present": "gift",
        "previous rewind": "backward arrow.left",
        "print": "printer",
        "private protect safe secure": "lock lock.shield eye.slash",
        "quiet silent": "bell.slash speaker.slash",
        "rate": "star",
        "reload": "arrow.clockwise",
        "reminder": "bell checklist",
        "replace swap": "arrow.left.arrow.right arrow.triangle.2.circlepath",
        "resize": "arrow.up.left.and.arrow.down.right",
        "right": "arrow.right chevron.right",
        "save": "square.and.arrow.down square.and.arrow.down.on.square tray.and.arrow.down externaldrive",
        "screen": "desktopcomputer display macwindow camera.viewfinder",
        "screenshot": "camera.viewfinder photo rectangle.dashed macwindow crop",
        "see show visible": "eye",
        "share": "square.and.arrow.up paperplane",
        "sheet": "document tablecells",
        "shrink": "arrow.down.right.and.arrow.up.left",
        "snip trim": "scissors crop",
        "song": "music.note music.note.list",
        "stamp": "seal checkmark.seal",
        "storm": "cloud.bolt.rain tropicalstorm",
        "sun": "sun.max",
        "support": "questionmark.circle lifepreserver",
        "tablet": "ipad",
        "task todo": "checklist checkmark.circle",
        "think": "brain lightbulb",
        "time": "clock timer stopwatch",
        "transform": "arrow.triangle.2.circlepath wand.and.stars",
        "type": "textformat keyboard",
        "up": "arrow.up chevron.up",
        "url": "link",
        "window": "macwindow",
        "woman": "figure.stand.dress person",
        "world": "globe globe.americas map",
        "zoom": "plus.magnifyingglass minus.magnifyingglass",
    ]
}
