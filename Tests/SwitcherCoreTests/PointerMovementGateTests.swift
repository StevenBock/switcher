import XCTest
@testable import SwitcherCore

final class PointerMovementGateTests: XCTestCase {
    func testStationaryPointerDoesNotSelect() {
        var gate = gateOpenedByKey()

        XCTAssertFalse(gate.allowsSelection(at: PointerLocation(x: 100, y: 200)))
    }

    func testRestingHandDoesNotSelect() {
        var gate = gateOpenedByKey()

        for step in 0..<100 {
            let location = PointerLocation(x: 100 + Double(step % 3), y: 200 - Double(step % 2))
            XCTAssertFalse(gate.allowsSelection(at: location))
        }
    }

    func testMovementSelectsRightAwayAndKeepsSelecting() {
        var gate = gateOpenedByKey()

        XCTAssertTrue(gate.allowsSelection(at: PointerLocation(x: 110, y: 200)))
        // Moving back to where it started still counts.
        XCTAssertTrue(gate.allowsSelection(at: PointerLocation(x: 100, y: 200)))
    }

    func testNextKeyPressNeedsNewMovement() {
        var gate = gateOpenedByKey()
        XCTAssertTrue(gate.allowsSelection(at: PointerLocation(x: 200, y: 200)))

        gate.reset(at: PointerLocation(x: 200, y: 200))

        XCTAssertFalse(gate.allowsSelection(at: PointerLocation(x: 201, y: 200)))
        XCTAssertTrue(gate.allowsSelection(at: PointerLocation(x: 210, y: 200)))
    }

    /// The switcher opened with the pointer at (100, 200).
    private func gateOpenedByKey() -> PointerMovementGate {
        var gate = PointerMovementGate()
        gate.reset(at: PointerLocation(x: 100, y: 200))
        return gate
    }
}
