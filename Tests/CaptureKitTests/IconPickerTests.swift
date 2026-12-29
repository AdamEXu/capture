import AppKit
import Testing
@testable import CaptureKit

struct SymbolSearchTests {
    private let catalogue = SymbolCatalogue(
        names: [
            "arrow.up.trash", "bookmark", "card", "cart", "cart.fill", "character.book.closed", "character.book.closed.he",
            "delete.left", "document.on.clipboard", "document.on.document", "externaldrive", "homepod", "house", "minus", "music.note", "trash", "trash.fill", "trash.slash",
            "square.and.arrow.down", "square.and.arrow.down.fill", "tray.and.arrow.down",
        ],
        keywords: ["bookmark": ["save"], "document.on.clipboard": ["tray"], "minus": ["delete", "take away"]],
        aliases: ["doc.on.doc": "document.on.document"]
    )

    private func results(_ query: String) -> [String] { SymbolSearch(query).results(in: catalogue) }

    @Test func exactThenPrefixThenWord() {
        #expect(results("trash") == ["trash", "trash.fill", "trash.slash", "arrow.up.trash"])
        #expect(results("car") == ["card", "cart", "cart.fill"])
        #expect(results("book") == ["bookmark", "character.book.closed"])
    }

    @Test func synonymsComeFirstInTheirOwnOrder() {
        #expect(results("delete") == ["trash", "trash.fill", "delete.left", "minus"])
        #expect(results("save") == [
            "square.and.arrow.down", "tray.and.arrow.down", "externaldrive", "square.and.arrow.down.fill", "bookmark",
        ])
        #expect(results("sav").first == "square.and.arrow.down")
        #expect(results("copy") == ["document.on.document", "document.on.clipboard"])
    }

    @Test func aWholeKeywordBeatsTheStartOfAName() {
        #expect(results("home") == ["house", "homepod"])
        #expect(results("away") == ["minus"])
        #expect(results("tray") == ["tray.and.arrow.down", "document.on.clipboard"])
    }

    @Test func pluralsFindTheSingular() {
        #expect(results("bookmarks") == ["bookmark"])
        #expect(results("music notes") == ["music.note"])
        #expect(results("ss").isEmpty && results("s").count > 1)
    }

    @Test func spacesAndCaseDoNotMatter() {
        #expect(results("Tray and  arrow") == ["tray.and.arrow.down"])
        #expect(results("down tray") == ["tray.and.arrow.down"])
        #expect(results("trash fill").first == "trash.fill")
    }

    @Test func variantsAndOldNamesNeedTheExactName() {
        #expect(!results("character").contains("character.book.closed.he"))
        #expect(results("character.book.closed.he").first == "character.book.closed.he")
        #expect(results("doc.on.doc").first == "document.on.document")
    }

    @Test func aNameTheCatalogueLacksIsLookedUp() {
        let search = SymbolSearch("brand new")
        #expect(search.results(in: catalogue).isEmpty)
        #expect(search.results(in: catalogue) { $0 == "brand.new" } == ["brand.new"])
    }

    @Test func blankQueriesFindNothing() {
        #expect(SymbolSearch(" . ").isEmpty)
        #expect(results(" ").isEmpty && results("zzqx").isEmpty)
    }
}

