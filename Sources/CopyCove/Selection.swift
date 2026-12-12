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

struct Selection {
    var id: UUID?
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
        guard item.kind == .text || item.kind == .link else { return }
        if let index = batch.firstIndex(of: item.id) {
            batch.remove(at: index)
        } else {
            batch.append(item.id)
        }
    }

    mutating func resetBatch() { batch.removeAll() }

    func combined(in items: [Clip]) -> Clip? {
        guard !batch.isEmpty else { return nil }
        let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.text) })
        let parts = batch.compactMap { lookup[$0] }
        guard parts.count == batch.count else { return nil }
        return Clip(kind: .text, text: parts.joined(separator: "\n"), source: "CopyCove")
    }
}
