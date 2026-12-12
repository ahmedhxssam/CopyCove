import CryptoKit
import Foundation
import XCTest
@testable import CopyCove

final class HistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testRecopyRetainsPinUpdatesSourceAndMovesToFront() {
        var history = History()
        let first = Clip(kind: .text, text: "one", source: "Mail", date: now)
        history.insert(first)
        history.togglePin(first.id)
        history.insert(Clip(kind: .text, text: "two"))
        let recopy = Clip(kind: .text, text: "one", source: "Notes", date: now.addingTimeInterval(20))
        history.insert(recopy)
        XCTAssertEqual(history.items.map(\.text), ["one", "two"])
        XCTAssertEqual(history.items.first?.source, "Notes")
        XCTAssertEqual(history.items.first?.date, recopy.date)
        XCTAssertEqual(history.items.first?.pinned, true)
        history.insert(Clip(kind: .text, text: "one", source: "Notes"))
        XCTAssertEqual(history.items.first?.id, recopy.id)
    }

    func testExactTextAndFileOrderArePreserved() {
        var history = History()
        let examples = ["é", "e\u{301}", "é ", "é\n"]
        for text in examples { history.insert(Clip(kind: .text, text: text)) }
        XCTAssertEqual(history.items.count, examples.count)
        XCTAssertEqual(history.items.map { Array($0.text.utf8) }, examples.reversed().map { Array($0.utf8) })
        history.insert(Clip(kind: .files, paths: ["/a", "/b"]))
        history.insert(Clip(kind: .files, paths: ["/b", "/a"]))
        history.insert(Clip(kind: .files, paths: ["/a", "/b"]))
        XCTAssertEqual(history.items.count, examples.count + 2)
        XCTAssertEqual(history.items.first?.paths, ["/a", "/b"])
    }

    func testTitleAndSearchLeaveThePayloadUntouched() {
        let text = "   Café\n   menu   \n"
        let clip = Clip(kind: .text, text: text, source: "Notes")
        XCTAssertEqual(clip.title, "Café")
        XCTAssertEqual(Clip(kind: .text, text: "\n  \nTitle  here\nMore").title, "Title here")
        XCTAssertTrue(clip.matches(" NOTES  cafe\nmenu "))
        XCTAssertTrue(clip.matches(" \t  "))
        XCTAssertFalse(clip.matches("Notes lunch"))
        XCTAssertEqual(clip.text, text)
        let files = Clip(kind: .files, paths: ["/Docs/Report.pdf", "/Work/Budget.csv"])
        XCTAssertTrue(files.matches("report budget"))
        XCTAssertTrue(files.title.contains("Report.pdf"))
    }

    func testExpiryLimitsDeletionAndClear() {
        var history = History()
        let old = now.addingTimeInterval(-90_000)
        let pin = Clip(kind: .text, text: "pin", date: old)
        history.insert(pin)
        history.togglePin(pin.id)
        history.insert(Clip(kind: .text, text: "expired", date: old))
        history.insert(Clip(kind: .text, text: "edge", date: now.addingTimeInterval(-86_400)))
        history.insert(Clip(kind: .text, text: "new", date: now))
        history.trim(limit: 10, days: 1, now: now)
        XCTAssertEqual(history.items.map(\.text), ["new", "edge", "pin"])
        history.trim(limit: 1, days: 0, now: now)
        XCTAssertEqual(history.items.map(\.text), ["new", "pin"])
        history.clear(keepingPinned: true)
        XCTAssertEqual(history.items.map(\.id), [pin.id])
        history.remove(pin.id)
        XCTAssertTrue(history.items.isEmpty)
        history.insert(pin)
        history.togglePin(pin.id)
        history.clear(keepingPinned: false)
        XCTAssertTrue(history.items.isEmpty)
    }

    func testPinCapReservesSpaceForRecentClips() {
        var history = History()
        for n in 0...History.maxPins {
            let clip = Clip(kind: .text, text: String(n))
            history.insert(clip)
            XCTAssertEqual(history.canPin(clip.id), n < History.maxPins)
            history.togglePin(clip.id)
        }
        XCTAssertEqual(history.items.filter(\.pinned).count, History.maxPins)
        XCTAssertEqual(history.items.first?.pinned, false)
    }

    func testByteBudgetEvictsOldUnpinnedClipsFirst() {
        var history = History()
        let bytes = Data(repeating: 0x42, count: 11 * 1_024 * 1_024)
        for n in 1...5 {
            let clip = Clip(kind: .image, text: String(n), imageData: bytes)
            history.insert(clip)
            if n <= 2 { history.togglePin(clip.id) }
            if n == 3 { XCTAssertFalse(history.canPin(clip.id)) }
        }
        XCTAssertEqual(history.items.map(\.text), ["5", "4", "2", "1"])
        XCTAssertEqual(history.items.filter(\.pinned).map(\.text), ["2", "1"])
    }
}

