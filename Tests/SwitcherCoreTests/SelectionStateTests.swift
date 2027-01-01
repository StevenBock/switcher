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

    func testLeavingAWindowReturnsToTheKeyboardSelection() {
        var state = SelectionState(count: 5, direction: .forward)

        state.select(3)
        state.select(4)
        state.returnToKeyboardSelection()
        XCTAssertEqual(state.selectedIndex, 1)

        state.select(2)
        state.advance(.forward)
        state.returnToKeyboardSelection()
        XCTAssertEqual(state.selectedIndex, 3)
    }

    func testForwardStartsAtFirstWindowWhenNoneOfThemIsInFront() {
        let state = SelectionState(count: 4, direction: .forward, frontWindowIsFirst: false)

        XCTAssertEqual(state.selectedIndex, 0)
    }

    func testForwardDoesNotRestoreMinimizedWindowsWhenNoneIsInFront() {
        let state = SelectionState(count: 4, direction: .forward, frontWindowIsFirst: false) { $0 < 2 }

        XCTAssertEqual(state.selectedIndex, 2)
    }

    func testForwardStartsAtFirstWindowWhenAllAreMinimized() {
        let state = SelectionState(count: 4, direction: .forward, frontWindowIsFirst: false) { _ in true }

        XCTAssertEqual(state.selectedIndex, 0)
    }

    func testBackwardStartsAtEndWhenNoneIsInFront() {
        let state = SelectionState(count: 4, direction: .backward, frontWindowIsFirst: false)

        XCTAssertEqual(state.selectedIndex, 3)
    }

    func testOnlyWindowIsSelectedInEitherDirection() {
        XCTAssertEqual(SelectionState(count: 1, direction: .forward).selectedIndex, 0)
        XCTAssertEqual(SelectionState(count: 1, direction: .backward).selectedIndex, 0)
    }
}
