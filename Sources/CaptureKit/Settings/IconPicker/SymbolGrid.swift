import AppKit

struct SymbolGrid {
    enum Move { case up, down, left, right }

    static let columns = 8
    static let cellSize: CGFloat = 44
    static let sideInset: CGFloat = 12
    static let headerHeight: CGFloat = 34
    static let bottomInset: CGFloat = 8
    static let width = CGFloat(columns) * cellSize + sideInset * 2

    let counts: [Int]
    private let tops: [CGFloat]
    let height: CGFloat

    init(counts: [Int]) {
        self.counts = counts
        var tops: [CGFloat] = []
        var y: CGFloat = 0
        for (section, count) in counts.enumerated() {
            if section > 0 { y += Self.headerHeight }
            tops.append(y)
            y += CGFloat(Self.rows(count)) * Self.cellSize
        }
        self.tops = tops
        height = y + Self.bottomInset
    }

    func top(of section: Int) -> CGFloat { tops[section] }

    func frame(of path: IndexPath) -> NSRect {
        NSRect(
            x: Self.sideInset + CGFloat(path.item % Self.columns) * Self.cellSize,
            y: tops[path.section] + CGFloat(path.item / Self.columns) * Self.cellSize,
            width: Self.cellSize, height: Self.cellSize
        )
    }

    func headerFrame(of section: Int) -> NSRect? {
        guard section > 0 else { return nil }
        return NSRect(x: 0, y: tops[section] - Self.headerHeight, width: Self.width, height: Self.headerHeight)
    }

    func section(at y: CGFloat) -> Int {
        max(0, (tops.firstIndex { $0 > y } ?? tops.count) - 1)
    }

    func path(at point: NSPoint) -> IndexPath? {
        guard !counts.isEmpty, point.y >= 0 else { return nil }
        let section = section(at: point.y)
        let column = Int(((point.x - Self.sideInset) / Self.cellSize).rounded(.down))
        let row = Int(((point.y - tops[section]) / Self.cellSize).rounded(.down))
        let item = row * Self.columns + column
        guard (0..<Self.columns).contains(column), item < counts[section] else { return nil }
        return IndexPath(item: item, section: section)
    }

    func paths(in rect: NSRect) -> [IndexPath] {
        guard !counts.isEmpty else { return [] }
        return (section(at: rect.minY)...section(at: rect.maxY)).flatMap { section -> [IndexPath] in
            let first = max(0, Int((rect.minY - tops[section]) / Self.cellSize)) * Self.columns
            let last = min(counts[section], (Int((rect.maxY - tops[section]) / Self.cellSize) + 1) * Self.columns)
            return first < last ? (first..<last).map { IndexPath(item: $0, section: section) } : []
        }
    }

    func path(from path: IndexPath, moving move: Move) -> IndexPath {
        let (section, item) = (path.section, path.item)
        let column = item % Self.columns
        switch move {
        case .left:
            if item > 0 { return IndexPath(item: item - 1, section: section) }
            return section > 0 ? IndexPath(item: counts[section - 1] - 1, section: section - 1) : path
        case .right:
            if item + 1 < counts[section] { return IndexPath(item: item + 1, section: section) }
            return section + 1 < counts.count ? IndexPath(item: 0, section: section + 1) : path
        case .up:
            if item >= Self.columns { return IndexPath(item: item - Self.columns, section: section) }
            guard section > 0 else { return path }
            let above = (Self.rows(counts[section - 1]) - 1) * Self.columns + column
            return IndexPath(item: min(above, counts[section - 1] - 1), section: section - 1)
        case .down:
            if item / Self.columns + 1 < Self.rows(counts[section]) {
                return IndexPath(item: min(item + Self.columns, counts[section] - 1), section: section)
            }
            guard section + 1 < counts.count else { return path }
            return IndexPath(item: min(column, counts[section + 1] - 1), section: section + 1)
        }
    }

    private static func rows(_ count: Int) -> Int { (count + columns - 1) / columns }
}

final class SymbolGridLayout: NSCollectionViewLayout {
    var grid = SymbolGrid(counts: []) {
        didSet { invalidateLayout() }
    }

    override var collectionViewContentSize: NSSize {
        NSSize(width: SymbolGrid.width, height: grid.height)
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        let headers = grid.counts.indices.filter { grid.headerFrame(of: $0)?.intersects(rect) == true }
        return grid.paths(in: rect).compactMap(layoutAttributesForItem) + headers.compactMap {
            layoutAttributesForSupplementaryView(
                ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: $0)
            )
        }
    }

    override func layoutAttributesForItem(at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: path)
        attributes.frame = grid.frame(of: path)
        return attributes
    }

    override func layoutAttributesForSupplementaryView(
        ofKind kind: NSCollectionView.SupplementaryElementKind, at path: IndexPath
    ) -> NSCollectionViewLayoutAttributes? {
        guard let frame = grid.headerFrame(of: path.section) else { return nil }
        let attributes = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: kind, with: path)
        attributes.frame = frame
        return attributes
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool { false }
}
