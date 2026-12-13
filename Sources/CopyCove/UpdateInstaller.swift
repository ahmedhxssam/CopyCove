import CoreServices
import CryptoKit
import Darwin
import Foundation

/// Only a verified ZIP from UpdateSource reaches this code. No shell commands,
/// privileged helper, clipboard access or writes to the history directory.
final class PreparedUpdate {
    enum Failure: LocalizedError {
        case location, verification, changed, blocked
        var errorDescription: String? {
            switch self {
            case .location: return "Update the copy in Applications. If it is read-only, use the DMG and choose Replace."
            case .verification: return "CopyCove could not verify this update. Your app is unchanged."
            case .changed: return "The installed copy changed. Reopen CopyCove and check again."
            case .blocked: return "macOS prevented replacement. Quit CopyCove and update with the DMG."
            }
        }
    }

    let version: String
    private let currentVersion: String
    private let target: URL
    private let staging: URL
    private let inode: ino_t
    private var candidate: URL { staging.appendingPathComponent("CopyCove.app") }
    private var finished = false

    private init(_ version: String, current: String, target: URL, staging: URL, inode: ino_t) {
        self.version = version
        currentVersion = current
        self.target = target
        self.staging = staging
        self.inode = inode
    }

    deinit { try? FileManager.default.removeItem(at: staging) }

    static func prepare(_ data: Data, release: CopyCoveRelease, current: String,
                        target: URL = Bundle.main.bundleURL) throws -> PreparedUpdate {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent().standardizedFileURL
        let allowed = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                       fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
        guard allowed.contains(where: { $0.standardizedFileURL.path == parent.path }),
              target.resolvingSymlinksInPath().path == target.standardizedFileURL.path else {
            throw Failure.location
        }
        return try stage(data, release: release, current: current, target: target)
    }

    // Exposed internally so the packaging test can swap two synthetic installs
    // in a private temporary directory, without using /Applications.
    static func stage(_ data: Data, release: CopyCoveRelease, current: String,
                      target: URL) throws -> PreparedUpdate {
        guard release.isNewer(than: current), data.count == release.size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == release.digest
        else { throw Failure.verification }
        let original = try identify(target, version: current)
        let fm = FileManager.default
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                appropriateFor: target, create: true)
        let update = PreparedUpdate(release.version, current: current, target: target,
                                    staging: folder, inode: original)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let zip = folder.appendingPathComponent("CopyCove.zip")
        try data.write(to: zip, options: .withoutOverwriting)
        try quarantine(zip, release: release)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
        try quarantine(update.candidate, release: release)
        try update.checkCandidate()
        return update
    }

    /// Called on explicit approval. Both paths are on the same volume.
    /// A failed atomic swap leaves the installed copy in place.
    func install() throws {
        guard !finished else { throw Failure.changed }
        try checkCandidate()
        guard try Self.identify(target, version: currentVersion) == inode else { throw Failure.changed }
        guard renamex_np(candidate.path, target.path, UInt32(RENAME_SWAP)) == 0 else { throw Failure.blocked }
        finished = true
    }

    private func checkCandidate() throws {
        _ = try Self.identify(candidate, version: version)
        guard try candidate.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil
        else { throw Failure.verification }
    }

    private static func identify(_ url: URL, version: String) throws -> ino_t {
        var entry = stat()
        guard url.lastPathComponent == "CopyCove.app", lstat(url.path, &entry) == 0,
              entry.st_mode & S_IFMT == S_IFDIR, entry.st_uid == getuid(),
              let plist = try PropertyListSerialization.propertyList(
                from: Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
                options: [], format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == "com.ahmedhxssam.CopyCove",
              plist["CFBundleShortVersionString"] as? String == version,
              plist["CFBundleVersion"] as? String == version,
              plist["CFBundleExecutable"] as? String == "CopyCove",
              FileManager.default.isExecutableFile(atPath: url.appendingPathComponent("Contents/MacOS/CopyCove").path)
        else { throw Failure.verification }
        try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", "--all-architectures", url.path])
        return entry.st_ino
    }

    private static func quarantine(_ file: URL, release: CopyCoveRelease) throws {
        // Preserve normal first-open checks, including on files written by
        // an app without LSFileQuarantineEnabled.
        var item = file
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineOriginURLKey as String: release.notesURL,
            kLSQuarantineDataURLKey as String: release.downloadURL,
            kLSQuarantineTimeStampKey as String: Date()
        ]
        try item.setResourceValues(values)
    }

    private static func run(_ executable: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw Failure.verification
        }
    }
}
