import Foundation

enum Scope: String, CaseIterable {
    case all = "All", pinned = "Pinned", text = "Text", link = "Links", image = "Images", files = "Files"

    func contains(_ item: Clip) -> Bool {
        switch self {
        case .all: return true
        case .pinned: return item.pinned
        case .text: return item.kind == .text
        case .link: return item.kind == .link
        case .image: return item.kind == .image
        case .files: return item.kind == .files
        }
    }
}

enum ClipSeparator: String, CaseIterable {
    case line = "New line", paragraph = "Blank line", space = "Space"
    case comma = "Comma", tab = "Tab", none = "None", custom = "Custom"

    var delimiter: String {
        switch self {
        case .line: return "\n"
        case .paragraph: return "\n\n"
        case .space: return " "
        case .comma: return ", "
        case .tab: return "\t"
        case .none, .custom: return ""
        }
    }
}

struct Selection {
    static let fileLimit = 256
    static let customLimit = 64

    var id: UUID?
    var separator: ClipSeparator = .line
    var customSeparator = ""
    var delimiter: String { separator == .custom ? customSeparator : separator.delimiter }
    private(set) var batch: [UUID] = []

    mutating func reconcile(with results: [Clip], all: [Clip]) {
        let existing = Set(all.map(\.id))
        batch.removeAll { !existing.contains($0) }
        if !results.contains(where: { $0.id == id }) { id = results.first?.id }
    }

    mutating func move(_ amount: Int, in results: [Clip]) {
        guard !results.isEmpty else { id = nil; return }
        let position = results.firstIndex(where: { $0.id == id }) ?? 0
        id = results[min(max(0, position + amount), results.count - 1)].id
    }

    mutating func toggle(_ item: Clip) {
        if let index = batch.firstIndex(of: item.id) {
            batch.remove(at: index)
        } else {
            batch.append(item.id)
        }
    }

    mutating func moveInBatch(_ id: UUID, by offset: Int) {
        guard let index = batch.firstIndex(of: id), offset != 0,
              offset >= -index, offset < batch.count - index else { return }
        batch.remove(at: index)
        batch.insert(id, at: index + offset)
    }

    mutating func reverseBatch() { batch.reverse() }
    mutating func removeLast() { _ = batch.popLast() }
    mutating func resetBatch() { batch.removeAll() }

    /// Resolve against the full history, never a filtered screen. If a clip
    /// vanished before reconciliation, don't send a partial sequence.
    func ordered(in items: [Clip]) -> [Clip] {
        guard !batch.isEmpty else { return [] }
        let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let clips = batch.compactMap { lookup[$0] }
        return clips.count == batch.count ? clips : []
    }

    func combined(in items: [Clip]) -> Clip? {
        let clips = ordered(in: items)
        guard let first = clips.first else { return nil }
        switch first.kind {
        case .text, .link:
            guard clips.allSatisfy({ $0.kind == .text || $0.kind == .link }) else { return nil }
            if clips.count == 1 { return first }
            guard delimiter.utf8.count <= Self.customLimit else { return nil }
            let text = clips.map(\.text).joined(separator: delimiter)
            return Clip(kind: .text, text: text, source: "CopyCove")
        case .files:
            var paths: [String] = []
            for clip in clips {
                guard clip.kind == .files, !clip.paths.isEmpty,
                      clip.paths.count <= Self.fileLimit - paths.count else { return nil }
                paths.append(contentsOf: clip.paths)
            }
            return clips.count == 1 ? first : Clip(kind: .files, paths: paths, source: "CopyCove")
        case .image:
            return clips.count == 1 ? first : nil
        }
    }
}
