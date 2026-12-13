import Foundation

/// Only IDs survive dismissal. Deleting or expiring a pending clip invalidates
/// the sequence instead of silently shifting all subsequent fields by one.
struct PasteQueue {
    private(set) var pending: [UUID] = []
    private(set) var copyOnly = false
    var count: Int { pending.count }
    var isEmpty: Bool { pending.isEmpty }

    mutating func start(afterFirstOf clips: [Clip], copyOnly: Bool = false) {
        self.copyOnly = copyOnly
        pending = clips.dropFirst().map(\.id)
    }

    func isValid(in history: [Clip]) -> Bool {
        guard !isEmpty else { return true }
        let ids = Set(history.map(\.id))
        return pending.allSatisfy(ids.contains)
    }

    func next(in history: [Clip]) -> Clip? {
        guard let id = pending.first, isValid(in: history) else { return nil }
        return history.first { $0.id == id }
    }

    mutating func didWrite(_ id: UUID) {
        if pending.first == id { pending.removeFirst() }
    }
}

enum BatchFormat: Equatable {
    case text, files, individual

    init(_ clips: [Clip]) {
        if clips.allSatisfy({ $0.kind == .text || $0.kind == .link }) {
            self = .text
        } else if clips.allSatisfy({ $0.kind == .files })
                    && clips.reduce(0, { $0 + $1.paths.count }) <= Selection.fileLimit {
            self = .files
        } else {
            self = .individual
        }
    }
}
