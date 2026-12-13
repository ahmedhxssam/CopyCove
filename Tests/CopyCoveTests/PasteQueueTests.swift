import AppKit
import XCTest
@testable import CopyCove

final class PasteQueueTests: XCTestCase {
    func testMixedQueueAdvancesOnlyOnTheExpectedWrite() throws {
        let first = Clip(kind: .text, text: "A")
        let second = Clip(kind: .files, paths: ["/tmp/file #2"])
        let third = Clip(kind: .link, text: "https://example.org")
        let clips = [first, second, third]
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = PasteboardMonitor(pasteboard: board) { ("Test", nil) }
        monitor.onClip = { _ in XCTFail("Never recapture our own writes") }
        var queue = PasteQueue()
        XCTAssertTrue(monitor.write(first))
        queue.start(afterFirstOf: clips, copyOnly: true)
        XCTAssertTrue(queue.copyOnly)
        XCTAssertEqual(queue.count, 2)
        queue.didWrite(third.id)
        XCTAssertEqual(queue.count, 2)
        XCTAssertEqual(BatchFormat(clips), .individual)
        for expected in [second, third] {
            let next = try XCTUnwrap(queue.next(in: Array(clips.reversed())))
            XCTAssertEqual(next, expected)
            XCTAssertTrue(monitor.write(next))
            monitor.poll()
            queue.didWrite(next.id)
        }
        XCTAssertTrue(queue.isEmpty)
        XCTAssertNil(queue.next(in: clips))
        XCTAssertEqual(board.string(forType: .URL), third.text)
    }

    func testQueueInvalidatesIfAnyPendingClipIsMissing() {
        let first = Clip(kind: .text, text: "First")
        let second = Clip(kind: .text, text: "Second")
        let third = Clip(kind: .image, imageData: Data([1]))
        var queue = PasteQueue()
        queue.start(afterFirstOf: [first, second, third])
        XCTAssertFalse(queue.isValid(in: [first, second]))
        XCTAssertNil(queue.next(in: [first, second]))
        XCTAssertNil(queue.next(in: [first, third]))
        XCTAssertEqual(queue.next(in: [second, third]), second)
        queue = PasteQueue()
        XCTAssertTrue(queue.isEmpty)
    }

    func testBatchFormatsAndCustomCopy() {
        let text = Clip(kind: .text, text: "A")
        let link = Clip(kind: .link, text: "https://example.org")
        let files = Clip(kind: .files, paths: ["/tmp/b"])
        let many = Clip(kind: .files, paths: Array(repeating: "/tmp/a", count: 256))
        XCTAssertEqual(BatchFormat([files]), .files)
        XCTAssertEqual(BatchFormat([files, many]), .individual)
        XCTAssertEqual(BatchFormat([text, link]), .text)
        var selection = Selection()
        selection.toggle(link)
        selection.toggle(text)
        selection.separator = .custom
        selection.customSeparator = " / "
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = PasteboardMonitor(pasteboard: board) { ("Test", nil) }
        guard let joined = selection.combined(in: [text, link]) else { return XCTFail() }
        XCTAssertTrue(monitor.write(joined))
        XCTAssertEqual(board.string(forType: .string), "https://example.org / A")
    }
}
