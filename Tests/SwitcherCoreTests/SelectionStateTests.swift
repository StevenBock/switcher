import XCTest
@testable import SwitcherCore

final class SelectionStateTests: XCTestCase {
    func testForwardStartsAtPreviousWindow() {
        XCTAssertEqual(SelectionState(count: 4, direction: .forward).selectedIndex, 1)
    }

    func testBackwardStartsAtEndAndWraps() {
        var state = SelectionState(count: 4, direction: .backward)

        XCTAssertEqual(state.selectedIndex, 3)
        state.advance(.backward)
        XCTAssertEqual(state.selectedIndex, 2)
    }

    func testEmptySelection() {
        XCTAssertNil(SelectionState(count: 0, direction: .forward).selectedIndex)
    }

    func testDirectSelectionAcceptsOnlyValidIndexes() {
        var state = SelectionState(count: 4, direction: .forward)

        state.select(3)
        XCTAssertEqual(state.selectedIndex, 3)

        state.select(4)
        XCTAssertEqual(state.selectedIndex, 3)
    }
}
