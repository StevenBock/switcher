import CoreGraphics
import XCTest
@testable import Switcher

/// Feeds events straight to the handlers, so no event tap or hot key is installed.
final class KeyboardInterceptorTests: XCTestCase {
    private var interceptor: KeyboardInterceptor!
    private var log = [String]()

    override func setUp() {
        log = []
        interceptor = KeyboardInterceptor()
        interceptor.onInvoke = { [unowned self] _ in log.append("invoke") }
        interceptor.onMove = { [unowned self] _ in log.append("move") }
        interceptor.onCommit = { [unowned self] in log.append("commit") }
        interceptor.onCancel = { [unowned self] in log.append("cancel") }
    }

    func testReleasingCommandBeforeTheMainThreadHandlesTabStillSwitches() {
        pressCommandTab()
        releaseCommand()

        interceptor.handleHotKey(.forward)
        waitForMainQueue()

        XCTAssertEqual(log, ["invoke", "commit"])
    }

    func testReleasingCommandAfterwardsSwitchesOnce() {
        pressCommandTab()
        interceptor.handleHotKey(.forward)
        releaseCommand()
        waitForMainQueue()

        XCTAssertEqual(log, ["invoke", "commit"])
    }

    func testFinishesOneSwitchBeforeStartingTheNext() {
        pressCommandTab()
        interceptor.handleHotKey(.forward)
        releaseCommand()
        pressCommandTab()
        // This hot key arrives before the main queue gets to the release above.
        interceptor.handleHotKey(.forward)
        releaseCommand()
        waitForMainQueue()

        XCTAssertEqual(log, ["invoke", "commit", "invoke", "commit"])
    }

    func testSwitchesEvenIfAHotKeyNeverArrives() {
        pressCommandTab()
        interceptor.handleHotKey(.forward)
        press(SwitcherKey.tab)
        releaseCommand()
        waitForMainQueue()
        XCTAssertEqual(log, ["invoke"])

        let committed = expectation(description: "committed")
        interceptor.onCommit = { committed.fulfill() }
        wait(for: [committed], timeout: 5)
    }

    func testOnlyTheSwitcherReceivesShortcutsWhileItIsOpen() {
        XCTAssertTrue(press(SwitcherKey.q), "Cmd+Q should work normally while the switcher is closed")
        pressCommandTab()
        interceptor.handleHotKey(.forward)

        XCTAssertFalse(press(SwitcherKey.q))
        XCTAssertFalse(press(SwitcherKey.rightArrow))
        waitForMainQueue()
        XCTAssertEqual(log, ["invoke", "move"])

        releaseCommand()
        XCTAssertTrue(press(SwitcherKey.q))
    }

    func testScreenshotShortcutReachesMacOSWhileTheSwitcherIsOpen() {
        pressCommandTab()
        interceptor.handleHotKey(.forward)

        XCTAssertTrue(press(SwitcherKey.four, flags: [.maskCommand, .maskShift]))
    }

    func testEscapeCancels() {
        pressCommandTab()
        interceptor.handleHotKey(.forward)

        XCTAssertFalse(press(SwitcherKey.escape))
        releaseCommand()
        waitForMainQueue()

        XCTAssertEqual(log, ["invoke", "cancel"])
    }

    private enum SwitcherKey {
        static let q: CGKeyCode = 12
        static let four: CGKeyCode = 21
        static let tab: CGKeyCode = 48
        static let escape: CGKeyCode = 53
        static let command: CGKeyCode = 55
        static let rightArrow: CGKeyCode = 124
    }

    private func pressCommandTab() {
        send(.flagsChanged, SwitcherKey.command, flags: .maskCommand)
        XCTAssertTrue(press(SwitcherKey.tab), "Tab has to get through for macOS to send the hot key")
    }

    private func releaseCommand() {
        send(.flagsChanged, SwitcherKey.command, flags: [])
    }

    /// Returns whether the front app would receive the key.
    @discardableResult
    private func press(_ key: CGKeyCode, flags: CGEventFlags = .maskCommand) -> Bool {
        send(.keyDown, key, flags: flags)
    }

    @discardableResult
    private func send(_ type: CGEventType, _ key: CGKeyCode, flags: CGEventFlags) -> Bool {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: type == .keyDown)!
        event.flags = flags
        return interceptor.handleKeyboard(type: type, event: event) != nil
    }

    private func waitForMainQueue() {
        let reached = expectation(description: "main queue")
        DispatchQueue.main.async { reached.fulfill() }
        wait(for: [reached], timeout: 5)
    }
}
