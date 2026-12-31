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
}
