import Foundation

/// Calls back when files are added to, removed from, or renamed in the
/// Library folder. Changes are coalesced: a burst of writes (a save, a
/// Companion file, an atomic replace) produces one callback.
@MainActor
final class LibraryWatcher {
    private static let debounce: Duration = .milliseconds(150)

    private let folder: URL
    private let onChange: @MainActor () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: Task<Void, Never>?

    init(folder: URL, onChange: @escaping @MainActor () -> Void) {
        self.folder = folder
        self.onChange = onChange
    }

    func start() {
        guard source == nil else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            Log.history.error("Could not watch \(self.folder.path, privacy: .public): errno \(errno, privacy: .public)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend], queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            let events = source?.data ?? []
            MainActor.assumeIsolated {
                guard let self else { return }
                if !events.isDisjoint(with: [.delete, .rename]) {
                    // The folder itself moved or vanished: watch whatever is at the path now.
                    self.stop()
                    self.start()
                }
                self.schedule()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
        pending?.cancel()
        pending = nil
    }

    private func schedule() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            self?.onChange()
        }
    }
}
