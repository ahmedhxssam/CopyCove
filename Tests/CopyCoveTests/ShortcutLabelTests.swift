import XCTest
@testable import CopyCove

final class ShortcutLabelTests: XCTestCase {
    func testDistinctModifierNamesAndQueueFallback() {
        XCTAssertEqual(Keys.openHistory, "Shift + Command + V")
        XCTAssertEqual(Keys.alternateHistory, "Control + Option + V")
        XCTAssertEqual(Keys.advance(available: true), "Control + Shift + V")
        XCTAssertEqual(Keys.advance(available: false), "Option + Return")
        XCTAssertEqual(Keys.toggleSelection, "Shift + Return")
    }

    func testEachResultShowsTheMatchingSelectionShortcut() {
        for number in 1...9 {
            XCTAssertEqual(Keys.result(String(number), selecting: false), "Command + \(number)")
            XCTAssertEqual(Keys.result(String(number), selecting: true), "Option + Command + \(number)")
        }
    }
}
