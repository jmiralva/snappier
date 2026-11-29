import CoreGraphics
import Foundation

/// The Annotations and Crop on one Screenshot, with undo and redo. Every
/// change is a whole-state snapshot: states are small, and it keeps undo
/// trivially correct.
public struct EditorDocument: Sendable {
    public struct State: Equatable, Sendable {
        public var annotations: [Annotation]
        /// The part of the Original that's kept, in image pixels. Nil keeps it all.
        public var crop: CGRect?
    }

    public private(set) var state: State
    private var undoStack: [State] = []
    private var redoStack: [State] = []

    public init(annotations: [Annotation] = [], crop: CGRect? = nil) {
        state = State(annotations: annotations, crop: crop)
    }

    public var annotations: [Annotation] { state.annotations }
    public var crop: CGRect? { state.crop }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// True once anything has been changed since the document was opened.
    public var hasChanges: Bool { canUndo }

    public func annotation(withID id: UUID) -> Annotation? {
        annotations.first { $0.id == id }
    }

    private mutating func apply(_ newState: State) {
        guard newState != state else { return }
        undoStack.append(state)
        redoStack.removeAll()
        state = newState
    }

    /// Replaces the whole list as one undoable step. No-op if nothing changed.
    public mutating func apply(_ newAnnotations: [Annotation]) {
        apply(State(annotations: newAnnotations, crop: state.crop))
    }

    /// Swaps the list without recording a step. For live previews during a
    /// drag; restore the starting list and `apply` the result to record it.
    public mutating func replaceWithoutHistory(_ newAnnotations: [Annotation]) {
        state.annotations = newAnnotations
    }

    /// Sets the Crop as one undoable step. A crop covering the whole image
    /// (or nothing usable) clears it.
    public mutating func setCrop(_ rect: CGRect?, imageSize: CGSize) {
        apply(State(annotations: state.annotations, crop: Self.normalizedCrop(rect, imageSize: imageSize)))
    }

    /// Live Crop preview during a drag, without recording a step.
    public mutating func replaceCropWithoutHistory(_ rect: CGRect?) {
        state.crop = rect
    }

    /// Clamped to the image and rounded to whole pixels; nil when it would
    /// keep everything or is too small to be meant.
    public static func normalizedCrop(_ rect: CGRect?, imageSize: CGSize) -> CGRect? {
        guard let rect else { return nil }
        let bounds = CGRect(origin: .zero, size: imageSize)
        let clamped = rect.standardized.integral.intersection(bounds)
        guard !clamped.isNull, clamped.width >= 4, clamped.height >= 4, clamped != bounds else { return nil }
        return clamped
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
        redoStack.append(state)
        state = previous
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(state)
        state = next
    }
}
