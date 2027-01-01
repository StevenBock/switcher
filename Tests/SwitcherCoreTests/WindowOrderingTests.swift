import XCTest
@testable import SwitcherCore

final class WindowOrderingTests: XCTestCase {
    func testMergeKeepsMRUOrderAndPromotesFocusedWindow() {
        var ordering = WindowOrdering(orderedIDs: [3, 2, 1])

        XCTAssertEqual(ordering.merge(discoveredIDs: [1, 2, 3, 4], focusedID: 2), [2, 3, 1, 4])
    }

    func testMergeDropsClosedWindowsAndDeduplicatesDiscovery() {
        var ordering = WindowOrdering(orderedIDs: [4, 3, 2, 1])

        XCTAssertEqual(ordering.merge(discoveredIDs: [3, 3, 1], focusedID: nil), [3, 1])
    }

    func testPromoteMovesSelectionToFront() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        ordering.promote(3)

        XCTAssertEqual(ordering.orderedIDs, [3, 1, 2])
    }

    func testMergeWithoutFocusKeepsExistingPresentationOrder() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        XCTAssertEqual(ordering.merge(discoveredIDs: [3, 2, 1], focusedID: nil), [1, 2, 3])
    }

    func testSessionStartsFromTheWindowInFrontNow() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        let session = ordering.beginSession(discoveredIDs: [1, 2, 3], front: .window(2), frontAppIDs: [1, 2])

        XCTAssertEqual(session.orderedIDs, [2, 1, 3])
        XCTAssertTrue(session.frontWindowIsFirst)
    }

    func testSessionKnowsWhenTheFrontAppHasNoWindow() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        let session = ordering.beginSession(discoveredIDs: [1, 2, 3], front: .noWindow, frontAppIDs: [])

        XCTAssertEqual(session.orderedIDs, [1, 2, 3])
        XCTAssertFalse(session.frontWindowIsFirst)
    }

    func testSheetCountsAsItsAppsWindowBeingInFront() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        let session = ordering.beginSession(discoveredIDs: [1, 2, 3], front: .noWindow, frontAppIDs: [1])

        XCTAssertEqual(session.orderedIDs, [1, 2, 3])
        XCTAssertTrue(session.frontWindowIsFirst)
    }

    func testUnresponsiveFrontAppIsAssumedToShowItsLatestWindow() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        let session = ordering.beginSession(discoveredIDs: [1, 2, 3], front: .unknown, frontAppIDs: [2, 3])

        XCTAssertEqual(session.orderedIDs, [2, 1, 3])
        XCTAssertTrue(session.frontWindowIsFirst)
    }

    func testUnresponsiveFrontAppWithoutListedWindowsIsNotInFront() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        let session = ordering.beginSession(discoveredIDs: [1, 2, 3], front: .unknown, frontAppIDs: [])

        XCTAssertEqual(session.orderedIDs, [1, 2, 3])
        XCTAssertFalse(session.frontWindowIsFirst)
    }

    func testSessionDropsTheFrontWindowOnceItHasClosed() {
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])

        let session = ordering.beginSession(discoveredIDs: [2, 3], front: .window(1), frontAppIDs: [])

        XCTAssertEqual(session.orderedIDs, [2, 3])
        XCTAssertFalse(session.frontWindowIsFirst)
    }
}
