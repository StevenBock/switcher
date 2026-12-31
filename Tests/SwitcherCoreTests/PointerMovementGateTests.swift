import XCTest
@testable import SwitcherCore

final class PointerMovementGateTests: XCTestCase {
    func testStationaryPointerDoesNotSelectAfterPresentation() {
        var gate = PointerMovementGate()
        gate.reset(at: PointerLocation(x: 100, y: 200))

        XCTAssertFalse(gate.allowsSelection(at: PointerLocation(x: 100, y: 200)))
    }

    func testActualMovementEnablesSelectionForRemainderOfSession() {
        var gate = PointerMovementGate()
        gate.reset(at: PointerLocation(x: 100, y: 200))

        XCTAssertTrue(gate.allowsSelection(at: PointerLocation(x: 102, y: 200)))
        XCTAssertTrue(gate.allowsSelection(at: PointerLocation(x: 102, y: 200)))
    }
}
