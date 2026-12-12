import Foundation

enum ClipKind: String, Codable, CaseIterable {
    case text, link, image, files
}

struct Clip: Identifiable, Codable, Equatable {
    let id: UUID
    var date: Date
    var pinned: Bool
    let source: String
    let bundleID: String?
    let kind: ClipKind
    let text: String
    let imageData: Data?
    let paths: [String]

    init(
        kind: ClipKind, text: String = "", imageData: Data? = nil,
        paths: [String] = [], source: String = "", bundleID: String? = nil,
        date: Date = Date()
    ) {
        self.id = UUID()
        self.date = date
        self.pinned = false
        self.source = source
        self.bundleID = bundleID
        self.kind = kind
        self.text = text
        self.imageData = imageData
        self.paths = paths
    }

    var title: String {
        switch kind {
        case .text, .link:
            // Bound the work even for a megabyte of whitespace or combining marks.
            let prefix = String(text.unicodeScalars.prefix(512))
            for rawLine in prefix.split(whereSeparator: { $0.isNewline }) {
                let line = rawLine.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                if !line.isEmpty { return String(line.prefix(180)) }
            }
            return "Plain text"
        case .image:
            guard let imageData else { return "Image" }
            let size = ByteCountFormatter.string(fromByteCount: Int64(imageData.count), countStyle: .file)
            return "Image · \(size)"
        case .files:
            guard let first = paths.first else { return "Files" }
            let name = (first as NSString).lastPathComponent
            return paths.count == 1 ? name : "\(name) + \(paths.count - 1) more"
        }
    }

    func matches(_ query: String) -> Bool {
        query.split(whereSeparator: { $0.isWhitespace }).allSatisfy { token in
            let term = String(token)
            return source.localizedStandardContains(term)
                || kind.rawValue.localizedStandardContains(term)
                || text.localizedStandardContains(term)
                || paths.contains { $0.localizedStandardContains(term) }
        }
    }

    fileprivate func hasSamePayload(as other: Clip) -> Bool {
        // Preserve even canonically equivalent strings with different original bytes.
        kind == other.kind && text.utf8.elementsEqual(other.text.utf8)
            && imageData == other.imageData
            && paths.elementsEqual(other.paths) { $0.utf8.elementsEqual($1.utf8) }
    }

    fileprivate var payloadBytes: Int {
        text.utf8.count + (imageData?.count ?? 0) + paths.reduce(0) { $0 + $1.utf8.count }
    }
}

/// Newest first. Pins share the same sequence so recopying still updates recency.
struct History {
    static let maxPins = 25
    static let maxBytes = 50 * 1_024 * 1_024
    static let maxPinnedBytes = maxBytes / 2
    static let maxItems = 1_000

    private(set) var items: [Clip]

    init(items: [Clip] = []) {
        self.items = items
        trim(limit: Self.maxItems, days: 0)
    }

    mutating func insert(_ clip: Clip) {
        guard clip.payloadBytes <= Self.maxPinnedBytes else { return }
        var next = clip
        next.pinned = false
        if let index = items.firstIndex(where: { $0.hasSamePayload(as: clip) }) {
            let previous = items.remove(at: index)
            if previous.source == clip.source && previous.bundleID == clip.bundleID {
                next = previous
                next.date = clip.date
            }
            next.pinned = previous.pinned
        }
        items.insert(next, at: 0)
        trim(limit: Self.maxItems, days: 0)
    }

    func canPin(_ id: UUID) -> Bool {
        guard let clip = items.first(where: { $0.id == id }) else { return false }
        if clip.pinned { return true }
        let pins = items.lazy.filter(\.pinned)
        return pins.count < Self.maxPins
            && pins.reduce(clip.payloadBytes) { $0 + $1.payloadBytes } <= Self.maxPinnedBytes
    }

    mutating func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), canPin(id) else { return }
        items[index].pinned.toggle()
        trim(limit: Self.maxItems, days: 0)
    }

    mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    mutating func clear(keepingPinned: Bool) {
        items.removeAll { !keepingPinned || !$0.pinned }
    }

    /// Limits and expiration apply only to regular clips. Reserve space for pins
    /// first, even when the oldest clip in the sequence is a pinned image.
    mutating func trim(limit: Int, days: Int, now: Date = Date()) {
        let cutoff = days > 0 ? now.addingTimeInterval(-Double(days) * 86_400) : .distantPast
        var pinBytes = 0
        var pinCount = 0
        for index in items.indices where items[index].pinned {
            let size = items[index].payloadBytes
            if pinCount < Self.maxPins && pinBytes + size <= Self.maxPinnedBytes {
                pinCount += 1
                pinBytes += size
            } else {
                items[index].pinned = false
            }
        }
        var remaining = min(limit, Self.maxItems)
        var bytes = Self.maxBytes - pinBytes
        items.removeAll { clip in
            if clip.pinned { return false }
            guard remaining > 0, clip.date >= cutoff else { return true }
            let size = clip.payloadBytes
            guard size <= bytes else { return true }
            bytes -= size
            remaining -= 1
            return false
        }
    }
}