final class VaultTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let key = SymmetricKey(size: .bits256)

    private func vault() -> Vault {
        Vault(directory: folder) { [key] _ in key }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    func testEncryptedRoundTripAndIncrementalWrites() throws {
        let store = vault()
        let sentinel = "private-clipboard-content-5aa6a4"
        var clip = Clip(kind: .text, text: sentinel, source: "Notes")
        let other = Clip(kind: .files, paths: ["/Reports/Quarter.pdf"])
        try store.save([clip, other])
        let payload = folder.appendingPathComponent(clip.id.uuidString + ".clip")
        let ciphertext = try Data(contentsOf: payload)
        XCTAssertNil(ciphertext.range(of: Data(sentinel.utf8)))
        let mode = try FileManager.default.attributesOfItem(atPath: payload.path)[.posixPermissions]
        XCTAssertEqual((mode as? NSNumber)?.intValue, 0o600)
        clip.pinned = true
        clip.date = clip.date.addingTimeInterval(200)
        try store.save([clip])
        XCTAssertEqual(try Data(contentsOf: payload), ciphertext)
        XCTAssertEqual(try vault().load(), [clip])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path + "/" + other.id.uuidString + ".clip"))
        try store.save([])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        try store.save([other])
        XCTAssertEqual(try vault().load(), [other])
    }

    func testWrongKeyAndUninitializedWriterCannotOverwrite() throws {
        let original = Clip(kind: .text, text: "preserve this")
        try vault().save([original])
        let locked = Vault(directory: folder) { _ in SymmetricKey(size: .bits256) }
        XCTAssertThrowsError(try locked.load())
        XCTAssertThrowsError(try locked.save([]))
        XCTAssertThrowsError(try vault().save([]))
        XCTAssertEqual(try vault().load(), [original])
    }

    func testDiscardInterruptedWriteAndKeepUnrelatedFiles() throws {
        let store = vault()
        let clip = Clip(kind: .text, text: "committed")
        try store.save([clip])
        let other = folder.appendingPathComponent("personal.tmp")
        let staging = folder.appendingPathComponent(UUID().uuidString + ".tmp")
        let orphan = folder.appendingPathComponent(UUID().uuidString + ".clip")
        for path in [other, staging, orphan] { try Data([0xFA]).write(to: path) }
        XCTAssertEqual(try store.load(), [clip])
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        try store.delete()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["personal.tmp"])
    }

    func testCorruptPayloadPreventsPartialLoadAndOverwrite() throws {
        let store = vault()
        let clip = Clip(kind: .image, imageData: Data([0xA5, 0xFF]))
        try store.save([Clip(kind: .text, text: "safe"), clip])
        let payload = folder.appendingPathComponent(clip.id.uuidString + ".clip")
        var modified = try Data(contentsOf: payload)
        modified[0] ^= 0x01
        try modified.write(to: payload)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save([Clip(kind: .text, text: "new")]))
        XCTAssertEqual(try Data(contentsOf: payload), modified)
        try store.delete()
        XCTAssertTrue(try store.load().isEmpty)
    }
}
