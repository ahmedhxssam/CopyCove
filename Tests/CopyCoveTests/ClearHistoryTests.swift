import AppKit
import CryptoKit
import XCTest
@testable import CopyCove

private final class LocalQueueBinding: QueueShortcutBinding {
    var onPress: (() -> Void)?
    func registerForQueue() -> Bool { true }
    func unregister() {}
}

final class ClearHistoryTests: XCTestCase {
    // Exercise the real asynchronous load, save and shutdown paths. Every
    // destructive operation is confined to a private, disposable directory.
    @MainActor
    private func exercise(locked: Bool = false, _ action: (LibraryModel, NSPasteboard) -> Void)
        async throws -> (model: LibraryModel, saved: [Clip]) {
        let suite = "CopyCoveTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let board = NSPasteboard.withUniqueName()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let key = SymmetricKey(size: .bits256)
        var pin = Clip(kind: .text, text: "Pinned")
        pin.pinned = true
        let original = [pin, Clip(kind: .text, text: "Recent")]
        let writer = Vault(directory: folder) { _ in key }
        try writer.save(original)
        let vault = Vault(directory: folder) { _ in
            if locked { throw CocoaError(.fileReadNoPermission) }
            return key
        }
        let monitor = PasteboardMonitor(pasteboard: board) { ("Test", nil) }
        let model = LibraryModel(monitor: monitor, defaults: defaults,
                                 queueShortcut: LocalQueueBinding(), vault: vault)
        // Welcome starts the injected monitor without registering global keys.
        model.welcome(save: true)
        let deadline = Date().addingTimeInterval(5)
        while model.loading && Date() < deadline { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertFalse(model.loading)
        XCTAssertEqual(model.history.items, locked ? [] : original)
        XCTAssertEqual(model.storageError != nil, locked)
        model.page = .settings
        action(model, board)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            model.shutdown { done.resume() }
        }
        XCTAssertFalse(model.deleting)
        // Reopen with the original key, even when the model couldn't access it.
        let reader = Vault(directory: folder) { _ in key }
        return (model, try reader.load())
    }

    @MainActor
    func testCannotSkipReviewOrReuseACancelledConfirmation() async throws {
        let (model, saved) = try await exercise { model, _ in
            model.confirmation = .unpinned
            model.reviewDeletion()
            model.confirmation = .all
            XCTAssertFalse(model.finalConfirmation)
            model.confirm()
            XCTAssertEqual(model.history.items.count, 2)
            model.escape()
            for choice in [LibraryModel.Confirmation.all, .unpinned, .disableStorage] {
                model.confirmation = choice
                model.confirm()
                XCTAssertFalse(model.deleting)
                XCTAssertEqual(model.history.items.count, 2)
                model.escape()
                XCTAssertNil(model.confirmation)
                model.confirmation = choice
                model.reviewDeletion()
                XCTAssertTrue(model.finalConfirmation)
                model.escape()
                XCTAssertFalse(model.finalConfirmation)
                XCTAssertNil(model.confirmation)
                model.confirmation = choice
                model.reviewDeletion()
                model.didHide()
                XCTAssertFalse(model.finalConfirmation)
                XCTAssertNil(model.confirmation)
                model.confirm()
            }
        }
        XCTAssertTrue(model.persist)
        XCTAssertEqual(model.history.items, saved)
        XCTAssertEqual(saved.map(\.text), ["Pinned", "Recent"])
    }

    @MainActor
    func testClearAllWinsOverPendingSaveAndKeepsTheSystemClipboard() async throws {
        let (model, saved) = try await exercise { model, board in
            board.clearContents()
            XCTAssertTrue(board.setString("Pending write", forType: .string))
            model.monitor.poll()
            XCTAssertEqual(model.history.items.count, 3)
            for clip in model.history.items { model.toggleBatch(clip) }
            model.startQueue(copyOnly: true)
            XCTAssertFalse(model.queue.isEmpty)
            model.confirmation = .all
            model.reviewDeletion()
            XCTAssertTrue(model.finalConfirmation)
            XCTAssertEqual(model.history.items.count, 3)
            board.clearContents()
            XCTAssertTrue(board.setString("Keep on clipboard", forType: .string))
            model.confirm()
            XCTAssertEqual(model.monitor.lastChange, board.changeCount)
            model.monitor.poll()
            XCTAssertEqual(board.string(forType: .string), "Keep on clipboard")
            XCTAssertTrue(model.queue.isEmpty)
        }
        XCTAssertTrue(model.history.items.isEmpty)
        XCTAssertTrue(model.results.isEmpty)
        XCTAssertTrue(model.selection.batch.isEmpty)
        XCTAssertTrue(model.persist)
        XCTAssertNil(model.storageError)
        XCTAssertTrue(saved.isEmpty)
    }

    @MainActor
    func testClearUnpinnedPreservesEncryptedPinsAcrossRelaunch() async throws {
        let (model, saved) = try await exercise { model, _ in
            XCTAssertTrue(model.canClearUnpinned)
            model.confirmation = .unpinned
            model.reviewDeletion()
            model.confirm()
        }
        XCTAssertEqual(saved.map(\.text), ["Pinned"])
        XCTAssertEqual(saved.first?.pinned, true)
        XCTAssertEqual(model.history.items, saved)
        XCTAssertFalse(model.canClearUnpinned)
        XCTAssertTrue(model.canClearAll)
    }

    @MainActor
    func testLockedHistoryIsPreservedUntilExplicitFullDeletion() async throws {
        let (_, untouched) = try await exercise(locked: true) { model, _ in
            XCTAssertFalse(model.canClearUnpinned)
            XCTAssertTrue(model.canClearAll)
            model.confirmation = .all
            model.reviewDeletion()
            model.escape()
            model.confirm()
        }
        XCTAssertEqual(untouched.map(\.text), ["Pinned", "Recent"])
        let (model, saved) = try await exercise(locked: true) { model, _ in
            model.confirmation = .all
            model.reviewDeletion()
            model.confirm()
        }
        XCTAssertTrue(saved.isEmpty)
        XCTAssertNil(model.storageError)
        XCTAssertTrue(model.persist)
    }

    @MainActor
    func testDisablingStorageRemovesOnlyTheDiskCopy() async throws {
        let (model, saved) = try await exercise { model, _ in
            model.confirmation = .disableStorage
            model.reviewDeletion()
            XCTAssertTrue(model.persist)
            model.confirm()
        }
        XCTAssertFalse(model.persist)
        XCTAssertTrue(saved.isEmpty)
        XCTAssertEqual(model.history.items.map(\.text), ["Pinned", "Recent"])
    }
}
