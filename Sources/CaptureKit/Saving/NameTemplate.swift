import Foundation

enum NameToken: String, CaseIterable, Sendable {
    case date, time, app, size, counter

    var title: String { rawValue.capitalized }
    fileprivate var placeholder: String { "{\(rawValue)}" }
}

struct NameValues: Sendable {
    static let noApp = "Desktop"

    var date: Date
    var app: String?
    var pixelSize: CGSize
}

struct NameTemplate: Equatable, Sendable {
    enum Part: Equatable, Sendable {
        case text(String)
        case token(NameToken)
    }

    static let `default` = NameTemplate("Capture {date} at {time}")

    let text: String

    init(_ text: String) {
        self.text = text
    }

    init(parts: [Part]) {
        text = parts.map { part in
            switch part {
            case .text(let text): text
            case .token(let token): token.placeholder
            }
        }.joined()
    }

    var parts: [Part] {
        var parts: [Part] = []
        var pending = ""
        var rest = text[...]
        while let first = rest.first {
            if let token = NameToken.allCases.first(where: { rest.hasPrefix($0.placeholder) }) {
                if !pending.isEmpty { parts.append(.text(pending)) }
                pending = ""
                parts.append(.token(token))
                rest = rest.dropFirst(token.placeholder.count)
            } else {
                pending.append(first)
                rest = rest.dropFirst()
            }
        }
        if !pending.isEmpty { parts.append(.text(pending)) }
        return parts
    }

    func uses(_ token: NameToken) -> Bool { text.contains(token.placeholder) }

    func example(as type: ImageType, date: Date = Date(), app: String = "Safari", scale: SavingScale = .retina) -> String {
        let size = scale == .retina ? CGSize(width: 2560, height: 1600) : CGSize(width: 1280, height: 800)
        return path(for: NameValues(date: date, app: app, pixelSize: size), counter: 1).joined(separator: "/") + "." + type.fileExtension
    }

    // Folders first, then the file name without its extension.
    func path(for values: NameValues, counter: Int) -> [String] {
        path(for: values, counterText: String(format: "%03d", counter))
    }

    func nextCounter(for values: NameValues, in folder: URL) -> Int {
        guard uses(.counter) else { return 1 }
        // Names never keep control characters, so this one marks where the counter goes.
        let marker = "\u{1}"
        let path = path(for: values, counterText: marker)
        guard let index = path.firstIndex(where: { $0.contains(marker) }) else { return 1 }
        let pieces = path[index].components(separatedBy: marker).map(NSRegularExpression.escapedPattern)
        let pattern = pieces[0] + #"(\d{3,6})"# + pieces.dropFirst().joined(separator: #"\1"#)
        let ending = index == path.count - 1 ? #"( \(\d+\))?\.[^.]+"# : ""
        let parent = path[..<index].reduce(folder) { $0.appendingPathComponent($1, isDirectory: true) }
        guard let expression = try? NSRegularExpression(pattern: "^" + pattern + ending + "$", options: .caseInsensitive),
              let entries = try? FileManager.default.contentsOfDirectory(atPath: parent.path)
        else { return 1 }
        let used = entries.compactMap { entry -> Int? in
            guard let match = expression.firstMatch(in: entry, range: NSRange(entry.startIndex..., in: entry)),
                  let range = Range(match.range(at: 1), in: entry)
            else { return nil }
            return Int(entry[range])
        }
        return (used.max() ?? 0) + 1
    }

    private func path(for values: NameValues, counterText: String) -> [String] {
        let rendered = parts.map { part in
            switch part {
            case .text(let text): Self.cleaned(text)
            case .token(.date): Self.format(values.date, "yyyy-MM-dd")
            case .token(.time): Self.format(values.date, "HH.mm.ss")
            case .token(.app): Self.appName(values.app)
            case .token(.size): "\(Int(values.pixelSize.width))x\(Int(values.pixelSize.height))"
            case .token(.counter): counterText
            }
        }.joined()
        var components = rendered.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).map { Self.component(String($0)) }
        let file = components.removeLast()
        return components.compactMap { $0 } + (file.map { [$0] } ?? Self.default.path(for: values, counterText: counterText))
    }

    private static func appName(_ app: String?) -> String {
        let name = replacing("/", in: cleaned(app ?? "")).unicodeScalars.drop { $0 == "." || $0.properties.isWhitespace }
        return name.isEmpty ? NameValues.noApp : String(name)
    }

    // Finder shows a colon in a file name as a slash.
    private static func cleaned(_ text: String) -> String {
        replacing(":", in: String(String.UnicodeScalarView(
            text.unicodeScalars.filter { $0.properties.generalCategory != .control && !CharacterSet.newlines.contains($0) }
        )))
    }

    // By scalar, since a separator followed by a combining mark is a different character but still separates.
    private static func replacing(_ separator: Unicode.Scalar, in text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { $0 == separator ? "-" : $0 }))
    }

    private static func component(_ text: String) -> String? {
        var name = text.trimmingCharacters(in: .whitespaces)
        // File names hold 255 bytes, and a collision suffix and the extension still have to fit.
        while name.utf8.count > 220 { name.removeLast() }
        return name.allSatisfy { $0 == "." } ? nil : name
    }

    private static func format(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