struct SymbolCatalogueTests {
    private func write(_ files: [String: Any]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, content) in files {
            let data = try PropertyListSerialization.data(fromPropertyList: content, format: .binary, options: 0)
            try data.write(to: directory.appendingPathComponent(name))
        }
        return directory
    }

    @Test func symbolsFromLaterSystemsAreLeftOut() throws {
        let directory = try write([
            "symbol_order.plist": ["cloud", "trash", "ufo"],
            "name_availability.plist": [
                "symbols": ["cloud": "2019", "trash": "2024.1", "ufo": "2030"],
                "year_to_release": ["2019": ["macOS": "10.15"], "2024.1": ["macOS": "15.1"], "2030": ["macOS": "31.0"]],
            ],
            "categories.plist": [["key": "all", "icon": "square"], ["key": "weather", "icon": "cloud"]],
            "symbol_categories.plist": ["cloud": ["all", "weather"]],
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let catalogue = SymbolCatalogue.load(
            from: directory, systemVersion: .init(majorVersion: 26, minorVersion: 0, patchVersion: 0)
        )
        #expect(catalogue.symbols.map(\.name) == ["cloud", "trash"])
        #expect(catalogue.categories.map(\.title) == ["Suggested", "Weather", "More"])
        #expect(catalogue.categories.map(\.names) == [["trash"], ["cloud"], ["trash"]])
    }

    @Test func aMissingCatalogueLeavesTheSuggestions() {
        let catalogue = SymbolCatalogue.load(from: URL(fileURLWithPath: "/nowhere"))
        #expect(!catalogue.isComplete)
        #expect(catalogue.categories.map(\.title) == ["Suggested"])
        #expect(SymbolSearch("delete").results(in: catalogue).first == "trash")
        #expect(SymbolSearch("hare").results(in: catalogue) { $0 == "hare" } == ["hare"])
    }

    @Test func everydayWordsFindTheObviousSymbolFirst() {
        let catalogue = SymbolCatalogue.load()
        guard catalogue.isComplete else { return }
        for (word, name) in [
            "save": "square.and.arrow.down", "copy": "document.on.document", "screenshot": "camera.viewfinder",
            "home": "house", "file": "document", "tick": "checkmark", "time": "clock",
            "lightning": "bolt", "photos": "photo", "images": "photo", "share": "square.and.arrow.up",
        ] {
            #expect(SymbolSearch(word).results(in: catalogue).first == name, "\(word)")
        }
    }

    @Test func everySynonymLeadsToARealSymbolAndIsListedOnce() {
        let words = SymbolCatalogue.synonyms.keys.flatMap { $0.split(separator: " ") }
        #expect(Set(words).count == words.count)
        let catalogue = SymbolCatalogue.load()
        guard catalogue.isComplete else { return }
        for name in SymbolCatalogue.synonyms.values.flatMap({ $0.split(separator: " ").map(String.init) }) {
            #expect(catalogue.contains(name), "\(name)")
        }
    }

    @Test func everythingThisSystemOffersCanBeDrawn() {
        let catalogue = SymbolCatalogue.load()
        guard catalogue.isComplete else { return }
        #expect(catalogue.symbols.count > 5000)
        #expect(catalogue.categories[0].names.count == 40)
        let sample = catalogue.categories[0].names + stride(from: 0, to: catalogue.symbols.count, by: 20).map {
            catalogue.symbols[$0].name
        }
        #expect(sample.allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })
    }
}

struct SymbolGridTests {
    private let grid = SymbolGrid(counts: [10, 3, 20])

    private func moved(_ item: Int, _ section: Int, _ move: SymbolGrid.Move) -> [Int] {
        let path = grid.path(from: IndexPath(item: item, section: section), moving: move)
        return [path.item, path.section]
    }

    @Test func arrowsCrossSections() {
        #expect(moved(9, 0, .right) == [0, 1])
        #expect(moved(0, 1, .left) == [9, 0])
        #expect(moved(5, 0, .down) == [9, 0])
        #expect(moved(9, 0, .down) == [1, 1])
        #expect(moved(1, 1, .up) == [9, 0])
        #expect(moved(6, 2, .up) == [2, 1])
        #expect(moved(0, 0, .up) == [0, 0] && moved(0, 0, .left) == [0, 0])
        #expect(moved(19, 2, .down) == [19, 2] && moved(19, 2, .right) == [19, 2])
    }

    @Test func pointsFindTheirCells() {
        for path in [IndexPath(item: 9, section: 0), IndexPath(item: 2, section: 1), IndexPath(item: 19, section: 2)] {
            let frame = grid.frame(of: path)
            #expect(grid.path(at: NSPoint(x: frame.midX, y: frame.midY)) == path)
            #expect(grid.paths(in: frame.insetBy(dx: 1, dy: 1)).contains(path))
        }
        let pastTheEnd = grid.frame(of: IndexPath(item: 9, section: 0)).offsetBy(dx: SymbolGrid.cellSize, dy: 0)
        #expect(grid.path(at: NSPoint(x: pastTheEnd.midX, y: pastTheEnd.midY)) == nil)
        #expect(SymbolGrid(counts: []).path(at: .zero) == nil)
    }

    @Test func onlyRowsInViewAreLaidOut() {
        let large = SymbolGrid(counts: [40, 5000, 4000])
        #expect(large.paths(in: NSRect(x: 0, y: 9000, width: 376, height: 318)).count <= 9 * SymbolGrid.columns)
    }
}

@MainActor
final class IconPickerTests {
    private var changes: [String] = []
    private var closes = 0
    private let library = SymbolLibrary(directory: URL(fileURLWithPath: "/nowhere"))

    private func picker(_ name: String = "trash") -> IconPickerViewController {
        let picker = IconPickerViewController(
            symbolName: name, library: library, onChange: { self.changes.append($0) }, onDone: { self.closes += 1 }
        )
        _ = picker.view
        return picker
    }

    private func press(_ selector: Selector, in picker: IconPickerViewController) {
        _ = picker.control(picker.searchField, textView: NSTextView(), doCommandBy: selector)
    }

    private func search(_ query: String, in picker: IconPickerViewController) {
        picker.searchField.stringValue = query
        picker.searchChanged()
    }

    private func click(_ item: Int, in picker: IconPickerViewController, double: Bool = false) {
        let frame = SymbolGrid(counts: picker.sections.map(\.names.count)).frame(of: IndexPath(item: item, section: 0))
        picker.collectionView.onClick?(NSPoint(x: frame.midX, y: frame.midY), double)
    }

    @Test func clickingAppliesAndStaysOpen() {
        let picker = picker()
        let names = picker.sections[0].names
        click(0, in: picker)
        click(1, in: picker)
        #expect(changes == [names[0], names[1]] && closes == 0)
        click(1, in: picker, double: true)
        #expect(changes.count == 2 && closes == 1)
    }

    @Test func arrowsMoveAndReturnApplies() {
        let picker = picker()
        let names = picker.sections[0].names
        let start = names.firstIndex(of: "trash")!
        press(#selector(NSResponder.moveRight), in: picker)
        press(#selector(NSResponder.moveDown), in: picker)
        #expect(changes.isEmpty)
        press(#selector(NSResponder.insertNewline), in: picker)
        #expect(changes == [names[start + 1 + SymbolGrid.columns]] && closes == 1)
    }

    @Test func returnTakesTheFirstResult() {
        let picker = picker("star")
        search("delete", in: picker)
        #expect(picker.categoryPopUp.isHidden && !picker.resultLabel.isHidden)
        press(#selector(NSResponder.insertNewline), in: picker)
        #expect(changes == ["trash"] && closes == 1)
    }

    @Test func escapeOrAnUntouchedReturnChangesNothing() {
        let picker = picker()
        press(#selector(NSResponder.insertNewline), in: picker)
        search("star", in: picker)
        press(#selector(NSResponder.cancelOperation), in: picker)
        #expect(changes.isEmpty && closes == 2)
    }

    @Test func anUnsuggestedCurrentSymbolComesFirst() {
        let picker = picker("hare")
        #expect(picker.sections[0].names.first == "hare")
        #expect(picker.sections[0].names.count == 40)
        #expect(picker.cursor == IndexPath(item: 0, section: 0))
        #expect(self.picker("no.such.symbol").sections[0].names.count == 40)
    }

    @Test func noResultsShowTheEmptyState() {
        let picker = picker()
        search("zzqx", in: picker)
        #expect(!picker.emptyLabel.isHidden && picker.resultLabel.isHidden && picker.nameLabel.stringValue.isEmpty)
        press(#selector(NSResponder.moveDown), in: picker)
        press(#selector(NSResponder.insertNewline), in: picker)
        #expect(changes.isEmpty && closes == 1)
        search("", in: picker)
        #expect(picker.emptyLabel.isHidden && !picker.categoryPopUp.isHidden)
    }

    private func writeLargeCatalogue() throws -> URL {
        let (first, second) = ((0..<200).map { "a\($0)" }, (0..<200).map { "b\($0)" })
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files: [String: Any] = [
            "symbol_order.plist": ["star", "trash"] + first + second,
            "categories.plist": [["key": "nature"], ["key": "weather"]],
            "symbol_categories.plist": Dictionary(
                uniqueKeysWithValues: first.map { ($0, ["nature"]) } + second.map { ($0, ["weather"]) }
            ),
        ]
        for (name, content) in files {
            try PropertyListSerialization.data(fromPropertyList: content, format: .binary, options: 0)
                .write(to: directory.appendingPathComponent(name))
        }
        return directory
    }

    private func largePicker() async throws -> IconPickerViewController {
        let directory = try writeLargeCatalogue()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SymbolLibrary(directory: directory)
        for _ in 0..<200 where library.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        let picker = IconPickerViewController(symbolName: "trash", library: library, onChange: { _ in }, onDone: {})
        _ = picker.view
        try #require(picker.sections.map(\.title) == ["Suggested", "Nature", "Weather", "More"])
        return picker
    }

    private func scroll(_ picker: IconPickerViewController, to y: CGFloat) {
        picker.scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
    }

    @Test func theFirstArrowAfterChoosingACategoryShowsItsFirstSymbol() async throws {
        let picker = try await largePicker()
        picker.categoryPopUp.selectItem(withTitle: "Weather")
        picker.chooseCategory()
        press(#selector(NSResponder.moveDown), in: picker)
        #expect(picker.cursor == IndexPath(item: 0, section: 2) && picker.nameLabel.stringValue == "b0")
        press(#selector(NSResponder.moveDown), in: picker)
        #expect(picker.cursor == IndexPath(item: SymbolGrid.columns, section: 2))
    }

    @Test func theCursorStaysWhenTheCatalogueLoads() async throws {
        let directory = try writeLargeCatalogue()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = SymbolLibrary(directory: directory)
        let picker = IconPickerViewController(
            symbolName: "trash", library: library, onChange: { self.changes.append($0) }, onDone: {}
        )
        _ = picker.view
        try #require(library.isLoading)
        for _ in 0..<40 where picker.nameLabel.stringValue != "star" { press(#selector(NSResponder.moveLeft), in: picker) }
        for _ in 0..<40 where picker.nameLabel.stringValue != "star" { press(#selector(NSResponder.moveRight), in: picker) }
        for _ in 0..<200 where picker.sections.count == 1 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(picker.sections.count == 4)
        press(#selector(NSResponder.insertNewline), in: picker)
        #expect(changes == ["star"])
    }

    @Test func arrowsStartFromWhatIsInView() async throws {
        let picker = try await largePicker()
        let grid = SymbolGrid(counts: picker.sections.map(\.names.count))
        let y = grid.top(of: 1) + SymbolGrid.cellSize * 10.5
        scroll(picker, to: y)
        press(#selector(NSResponder.moveUp), in: picker)
        #expect(picker.cursor == IndexPath(item: SymbolGrid.columns * 11, section: 1))
        #expect(picker.scrollView.contentView.bounds.minY == y)
        press(#selector(NSResponder.moveRight), in: picker)
        #expect(picker.cursor == IndexPath(item: SymbolGrid.columns * 11 + 1, section: 1))

        scroll(picker, to: 0)
        press(#selector(NSResponder.moveRight), in: picker)
        #expect(picker.sections[0].names == ["trash", "star"] && picker.cursor == IndexPath(item: 1, section: 0))
    }
}
