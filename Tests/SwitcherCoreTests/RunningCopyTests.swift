import XCTest
@testable import SwitcherCore

final class RunningCopyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testNewestCopyWins() {
        let old = RunningCopy(processIdentifier: 900, startedAt: start)
        let new = RunningCopy(processIdentifier: 100, startedAt: start.addingTimeInterval(1))

        XCTAssertTrue(new.replaces(old))
        XCTAssertFalse(old.replaces(new))
    }

    func testCopiesStartedTogetherStillAgreeOnOne() {
        let first = RunningCopy(processIdentifier: 100, startedAt: start)
        let second = RunningCopy(processIdentifier: 101, startedAt: start)

        XCTAssertNotEqual(first.replaces(second), second.replaces(first))
    }

    func testCopyThatHasAlreadyExitedLoses() {
        let gone = RunningCopy(processIdentifier: 900, startedAt: nil)
        let running = RunningCopy(processIdentifier: 100, startedAt: start)

        XCTAssertTrue(running.replaces(gone))
        XCTAssertFalse(gone.replaces(running))
    }
}
