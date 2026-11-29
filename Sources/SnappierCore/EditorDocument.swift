import Foundation

/// The Annotations on one Screenshot, with undo and redo. Every change is a
/// whole-list snapshot: lists are small, and it keeps undo trivially correct.
public struct EditorDocument: Sendable {
    public private(set) var annotations: [Annotation]
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []

    public init(annotations: [Annotation] = []) {
        self.annotations = annotations
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// True once anything has been changed since the document was opened.
    public var hasChanges: Bool { canUndo }

    public func annotation(withID id: UUID) -> Annotation? {
        annotations.first { $0.id == id }
    }

    /// Replaces the whole list as one undoable step. No-op if nothing changed.
    public mutating func apply(_ newAnnotations: [Annotation]) {
        guard newAnnotations != annotations else { return }
        undoStack.append(annotations)
        redoStack.removeAll()
        annotations = newAnnotations
    }

    /// Swaps the list without recording a step. For live previews during a
    /// drag; restore the starting list and `apply` the result to record it.
    public mutating func replaceWithoutHistory(_ newAnnotations: [Annotation]) {
        annotations = newAnnotations
    }

    public mutating func add(_ annotation: Annotation) {
        apply(annotations + [annotation])
    }

    /// Replaces the Annotation with the same id. No-op if it isn't there.
    public mutating func update(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        var copy = annotations
        copy[index] = annotation
        apply(copy)
    }

    public mutating func remove(id: UUID) {
        apply(annotations.filter { $0.id != id })
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
    }
}
