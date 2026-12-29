import Foundation

struct SymbolSearch {
    enum Match: Comparable {
        // The number is the symbol's place among those the synonym finds.
        case exact, synonym(Int), prefix, keywords, partialPrefix, words, wordPrefixes, synonymPrefixes(Int)
        case oldWords, keywordPrefixes, oldWordPrefixes, substring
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
        if names.isEmpty, let singular { return singular.results(in: catalogue) }
        return names
    }

    private var singular: SymbolSearch? {
        let words = words.map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
        return words == self.words ? nil : SymbolSearch(words.joined(separator: " "))
    }

    func match(_ symbol: SymbolCatalogue.Symbol) -> Match? {
        if symbol.name == name { return .exact }
        var weakest = Match.exact
        for word in words {
            guard let match = Self.match(word, in: symbol) else { return nil }
            weakest = max(weakest, match)
        }
        guard symbol.name.hasPrefix(name) else { return weakest }
        let next = symbol.name.utf8[symbol.name.utf8.index(symbol.name.startIndex, offsetBy: name.utf8.count)]
        return min(weakest, next == UInt8(ascii: ".") ? .prefix : .partialPrefix)
    }

    private static func match(_ word: String, in symbol: SymbolCatalogue.Symbol) -> Match? {
        if let place = symbol.synonyms[word] { return .synonym(place) }
        if symbol.keywords.contains(word) { return .keywords }
        if symbol.words.contains(word) { return .words }
        if symbol.words.contains(where: { $0.hasPrefix(word) }) { return .wordPrefixes }
        if let place = symbol.synonyms.filter({ $0.key.hasPrefix(word) }).values.min() { return .synonymPrefixes(place) }
        if symbol.oldWords.contains(word) { return .oldWords }
        if symbol.keywords.contains(where: { $0.hasPrefix(word) }) { return .keywordPrefixes }
        if symbol.oldWords.contains(where: { $0.hasPrefix(word) }) { return .oldWordPrefixes }
        return word.utf8.count > 2 && symbol.words.contains { $0.contains(word) } ? .substring : nil
    }
}
