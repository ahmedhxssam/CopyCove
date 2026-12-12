import CryptoKit
import Darwin
import Foundation
import Security

/// Use a single instance from one serial queue. Each immutable payload is
/// encrypted once. Only the small, ordered index changes on pin or recopy.
final class Vault {
    private struct Entry: Codable {
        let id: UUID
        let date: Date
        let pinned: Bool
    }

    private enum Failure: LocalizedError {
        case unreadable, keychain(OSStatus), invalidKey, invalidDirectory

        var errorDescription: String? {
            switch self {
            case .unreadable:
                return "CopyCove could not verify saved history. The original files were preserved."
            case .keychain(let status):
                return "CopyCove could not access the history key in Keychain (\(status))."
            case .invalidKey:
                return "The history key is missing or invalid."
            case .invalidDirectory:
                return "CopyCove could not open its private history folder."
            }
        }
    }

    private enum State {
        case initial
        case blocked
        case ready(Set<UUID>)
    }

    private let directory: URL
    private let keyProvider: (Bool) throws -> SymmetricKey
    private var cachedKey: SymmetricKey?
    private var state: State = .initial
    private var files = Set<UUID>()
    private let indexName = "index.ccv"

    convenience init() {
        let folder = URL.applicationSupportDirectory
            .appendingPathComponent("CopyCove/History", isDirectory: true)
        self.init(directory: folder, keyProvider: Vault.keychainKey)
    }

    init(directory: URL, keyProvider: @escaping (Bool) throws -> SymmetricKey) {
        self.directory = directory
        self.keyProvider = keyProvider
    }

    func load() throws -> [Clip] {
        // Re-enable saves only after the entire previous snapshot authenticates.
        state = .blocked
        cachedKey = nil
        try prepareDirectory()
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        // An interrupted rename can leave an encrypted staging file behind.
        for name in names where name.hasSuffix(".tmp") && UUID(uuidString: String(name.dropLast(4))) != nil {
            try removeFile(name)
        }
        files = Set(names.compactMap { name in
            guard name.hasSuffix(".clip") else { return nil }
            return UUID(uuidString: String(name.dropLast(5)))
        })
        guard names.contains(indexName) else {
            guard files.isEmpty else { throw Failure.unreadable }
            state = .ready([])
            return []
        }

        let key = try keyProvider(false)
        let index: [Entry] = try read(indexName, key: key)
        let ids = Set(index.map(\.id))
        guard ids.count == index.count, ids.count <= History.maxItems + History.maxPins,
              ids.isSubset(of: files) else { throw Failure.unreadable }

        let clips = try index.map { entry -> Clip in
            var clip: Clip = try read(filename(entry.id), key: key)
            guard clip.id == entry.id else { throw Failure.unreadable }
            clip.date = entry.date
            clip.pinned = entry.pinned
            return clip
        }
        try discardFiles(except: ids)
        cachedKey = key
        state = .ready(ids)
        return clips
    }

    func save(_ clips: [Clip]) throws {
        if case .initial = state {
            // First writes are valid on a new installation only.
            guard try load().isEmpty else {
                state = .blocked
                throw Failure.unreadable
            }
        }
        guard case .ready(let committed) = state else { throw Failure.unreadable }
        if clips.isEmpty {
            try delete()
            return
        }
        let ids = Set(clips.map(\.id))
        guard ids.count == clips.count, ids.count <= History.maxItems + History.maxPins else {
            throw Failure.unreadable
        }
        let key = try cachedKey ?? keyProvider(true)
        cachedKey = key
        if committed.isEmpty {
            try prepareDirectory()
            // A crash during the first batch leaves a valid, empty snapshot.
            try write([Entry](), name: indexName, key: key)
        }
        do {
            for clip in clips where !committed.contains(clip.id) {
                try write(clip, name: filename(clip.id), key: key)
                files.insert(clip.id)
            }
            let index = clips.map { Entry(id: $0.id, date: $0.date, pinned: $0.pinned) }
            try write(index, name: indexName, key: key)
        } catch {
            try? discardFiles(except: committed)
            throw error
        }
        state = .ready(ids)
        try discardFiles(except: ids)
    }

    /// Explicit deletion also works when Keychain access is unavailable.
    func delete() throws {
        state = .blocked
        cachedKey = nil
        try prepareDirectory()
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        for name in names {
            let path = name as NSString
            let isPayload = ["clip", "tmp"].contains(path.pathExtension)
                && UUID(uuidString: path.deletingPathExtension) != nil
            if name == indexName || isPayload { try removeFile(name) }
        }
        // Never remove unrelated files that someone placed in the same folder.
        if Darwin.rmdir(directory.path) != 0 && errno != ENOTEMPTY {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        files.removeAll()
        state = .ready([])
    }

    private func prepareDirectory() throws {
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: attributes)
        let metadata = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard metadata.isDirectory == true, metadata.isSymbolicLink != true else {
            throw Failure.invalidDirectory
        }
        try FileManager.default.setAttributes(attributes, ofItemAtPath: directory.path)
    }

    private func filename(_ id: UUID) -> String { id.uuidString + ".clip" }

    private func removeFile(_ name: String) throws {
        let path = directory.appendingPathComponent(name).path
        if Darwin.unlink(path) != 0 && errno != ENOENT {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func discardFiles(except keep: Set<UUID>) throws {
        for id in files.subtracting(keep) {
            try removeFile(filename(id))
            files.remove(id)
        }
    }

    private func read<T: Decodable>(_ name: String, key: SymmetricKey) throws -> T {
        let url = directory.appendingPathComponent(name)
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard metadata.isRegularFile == true, let size = metadata.fileSize, size <= History.maxBytes else {
            throw Failure.unreadable
        }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let plaintext = try AES.GCM.open(box, using: key, authenticating: context(name))
        return try PropertyListDecoder().decode(T.self, from: plaintext)
    }

    private func write<T: Encodable>(_ value: T, name: String, key: SymmetricKey) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(value)
        let box = try AES.GCM.seal(data, using: key, authenticating: context(name))
        guard let encrypted = box.combined else { throw Failure.unreadable }

        // No fallible work after committing the rename: the caller can safely
        // discard newly written payloads if an index write fails.
        let temporary = directory.appendingPathComponent(UUID().uuidString + ".tmp")
        let target = directory.appendingPathComponent(name)
        try encrypted.write(to: temporary, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        guard Darwin.rename(temporary.path, target.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    // Bind each ciphertext to both its role and format version.
    private func context(_ name: String) -> Data { Data("CopyCove.v1.\(name)".utf8) }

    private static func keychainKey(create: Bool) throws -> SymmetricKey {
        // The local login keychain supports ad hoc builds without an entitlement.
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.ahmedhxssam.CopyCove",
            kSecAttrAccount as String: "history-v1"
        ]
        var request = match
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecSuccess {
            guard let bytes = result as? Data, bytes.count == 32 else { throw Failure.invalidKey }
            return SymmetricKey(data: bytes)
        }
        guard status == errSecItemNotFound else { throw Failure.keychain(status) }
        guard create else { throw Failure.invalidKey }
        let key = SymmetricKey(size: .bits256)
        var item = match
        item[kSecAttrLabel as String] = "CopyCove history"
        item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure.keychain(added) }
        return key
    }
}
