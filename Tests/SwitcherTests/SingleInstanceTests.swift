import XCTest
@testable import Switcher
@testable import SwitcherCore

final class SingleInstanceTests: XCTestCase {
    func testStartTimesOrderRealProcesses() throws {
        let newer = Process()
        newer.executableURL = URL(fileURLWithPath: "/bin/sleep")
        newer.arguments = ["30"]
        try newer.run()
        defer { newer.terminate() }

        let this = copy(ProcessInfo.processInfo.processIdentifier)
        XCTAssertTrue(copy(newer.processIdentifier).replaces(this))
        XCTAssertFalse(this.replaces(copy(newer.processIdentifier)))
    }

    func testProcessThatHasExitedHasNoStartTime() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()

        XCTAssertNil(RunningCopy.startTime(of: process.processIdentifier))
    }

    private func copy(_ processIdentifier: pid_t) -> RunningCopy {
        RunningCopy(
            processIdentifier: processIdentifier,
            startedAt: RunningCopy.startTime(of: processIdentifier)
        )
    }
}
