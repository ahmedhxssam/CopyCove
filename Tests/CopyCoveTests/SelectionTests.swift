import XCTest
@testable import CopyCove

final class SelectionTests: XCTestCase {
    let first = Clip(kind: .text, text: "First")
    let second = Clip(kind: .link, text: "https://example.org")
    let files = Clip(kind: .files, paths: ["/example"])

    func testBatchUsesSelectionOrderAcrossFiltersAndRejectsMissingClips() {
        var picker = Selection()
        picker.toggle(second)
        picker.reconcile(with: [first], all: [first, second, files])
        picker.toggle(first)
        XCTAssertEqual(picker.ordered(in: [first, files, second]), [second, first])
        XCTAssertEqual(picker.combined(in: [first, second])?.text, "https://example.org\nFirst")
        XCTAssertTrue(picker.ordered(in: [second]).isEmpty)
        XCTAssertNil(picker.combined(in: [second]))
        picker.toggle(second)
        XCTAssertEqual(picker.combined(in: [first, second]), first)
        picker.reconcile(with: [], all: [second])
        XCTAssertTrue(picker.batch.isEmpty)
    }

    func testSeparatorsPreserveWhitespaceAndSingleLinks() {
        let note = Clip(kind: .text, text: "  Café\nمرحبا\t")
        let rows = [note, second]
        var picker = Selection()
        picker.toggle(second)
        XCTAssertEqual(picker.combined(in: rows), second)
        picker.toggle(note)
        let cases: [(ClipSeparator, String)] = [
            (.line, "\n"), (.paragraph, "\n\n"), (.space, " "),
            (.comma, ", "), (.tab, "\t"), (.none, "")
        ]
        for (separator, expected) in cases {
            picker.separator = separator
            let result = picker.combined(in: rows)
            XCTAssertEqual(result?.kind, .text)
            XCTAssertEqual(result?.text, second.text + expected + note.text)
        }
    }

    func testCustomSeparatorPreservesInputAndChecksUTF8Limit() {
        var picker = Selection()
        let rows = [first, second]
        picker.toggle(first)
        picker.toggle(second)
        picker.separator = .custom
        for value in ["", ",", "  \t ", " → مرحبا\n", String(repeating: "🌊", count: 16)] {
            picker.customSeparator = value
            XCTAssertEqual(picker.delimiter, value)
            XCTAssertEqual(picker.combined(in: rows)?.text, first.text + value + second.text)
        }
        picker.customSeparator += "!"
        XCTAssertEqual(picker.customSeparator.utf8.count, 65)
        XCTAssertNil(picker.combined(in: rows))
        picker.separator = .line
        XCTAssertEqual(picker.combined(in: rows)?.text, first.text + "\n" + second.text)
        picker.separator = .custom
        picker.removeLast()
        XCTAssertEqual(picker.combined(in: rows), first)
    }

    func testMoveWithinBatchKeepsOtherClipsInOrderAndIgnoresInvalidMoves() {
        var picker = Selection()
        let rows = [first, second, files]
        for item in rows { picker.toggle(item) }
        picker.moveInBatch(first.id, by: -1)
        picker.moveInBatch(files.id, by: 1)
        picker.moveInBatch(UUID(), by: 1)
        XCTAssertEqual(picker.ordered(in: rows), rows)
        picker.moveInBatch(second.id, by: -1)
        XCTAssertEqual(picker.ordered(in: rows), [second, first, files])
        picker.moveInBatch(first.id, by: 1)
        XCTAssertEqual(picker.ordered(in: rows), [second, files, first])
        picker.moveInBatch(first.id, by: -2)
        XCTAssertEqual(picker.ordered(in: rows), rows)
    }

    func testMixedQueueKeepsNativeClipsAndCanReverseAndUndo() {
        let photo = Clip(kind: .image, imageData: Data([1]))
        let otherPhoto = Clip(kind: .image, imageData: Data([2]))
        let rows = [first, files, photo, otherPhoto]
        var picker = Selection()
        picker.toggle(photo)
        XCTAssertEqual(picker.combined(in: rows), photo)
        picker.toggle(otherPhoto)
        XCTAssertNil(picker.combined(in: rows))
        picker.removeLast()
        picker.toggle(files)
        picker.toggle(first)
        picker.reconcile(with: [], all: rows)
        XCTAssertNil(picker.combined(in: rows))
        picker.reverseBatch()
        XCTAssertEqual(picker.ordered(in: rows), [first, files, photo])
        picker.removeLast()
        XCTAssertNil(picker.combined(in: rows))
        picker.reverseBatch()
        XCTAssertNil(picker.combined(in: rows))
        picker.resetBatch()
        picker.removeLast()
        XCTAssertNil(picker.combined(in: rows))
    }

    func testMultipleFileGroupsRespectOrderAndLimitWithoutTruncation() {
        let group = Clip(kind: .files, paths: (1...255).map { "/docs/\($0).pdf" })
        let extra = Clip(kind: .files, paths: ["/another"])
        let rows = [files, group, extra]
        var picker = Selection()
        picker.toggle(group)
        XCTAssertEqual(picker.combined(in: rows), group)
        picker.toggle(files)
        let result = picker.combined(in: rows)
        XCTAssertEqual(result?.kind, .files)
        XCTAssertEqual(result?.paths, group.paths + files.paths)
        picker.toggle(extra)
        XCTAssertNil(picker.combined(in: rows))
        XCTAssertEqual(picker.ordered(in: rows), [group, files, extra])
    }

    func testNavigationClampsAndRecoversAfterDeletion() {
        let rows = [first, second]
        var picker = Selection()
        picker.reconcile(with: rows, all: rows)
        XCTAssertEqual(picker.id, first.id)
        picker.move(100, in: rows)
        XCTAssertEqual(picker.id, second.id)
        picker.reconcile(with: [first], all: [first])
        XCTAssertEqual(picker.id, first.id)
        picker.move(-5, in: rows)
        XCTAssertEqual(picker.id, first.id)
        picker.move(1, in: [])
        XCTAssertNil(picker.id)
    }

    func testScopes() {
        var pinned = second
        pinned.pinned = true
        XCTAssertTrue(Scope.pinned.contains(pinned))
        XCTAssertTrue(Scope.link.contains(pinned))
        XCTAssertFalse(Scope.text.contains(pinned))
        XCTAssertTrue(Scope.all.contains(files))
    }
}
