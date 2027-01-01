import XCTest
@testable import SwitcherCore

final class SwitcherSessionTests: XCTestCase {
    private let q: Int64 = 12
    private let escape: Int64 = 53
    private let rightArrow: Int64 = 124

    func testReleasingCommandCommits() {
        var session = openSession()

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .ended(swallowingKey: false))
        XCTAssertFalse(session.isActive)
        XCTAssertEqual(session.takeEnding(), .commit)
        XCTAssertNil(session.takeEnding())
    }

    func testReleasingShiftKeepsTheSessionOpen() {
        var session = openSession()

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: [.command, .shift]), .pass)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: .command), .pass)
        XCTAssertTrue(session.isActive)
    }

    func testReleasingCommandBeforeTheHotKeyArrivesStillCommits() {
        var session = SwitcherSession()
        pressCommandTab(&session)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .pass)

        session.hotKeyArrived()

        XCTAssertEqual(session.hotKeyHandled(), .ended(swallowingKey: false))
        XCTAssertFalse(session.isActive)
        XCTAssertEqual(session.takeEnding(), .commit)
    }

    func testReleaseWhileTheHotKeyIsBeingHandledCommitsOnce() {
        var session = SwitcherSession()
        pressCommandTab(&session)
        session.hotKeyArrived()

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .ended(swallowingKey: false))
        XCTAssertEqual(session.hotKeyHandled(), .pass)
        XCTAssertEqual(session.takeEnding(), .commit)
        XCTAssertNil(session.takeEnding())
    }

    func testReleaseWaitsForATabPressedJustBefore() {
        var session = openSession()
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command)

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .waitingForHotKey(2))
        XCTAssertTrue(session.isActive)
        session.hotKeyArrived()

        XCTAssertEqual(session.hotKeyHandled(), .ended(swallowingKey: false))
        XCTAssertEqual(session.takeEnding(), .commit)
    }

    func testHotKeyThatNeverArrivesDoesNotKeepTheSessionOpen() {
        var session = openSession()
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .waitingForHotKey(2))

        XCTAssertEqual(session.stopWaiting(forHotKey: 2), .ended(swallowingKey: false))
        XCTAssertEqual(session.takeEnding(), .commit)
    }

    func testGivingUpOnAHotKeyIsIgnoredOnceItHasArrived() {
        var session = openSession()
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .waitingForHotKey(2))
        session.hotKeyArrived()
        _ = session.hotKeyHandled()

        // The next session is waiting in the same way when time runs out for the first one.
        pressCommandTab(&session)
        session.hotKeyArrived()
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .waitingForHotKey(4))

        XCTAssertEqual(session.stopWaiting(forHotKey: 2), .pass)
        XCTAssertTrue(session.isActive)
    }

    func testGivingUpOnAHotKeyIsIgnoredWhileCommandIsHeldAgain() {
        var session = openSession()
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .waitingForHotKey(2))
        _ = session.handle(.modifiersChanged, modifiers: .command)

        XCTAssertEqual(session.stopWaiting(forHotKey: 2), .pass)
        XCTAssertTrue(session.isActive)
    }

    func testHotKeyThatNeverArrivesDoesNotDelayTheNextSession() {
        var session = SwitcherSession()
        pressCommandTab(&session)
        _ = session.handle(.modifiersChanged, modifiers: [])

        pressCommandTab(&session)
        session.hotKeyArrived()
        _ = session.hotKeyHandled()

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .ended(swallowingKey: false))
    }

    func testHoldingTabDownDoesNotDelayTheRelease() {
        var session = openSession()
        for _ in 0..<3 {
            _ = session.handle(.keyDown(SwitcherSession.tabKey, isRepeat: true), modifiers: .command)
        }

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .ended(swallowingKey: false))
    }

    func testTabWithOtherModifiersIsNotAHotKey() {
        var session = openSession()
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: [.command, .option])
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: [.command, .control])

        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .ended(swallowingKey: false))
    }

    func testShortcutsDoNotReachTheFrontAppWhileTheSwitcherIsOpen() {
        var session = openSession()

        for key: Int64 in [q, 13, 4, 46] { // Q, W, H, M
            XCTAssertEqual(session.handle(.keyDown(key), modifiers: .command), .swallow)
        }
        XCTAssertTrue(session.isActive)
    }

    func testShortcutsReachTheFrontAppOtherwise() {
        var session = SwitcherSession()
        XCTAssertEqual(session.handle(.keyDown(q), modifiers: .command), .pass)

        session = openSession()
        _ = session.handle(.modifiersChanged, modifiers: [])
        XCTAssertEqual(session.handle(.keyDown(q), modifiers: .command), .pass)
    }

    func testTabIsNeverSwallowedBecauseMacOSTurnsItIntoTheHotKey() {
        var session = openSession()

        XCTAssertEqual(session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command), .pass)
        XCTAssertEqual(session.handle(.keyDown(SwitcherSession.tabKey), modifiers: [.command, .shift]), .pass)
    }

    func testScreenshotsCanBeTakenWhileTheSwitcherIsOpen() {
        var session = openSession()

        for key: Int64 in [20, 21, 22, 23] { // 3, 4, 6, 5
            XCTAssertEqual(session.handle(.keyDown(key), modifiers: [.command, .shift]), .pass)
            XCTAssertEqual(session.handle(.keyDown(key), modifiers: .command), .swallow)
        }
    }

    func testArrowKeysMoveTheSelection() {
        var session = openSession()

        XCTAssertEqual(session.handle(.keyDown(rightArrow), modifiers: .command), .move(.forward))
        XCTAssertEqual(session.handle(.keyUp(rightArrow), modifiers: .command), .swallow)
        XCTAssertEqual(session.handle(.keyDown(123), modifiers: .command), .move(.backward))
    }

    func testArrowKeysReachTheFrontAppOtherwise() {
        var session = SwitcherSession()

        XCTAssertEqual(session.handle(.keyDown(rightArrow), modifiers: .command), .pass)
        XCTAssertEqual(session.handle(.keyUp(rightArrow), modifiers: .command), .pass)
    }

    func testEscapeCancels() {
        var session = openSession()

        XCTAssertEqual(session.handle(.keyDown(escape), modifiers: .command), .ended(swallowingKey: true))
        XCTAssertEqual(session.takeEnding(), .cancel)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .pass)
        XCTAssertNil(session.takeEnding())
    }

    func testTypingAfterAMissedReleaseCancelsAndKeepsTheKey() {
        var session = openSession()

        XCTAssertEqual(session.handle(.keyDown(q), modifiers: []), .ended(swallowingKey: false))
        XCTAssertEqual(session.takeEnding(), .cancel)
        XCTAssertEqual(session.handle(.keyDown(q), modifiers: []), .pass)
    }

    func testClickEndsTheSessionWithoutCommitting() {
        var session = openSession()

        session.end()

        XCTAssertFalse(session.isActive)
        XCTAssertEqual(session.handle(.modifiersChanged, modifiers: []), .pass)
        XCTAssertNil(session.takeEnding())
    }

    private func pressCommandTab(_ session: inout SwitcherSession) {
        _ = session.handle(.modifiersChanged, modifiers: .command)
        _ = session.handle(.keyDown(SwitcherSession.tabKey), modifiers: .command)
    }

    /// A session whose first Cmd+Tab has been handled, with Command still held.
    private func openSession() -> SwitcherSession {
        var session = SwitcherSession()
        pressCommandTab(&session)
        session.hotKeyArrived()
        XCTAssertEqual(session.hotKeyHandled(), .pass)
        XCTAssertTrue(session.isActive)
        return session
    }
}
