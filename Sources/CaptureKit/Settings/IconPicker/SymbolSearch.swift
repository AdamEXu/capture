import Foundation

struct SymbolSearch {
    enum Match: Int, Comparable {
        case exact, prefix, partialPrefix, words, wordPrefixes, keywords, keywordPrefixes, substring

        static func < (a: Match, b: Match) -> Bool { a.rawValue < b.rawValue }
    }

    let words: [String]
    private let name: String

    init(_ query: String) {
        words = query.lowercased().split { $0 == "." || $0 == "-" || $0 == "_" || $0.isWhitespace }.map(String.init)
        name = words.joined(separator: ".")
    }

    var isEmpty: Bool { words.isEmpty }

    func results(in catalogue: SymbolCatalogue, isDrawable: (String) -> Bool = { _ in false }) -> [String] {
        guard !isEmpty else { return [] }
        let exact = catalogue.canonicalName(name)
        var matches: [(match: Match, index: Int)] = []
        for (index, symbol) in catalogue.symbols.enumerated() {
            if symbol.name == exact {
                matches.append((.exact, index))
            } else if !symbol.isVariant, let match = match(symbol) {
                matches.append((match, index))
            }
        }
        matches.sort { a, b in
            let (first, second) = (catalogue.symbols[a.index], catalogue.symbols[b.index])
            if a.match != b.match { return a.match < b.match }
            if first.isSuggested != second.isSuggested { return first.isSuggested }
            if first.complexity != second.complexity { return first.complexity < second.complexity }
            return a.index < b.index
        }
        let names = matches.map { catalogue.symbols[$0.index].name }
        if !catalogue.contains(exact), names.isEmpty || !catalogue.isComplete, isDrawable(exact) {
            return [exact] + names
        }
        return names
    }

    func match(_ symbol: SymbolCatalogue.Symbol) -> Match? {
        if symbol.name.hasPrefix(name) {
            if symbol.name.utf8.count == name.utf8.count { return .exact }
            let next = symbol.name.utf8[symbol.name.utf8.index(symbol.name.startIndex, offsetBy: name.utf8.count)]
            return next == UInt8(ascii: ".") ? .prefix : .partialPrefix
        }
        var weakest = Match.words
        for word in words {
            guard let match = Self.match(word, in: symbol) else { return nil }
            weakest = max(weakest, match)
        }
        return weakest
    }

    private static func match(_ word: String, in symbol: SymbolCatalogue.Symbol) -> Match? {
        var best: Match?
        for candidate in symbol.words where candidate.hasPrefix(word) {
            if candidate.utf8.count == word.utf8.count { return .words }
            best = .wordPrefixes
        }
        if let best { return best }
        for keyword in symbol.keywords where keyword.hasPrefix(word) {
            if keyword.utf8.count == word.utf8.count { return .keywords }
            best = .keywordPrefixes
        }
        if let best { return best }
        return word.utf8.count > 2 && symbol.words.contains { $0.contains(word) } ? .substring : nil
    }
}
