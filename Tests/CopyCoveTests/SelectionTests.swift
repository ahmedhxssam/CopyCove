import XCTest
@testable import CopyCove

final class SelectionTests: XCTestCase {
    let first = Clip(kind: .text, text: "First")
    let second = Clip(kind: .link, text: "https://example.org")
    let files = Clip(kind: .files, paths: ["/example"])

    func testBatchUsesSelectionOrderAcrossFiltersAndSkipsFiles() {
        var picker = Selection()
        picker.toggle(second)
        picker.toggle(files)
        picker.reconcile(with: [first], all: [first, second, files])
        picker.toggle(first)
        XCTAssertEqual(picker.combined(in: [first, second])?.text, "https://example.org\nFirst")
        XCTAssertNil(picker.combined(in: [second]))
        picker.toggle(second)
        XCTAssertEqual(picker.combined(in: [first, second])?.text, "First")
        picker.reconcile(with: [], all: [second])
        XCTAssertTrue(picker.batch.isEmpty)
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
