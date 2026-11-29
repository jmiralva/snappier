import Foundation

/// The text found in each Capture, so History can search it. Entries are
/// keyed by file name and remember the file's modification date, so a
/// re-edited Capture is read again. Stored as JSON outside the Library.
public struct TextIndex: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public var modified: Date
        public var text: String

        public init(modified: Date, text: String) {
            self.modified = modified
            self.text = text
        }
    }

    public static let currentVersion = 1

    public var version = TextIndex.currentVersion
    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    /// The stored text, if it was read from the file as it is now.
    public func text(forFileNamed name: String, modified: Date) -> String? {
        // Allow for rounding through JSON.
        guard let entry = entries[name], abs(entry.modified.timeIntervalSince(modified)) < 0.001 else { return nil }
        return entry.text
    }

    public func needsIndexing(fileNamed name: String, modified: Date) -> Bool {
        text(forFileNamed: name, modified: modified) == nil
    }

    public mutating func set(_ text: String, forFileNamed name: String, modified: Date) {
        entries[name] = Entry(modified: modified, text: text)
    }

    /// Drops entries for files that are gone. Returns whether anything changed.
    @discardableResult
    public mutating func prune(keeping names: Set<String>) -> Bool {
        let before = entries.count
        entries = entries.filter { names.contains($0.key) }
        return entries.count != before
    }

    /// The file names whose text contains every word of `query`, ignoring
    /// case and accents. An empty query matches nothing.
    public func matches(_ query: String) -> Set<String> {
        let words = Self.words(in: query)
        guard !words.isEmpty else { return [] }
        return Set(entries.compactMap { name, entry in
            let haystack = Self.fold(entry.text)
            return words.allSatisfy(haystack.contains) ? name : nil
        })
    }

    static func words(in query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    // MARK: Storage

    /// `~/Library/Application Support/Snappier/TextIndex.json`
    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Snappier", isDirectory: true)
            .appendingPathComponent("TextIndex.json")
    }

    /// The saved index, or an empty one when there is none or it can't be read
    /// (it is rebuilt from the Library either way).
    public static func load(from url: URL = defaultURL) -> TextIndex {
        guard let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(TextIndex.self, from: data),
              index.version == currentVersion else { return TextIndex() }
        return index
    }

    public func save(to url: URL = TextIndex.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
    }
}

extension TextIndex {
    private enum CodingKeys: String, CodingKey { case version, entries }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        entries = try container.decode([String: Entry].self, forKey: .entries)
    }
}
