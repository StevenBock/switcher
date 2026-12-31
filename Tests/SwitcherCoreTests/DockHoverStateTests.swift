import XCTest
@testable import SwitcherCore

final class DockHoverStateTests: XCTestCase {
    func testEnteringDockItemSchedulesItsPreview() {
        var state = DockHoverState<String>()

        XCTAssertEqual(state.pointerMoved(over: "com.example.Editor"), .scheduleShow("com.example.Editor"))
        XCTAssertEqual(state.pointerMoved(over: "com.example.Editor"), .cancelPendingHide)
    }

    func testLeavingDockSchedulesHide() {
        var state = DockHoverState<String>()
        _ = state.pointerMoved(over: "com.example.Editor")

        XCTAssertEqual(state.pointerMoved(over: nil), .scheduleHide)
    }

    func testPreviewCancelsHideAcrossTheGapFromDock() {
        var state = DockHoverState<String>()
        _ = state.pointerMoved(over: "com.example.Editor")
        _ = state.pointerMoved(over: nil)

        XCTAssertEqual(state.setPreviewContainsPointer(true), .cancelPendingHide)
        XCTAssertEqual(state.pointerMoved(over: nil), .none)
        XCTAssertEqual(state.setPreviewContainsPointer(false), .scheduleHide)
    }

    func testMovingBetweenDockItemsReplacesPendingPreview() {
        var state = DockHoverState<String>()
        _ = state.pointerMoved(over: "com.example.Editor")

        XCTAssertEqual(state.pointerMoved(over: "com.example.Browser"), .scheduleShow("com.example.Browser"))
    }
}
