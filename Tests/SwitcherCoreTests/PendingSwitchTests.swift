import XCTest
@testable import SwitcherCore

final class PendingSwitchTests: XCTestCase {
    private let pending = PendingSwitch(from: "Editor", to: "Browser", requestedAt: 100)

    func testTrustsTheSwitchWhileMacOSStillReportsTheOldWindow() {
        XCTAssertEqual(pending.resolve(.window("Editor"), now: 100.2), .window("Browser"))
        XCTAssertEqual(pending.resolve(.noWindow, now: 100.2), .window("Browser"))
        XCTAssertEqual(pending.resolve(.unknown, now: 100.2), .window("Browser"))
    }

    func testTrustsMacOSOnceTheSwitchHasHadTimeToFinish() {
        XCTAssertEqual(pending.resolve(.window("Editor"), now: 101), .window("Editor"))
        XCTAssertEqual(pending.resolve(.noWindow, now: 101), .noWindow)
    }

    func testAnotherWindowInFrontMeansTheUserMovedOn() {
        XCTAssertEqual(pending.resolve(.window("Mail"), now: 100.2), .window("Mail"))
    }

    func testSwitchThatStartedWithNoWindowInFront() {
        let pending = PendingSwitch(from: nil, to: "Browser", requestedAt: 100)

        XCTAssertEqual(pending.resolve(.noWindow, now: 100.2), .window("Browser"))
        XCTAssertEqual(pending.resolve(.window("Mail"), now: 100.2), .window("Mail"))
    }

    func testQuickSecondSwitchGoesBack() {
        var ordering = WindowOrdering(orderedIDs: ["Editor", "Browser", "Mail"])
        ordering.promote("Browser")

        let session = ordering.beginSession(
            discoveredIDs: ["Editor", "Browser", "Mail"],
            front: pending.resolve(.window("Editor"), now: 100.2),
            frontAppIDs: ["Editor"]
        )

        XCTAssertEqual(session.orderedIDs, ["Browser", "Editor", "Mail"])
        XCTAssertTrue(session.frontWindowIsFirst)
    }
}
