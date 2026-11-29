import Foundation
import SnappierCore

/// Keeps the text index up to date in the background: reads the text of new
/// and re-edited Screenshots one at a time, and forgets Captures that are gone.
@MainActor
final class TextIndexer {
    private let storeURL: URL
    private var index: TextIndex
    private var queue: [(url: URL, modified: Date)] = []
    private var worker: Task<Void, Never>?
    private var unsaved = 0

    /// Called after each Capture is read, so a search can widen.
    var onProgress: (@MainActor () -> Void)?

    init(storeURL: URL = TextIndex.defaultURL) {
        self.storeURL = storeURL
        index = TextIndex.load(from: storeURL)
    }

    /// How many Screenshots are still waiting to be read.
    var pendingCount: Int { queue.count + (worker == nil ? 0 : 1) }

    /// Matches the Library as it is now: prunes entries for missing files and
    /// queues Screenshots whose text isn't known yet, newest first.
    func update(with items: [CaptureItem]) {
        let names = Set(items.map(\.url.lastPathComponent))
        if index.prune(keeping: names) { save() }
        let queued = Set(queue.map(\.url))
        for item in items where item.kind == .screenshot && !queued.contains(item.url) {
            let modified = Self.modificationDate(of: item.url)
            if index.needsIndexing(fileNamed: item.url.lastPathComponent, modified: modified) {
                queue.append((item.url, modified))
            }
        }
        startIfNeeded()
    }

    /// The Captures whose text matches `query`, keeping `items`' order.
    func search(_ query: String, in items: [CaptureItem]) -> [CaptureItem] {
        let names = index.matches(query)
        return items.filter { names.contains($0.url.lastPathComponent) }
    }

    /// The text of a Screenshot: from the index when it is current, otherwise
    /// read now (and stored). Nil when the file can't be read.
    func text(for url: URL) async -> String? {
        let modified = Self.modificationDate(of: url)
        if let known = index.text(forFileNamed: url.lastPathComponent, modified: modified) { return known }
        do {
            guard let text = try await TextRecognition.text(inImageAt: url) else { return nil }
            index.set(text, forFileNamed: url.lastPathComponent, modified: modified)
            save()
            return text
        } catch {
            Log.history.error("Text recognition failed for \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func startIfNeeded() {
        guard worker == nil, !queue.isEmpty else { return }
        Log.history.info("Indexing text in \(self.queue.count, privacy: .public) Screenshot(s)")
        worker = Task(priority: .utility) { [weak self] in
            while let self, let next = self.dequeue() {
                let text: String
                do {
                    text = try await TextRecognition.text(inImageAt: next.url) ?? ""
                } catch {
                    // Store nothing; it's retried next time the Library changes.
                    Log.history.error("Text recognition failed for \(next.url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    continue
                }
                // The file may have been re-edited or deleted meanwhile.
                guard FileManager.default.fileExists(atPath: next.url.path),
                      Self.modificationDate(of: next.url) == next.modified else { continue }
                self.index.set(text, forFileNamed: next.url.lastPathComponent, modified: next.modified)
                self.unsaved += 1
                if self.unsaved >= 10 { self.save() }
                self.onProgress?()
            }
            guard let self else { return }
            self.worker = nil
            self.save()
            Log.history.info("Text index up to date (\(self.index.entries.count, privacy: .public) entries)")
            self.onProgress?()
        }
    }

    private func dequeue() -> (url: URL, modified: Date)? {
        queue.isEmpty ? nil : queue.removeFirst()
    }

    private func save() {
        unsaved = 0
        do {
            try index.save(to: storeURL)
        } catch {
            Log.history.error("Could not save the text index: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func modificationDate(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
