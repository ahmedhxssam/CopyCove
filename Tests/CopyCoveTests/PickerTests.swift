#if DEBUG
import AppKit
import XCTest
@testable import CopyCove

private final class TestBinding: QueueShortcutBinding {
    var onPress: (() -> Void)?
    var available = true
    var active = false
    func registerForQueue() -> Bool {
        active = available
        return active
    }
    func unregister() { active = false }
}

/// Exercise picker actions with no global hotkey, keyboard injection, general
/// pasteboard, saved history or changes to the user's preferences.
final class PickerTests: XCTestCase {
    @MainActor
    private func exercise(_ run: (LibraryModel, NSPasteboard, TestBinding, [Clip]) -> Void) throws {
        let suite = "CopyCoveTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "persist")
        defaults.set(true, forKey: "welcomed")
        let board = NSPasteboard.withUniqueName()
        let binding = TestBinding()
        let monitor = PasteboardMonitor(pasteboard: board) { ("Test", nil) }
        let model = LibraryModel(monitor: monitor, defaults: defaults, queueShortcut: binding)
        defer {
            model.cancelQueue()
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
        }
        let clips = [
            Clip(kind: .text, text: "First"),
            Clip(kind: .link, text: "https://example.org"),
            Clip(kind: .text, text: "Third")
        ]
        model.presentFixture(clips)
        run(model, board, binding, clips)
    }

    @MainActor
    func testIndicatorPreferenceSurvivesRelaunchAndDoesNotClearTheQueue() throws {
        let suite = "CopyCoveTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "persist")
        defaults.set(true, forKey: "welcomed")
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
        }
        let monitor = PasteboardMonitor(pasteboard: board) { ("Test", nil) }
        let model = LibraryModel(monitor: monitor, defaults: defaults, queueShortcut: TestBinding())
        XCTAssertTrue(model.showQueueIndicator)
        let clips = [Clip(kind: .text, text: "A"), Clip(kind: .text, text: "B")]
        model.presentFixture(clips)
        for clip in clips { model.toggleBatch(clip) }
        model.startQueue(copyOnly: true)
        XCTAssertEqual(model.queue.count, 1)
        var refreshed = false
        model.statusChanged = { refreshed = true }
        model.showQueueIndicator = false
        XCTAssertTrue(refreshed)
        XCTAssertTrue(model.useNext())
        XCTAssertEqual(board.string(forType: .string), "B")
        let reopened = LibraryModel(monitor: monitor, defaults: defaults, queueShortcut: TestBinding())
        XCTAssertFalse(reopened.showQueueIndicator)
    }

    @MainActor
    func testCombinedCopySurvivesFilterAndPreservesWhitespace() throws {
        try exercise { model, board, binding, clips in
            model.toggleBatch(clips[0], advance: true)
            XCTAssertEqual(model.current?.id, clips[1].id)
            model.scope = .link
            model.toggleBatch(clips[1])
            model.selection.reverseBatch()
            model.selection.customSeparator = "   |  "
            model.selection.separator = .custom
            model.choose()
            XCTAssertEqual(board.string(forType: .string), "https://example.org   |  First")
            XCTAssertFalse(binding.active)
            model.didHide()
            XCTAssertEqual(model.selection.customSeparator, "")
        }
    }

    @MainActor
    func testQueueSurvivesDismissalAndStopsAtTheEnd() throws {
        try exercise { model, board, binding, clips in
            var direct: [Bool] = []
            model.directPaste = true
            model.canPaste = true
            model.didCopy = { [weak model] paste in
                direct.append(paste)
                model?.didHide()
            }
            for item in clips { model.toggleBatch(item) }
            model.startQueue(copyOnly: true)
            XCTAssertTrue(binding.active)
            XCTAssertEqual(board.string(forType: .string), clips[0].text)
            XCTAssertTrue(model.selection.batch.isEmpty)
            XCTAssertEqual(model.queue.count, 2)
            XCTAssertTrue(model.useNext())
            XCTAssertEqual(board.string(forType: .URL), clips[1].text)
            XCTAssertTrue(model.useNext())
            XCTAssertEqual(board.string(forType: .string), clips[2].text)
            XCTAssertFalse(model.useNext())
            XCTAssertFalse(binding.active)
            XCTAssertEqual(direct, [false, false, false])
        }
    }

    @MainActor
    func testUnavailableHotkeyAllowsManualNextAndDeletionCancels() throws {
        try exercise { model, board, binding, clips in
            binding.available = false
            for item in clips { model.toggleBatch(item) }
            model.startQueue()
            model.didHide()
            XCTAssertFalse(model.queueShortcutAvailable)
            XCTAssertTrue(model.useNext())
            model.remove(clips[2])
            XCTAssertTrue(model.queue.isEmpty)
            XCTAssertFalse(model.useNext())
            XCTAssertEqual(board.string(forType: .string), clips[1].text)
        }
    }

    @MainActor
    func testFailedWriteCannotSkipAheadOrOverwriteClipboard() throws {
        try exercise { model, board, binding, clips in
            let badImage = Clip(kind: .image, imageData: Data([0]))
            let rows = [clips[0], badImage, clips[1]]
            model.presentFixture(rows)
            for item in rows { model.toggleBatch(item) }
            XCTAssertTrue(model.needsQueue)
            model.choose()
            model.didHide()
            XCTAssertFalse(model.useNext())
            XCTAssertEqual(model.queue.count, 2)
            XCTAssertEqual(board.string(forType: .string), clips[0].text)
            model.cancelQueue()
            XCTAssertFalse(binding.active)
        }
    }
}
#endif
