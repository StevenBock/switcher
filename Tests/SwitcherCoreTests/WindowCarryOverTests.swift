import XCTest
@testable import SwitcherCore

final class WindowCarryOverTests: XCTestCase {
    func testBusyAppKeepsItsWindows() {
        let windows = WindowCarryOver.merge(
            found: [:],
            unanswered: .windowList,
            previous: [1: "Inbox", 2: "Draft"],
            stillExists: { _ in true }
        )

        XCTAssertEqual(windows, [1: "Inbox", 2: "Draft"])
    }

    func testBusyAppLosesWindowsThatNoLongerExist() {
        let windows = WindowCarryOver.merge(
            found: [:],
            unanswered: .windowList,
            previous: [1: "Inbox", 2: "Draft"],
            stillExists: { $0 == 1 }
        )

        XCTAssertEqual(windows, [1: "Inbox"])
    }

    func testOnlyUnansweredWindowsAreCarriedOver() {
        // Window 1 answered, 2 and 4 didn't, and 3 is no longer a window to list.
        let windows = WindowCarryOver.merge(
            found: [1: "Inbox (new)"],
            unanswered: .windows([2, 4]),
            previous: [1: "Inbox", 2: "Draft", 3: "Hidden", 4: "Closed"],
            stillExists: { $0 != 4 }
        )

        XCTAssertEqual(windows, [1: "Inbox (new)", 2: "Draft"])
    }

    func testLastKnownWindowBeatsAnIncompleteAnswer() {
        let windows = WindowCarryOver.merge(
            found: [1: "Mail", 2: "Mail"],
            unanswered: .windows([1, 2]),
            previous: [1: "Inbox"],
            stillExists: { _ in true }
        )

        XCTAssertEqual(windows, [1: "Inbox", 2: "Mail"])
    }

    func testBriefStallDoesNotChangeTheRecentOrder() {
        let previous = [1: "Editor", 2: "Browser", 3: "Mail"]
        var ordering = WindowOrdering(orderedIDs: [1, 2, 3])
        let browser = WindowCarryOver.merge(
            found: [:],
            unanswered: .windowList,
            previous: [2: "Browser"],
            stillExists: { _ in true }
        )

        _ = ordering.merge(discoveredIDs: [1, 3] + browser.keys, focusedID: 1)

        XCTAssertEqual(ordering.merge(discoveredIDs: Array(previous.keys), focusedID: 1), [1, 2, 3])
    }
}
