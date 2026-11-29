import CoreGraphics
import Foundation

/// History actions that have a key.
public enum HistoryAction: String, CaseIterable, Codable, Sendable {
    case edit, copy, trash
    /// Keep a Capture from auto-delete, or stop keeping it.
    case keep
    case toggleSelection, selectAll, trashSelected, paste
    /// Focuses the search field.
    case find
}

extension Keymap where Action == HistoryAction {
    /// The defaults from the spec.
    public static let historyDefaults = Keymap([
        .edit: KeyCombo("e"),
        .copy: KeyCombo("c"),
        .trash: KeyCombo("d"),
        .keep: KeyCombo("k"),
        .toggleSelection: KeyCombo(KeyCombo.Named.space),
        .selectAll: KeyCombo("a", .command),
        .trashSelected: KeyCombo("d", .command),
        .paste: KeyCombo("v", .command),
        .find: KeyCombo("f", .command),
    ])
}

/// Where everything sits in the History grid: 3 thumbnails per row under
/// date headers. All values in points, top-left origin.
public struct HistoryLayout: Sendable {
    public struct Metrics: Sendable {
        public var columns = 3
        public var inset: CGFloat = 12
        public var spacing: CGFloat = 8
        public var headerHeight: CGFloat = 26
        public var thumbnailAspect: CGFloat = 0.66
        public var captionHeight: CGFloat = 16
        public init() {}
    }

    public struct Section: Sendable {
        public let group: HistoryGroup
        public let headerRect: CGRect
        public let cells: [Cell]
    }

    public struct Cell: Sendable {
        public let item: CaptureItem
        /// The whole cell, thumbnail plus caption.
        public let rect: CGRect
        public let thumbnailRect: CGRect
    }

    public let sections: [Section]
    public let height: CGFloat

    public init(width: CGFloat, groups: [(HistoryGroup, [CaptureItem])], metrics: Metrics = Metrics()) {
        let columns = max(1, metrics.columns)
        let cellWidth = max(1, (width - 2 * metrics.inset - CGFloat(columns - 1) * metrics.spacing) / CGFloat(columns))
        let thumbHeight = (cellWidth * metrics.thumbnailAspect).rounded()
        let cellHeight = thumbHeight + metrics.captionHeight
        var y: CGFloat = 4
        var sections: [Section] = []
        for (group, items) in groups where !items.isEmpty {
            let header = CGRect(x: metrics.inset, y: y, width: width - 2 * metrics.inset, height: metrics.headerHeight)
            y = header.maxY
            var cells: [Cell] = []
            for (index, item) in items.enumerated() {
                let column = index % columns
                let row = index / columns
                let x = metrics.inset + CGFloat(column) * (cellWidth + metrics.spacing)
                let cellY = y + CGFloat(row) * (cellHeight + metrics.spacing)
                let rect = CGRect(x: x.rounded(), y: cellY, width: cellWidth.rounded(.down), height: cellHeight)
                cells.append(Cell(item: item, rect: rect, thumbnailRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: thumbHeight)))
            }
            let rows = (items.count + columns - 1) / columns
            y += CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * metrics.spacing + metrics.spacing
            sections.append(Section(group: group, headerRect: header, cells: cells))
        }
        self.sections = sections
        self.height = y + metrics.inset / 2
    }

    public var cells: [Cell] { sections.flatMap(\.cells) }

    /// The Capture whose cell contains the point.
    public func item(at point: CGPoint) -> CaptureItem? {
        cells.first { $0.rect.contains(point) }?.item
    }

    public func cell(for url: URL) -> Cell? {
        cells.first { $0.item.url == url }
    }
}

/// Which Captures are selected in History. Selection only refers to Captures
/// that still exist: `prune` drops any that the Library no longer lists.
public struct HistorySelection: Sendable, Equatable {
    public private(set) var urls: Set<URL> = []

    public init() {}

    public var isEmpty: Bool { urls.isEmpty }
    public func contains(_ url: URL) -> Bool { urls.contains(url) }

    public mutating func toggle(_ url: URL) {
        if urls.contains(url) { urls.remove(url) } else { urls.insert(url) }
    }

    public mutating func selectAll(_ items: [CaptureItem]) {
        urls = Set(items.map(\.url))
    }

    public mutating func clear() { urls.removeAll() }

    public mutating func prune(keeping items: [CaptureItem]) {
        urls.formIntersection(items.map(\.url))
    }

    /// The selected Captures in display order.
    public func ordered(in items: [CaptureItem]) -> [URL] {
        items.map(\.url).filter(urls.contains)
    }
}
