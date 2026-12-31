import XCTest
@testable import SwitcherCore

final class KeyboardNavigationTests: XCTestCase {
    func testRightAndDownMoveForward() {
        XCTAssertEqual(KeyboardNavigation.direction(forKeyCode: 124), .forward)
        XCTAssertEqual(KeyboardNavigation.direction(forKeyCode: 125), .forward)
    }

    func testLeftAndUpMoveBackward() {
        XCTAssertEqual(KeyboardNavigation.direction(forKeyCode: 123), .backward)
        XCTAssertEqual(KeyboardNavigation.direction(forKeyCode: 126), .backward)
    }

    func testUnrelatedKeyIsIgnored() {
        XCTAssertNil(KeyboardNavigation.direction(forKeyCode: 36))
    }
}
