import CryptoKit
import Foundation
import XCTest
@testable import CopyCove

final class UpdateInstallerTests: XCTestCase {
    func testRejectsAnyArbitraryTargetOrArchiveBeforeExtraction() throws {
        let release = CopyCoveRelease(version: "1.3.0", digest: String(repeating: "a", count: 64),
                                     size: 10, commit: String(repeating: "b", count: 40))
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("CopyCove.app")
        XCTAssertThrowsError(try PreparedUpdate.prepare(Data(), release: release, current: "1.2.0", target: outside))
        XCTAssertThrowsError(try PreparedUpdate.stage(Data(), release: release, current: "1.2.0", target: outside))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outside.path))
    }

    /// Run again from CI after packaging, with a real universal ZIP and a
    /// disposable, signed older-version bundle. Never target the installed app.
    func testPackagedUpgradePreservesEncryptedHistory() throws {
        guard let archive = ProcessInfo.processInfo.environment["COPYCOVE_UPDATE_TEST_ZIP"] else {
            throw XCTSkip("Requires the packaged ZIP. The packaging job runs this test separately.")
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CopyCove Update \(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let target = dir.appendingPathComponent("CopyCove.app")
        let plist = target.appendingPathComponent("Contents/Info.plist")
        func run(_ path: String, _ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            try p.run()
            p.waitUntilExit()
            XCTAssertEqual(p.terminationStatus, 0)
        }
        func version() throws -> String {
            let fields = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist),
                        format: nil) as? [String: Any]
            return try XCTUnwrap(fields?["CFBundleShortVersionString"] as? String)
        }
        try run("/usr/bin/ditto", ["-x", "-k", archive, dir.path])
        let new = try version()
        let old = "1.2.0"
        for field in ["CFBundleVersion", "CFBundleShortVersionString"] {
            try run("/usr/bin/plutil", ["-replace", field, "-string", old, plist.path])
        }
        try run("/usr/bin/codesign", ["--force", "--sign", "-", "--timestamp=none", target.path])
        let key = SymmetricKey(size: .bits256)
        let history = dir.appendingPathComponent("Application Support/CopyCove/History")
        var pin = Clip(kind: .text, text: "Keep this pin")
        pin.pinned = true
        let clips = [pin, Clip(kind: .text, text: "Also keep this clip")]
        try Vault(directory: history) { _ in key }.save(clips)
        let data = try Data(contentsOf: URL(fileURLWithPath: archive))
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        func release(_ version: String) -> CopyCoveRelease {
            CopyCoveRelease(version: version, digest: digest, size: data.count, commit: String(repeating: "a", count: 40))
        }
        XCTAssertThrowsError(try PreparedUpdate.stage(data, release: release(old), current: old, target: target))
        XCTAssertThrowsError(try PreparedUpdate.stage(data, release: release("90.0.0"), current: old, target: target))
        XCTAssertEqual(try version(), old)
        let update = try PreparedUpdate.stage(data, release: release(new), current: old, target: target)
        XCTAssertEqual(try version(), old)
        try update.install()
        XCTAssertThrowsError(try update.install())
        XCTAssertEqual(try version(), new)
        XCTAssertNotNil(try target.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        try run("/usr/bin/codesign", ["--verify", "--strict", target.path])
        let restored = try Vault(directory: history) { _ in key }.load()
        XCTAssertEqual(restored, clips)
    }
}
