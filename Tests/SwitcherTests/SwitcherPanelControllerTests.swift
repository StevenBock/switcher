import AppKit
import XCTest
@testable import Switcher

final class SwitcherPanelControllerTests: XCTestCase {
    override class func setUp() {
        _ = NSApplication.shared
    }

    func testSweepingAcrossTheSwitcherKeepsThePreviousWindow() throws {
        let controller = makeController()
        controller.present(windows: windows(5), direction: .forward)

        for index in 0..<5 {
            try movePointer(overWindow: index, in: controller)
        }
        try movePointer(to: NSPoint(x: 5_000, y: 80), in: controller, leavingPanel: true)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 1")
    }

    func testPointingAtAWindowSelectsItRightAway() throws {
        let controller = try controllerWithPointer(overWindow: 3)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 3")
    }

    func testTabContinuesFromThePointersWindow() throws {
        let controller = try controllerWithPointer(overWindow: 3)

        controller.advance(.forward)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 4")
    }

    func testMovingIntoEmptySpaceReturnsToThePreviousWindow() throws {
        let controller = try controllerWithPointer(overWindow: 3)

        try movePointer(to: emptySpace(in: controller), in: controller)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 1")
        let list = try XCTUnwrap(collectionView(in: controller.window?.contentView))
        XCTAssertEqual(list.selectionIndexPaths, [IndexPath(item: 1, section: 0)])
    }

    func testLeavingThePanelReturnsToThePreviousWindow() throws {
        let controller = try controllerWithPointer(overWindow: 3)

        try movePointer(to: NSPoint(x: -50, y: 80), in: controller, leavingPanel: true)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 1")
    }

    func testEmptySpaceKeepsAWindowChosenWithTab() throws {
        let controller = try controllerWithPointer(overWindow: 3)
        controller.advance(.forward)

        try movePointer(to: emptySpace(in: controller), in: controller)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 4")
    }

    func testCrossingTheGapBetweenWindowsKeepsTheHighlight() throws {
        let controller = try controllerWithPointer(overWindow: 3)
        let list = try XCTUnwrap(collectionView(in: controller.window?.contentView))
        let frame = try XCTUnwrap(list.item(at: IndexPath(item: 3, section: 0))).view.frame

        try movePointer(to: list.convert(NSPoint(x: frame.minX - 3, y: frame.midY), to: nil), in: controller)

        XCTAssertEqual(controller.selectedWindow?.title, "Window 3")
    }

    func testManyWindowsClosingAtOnceDoesNotCrash() throws {
        for count in 0...4 {
            let controller = makeController()
            // The crash needs the bottom of a long list to have been on screen.
            controller.present(windows: windows(20), direction: .backward)
            controller.dismiss()

            controller.prepare(windows: windows(count), thumbnails: [:])

            let list = try XCTUnwrap(collectionView(in: controller.window?.contentView))
            XCTAssertEqual(list.numberOfItems(inSection: 0), count)
        }
    }

    /// Keeps the panel from flashing on screen, and the real mouse out of it, while the tests run.
    private func makeController() -> SwitcherPanelController {
        let controller = SwitcherPanelController()
        controller.window?.alphaValue = 0
        controller.window?.ignoresMouseEvents = true
        return controller
    }

    /// A switcher of five windows whose highlight was moved by the pointer.
    private func controllerWithPointer(overWindow index: Int) throws -> SwitcherPanelController {
        let controller = makeController()
        controller.present(windows: windows(5), direction: .forward)
        try movePointer(overWindow: index - 1, in: controller)
        try movePointer(overWindow: index, in: controller)
        XCTAssertEqual(controller.selectedWindow?.title, "Window \(index)")
        return controller
    }

    /// The strip above the windows, next to the "Windows" heading.
    private func emptySpace(in controller: SwitcherPanelController) throws -> NSPoint {
        let bounds = try XCTUnwrap(controller.window?.contentView).bounds
        return NSPoint(x: bounds.midX, y: bounds.maxY - 15)
    }

    /// Tells whatever follows the pointer across the whole panel.
    private func movePointer(
        to location: NSPoint,
        in controller: SwitcherPanelController,
        leavingPanel: Bool = false
    ) throws {
        let panel = try XCTUnwrap(controller.window)
        let area = try XCTUnwrap(panel.contentView?.trackingAreas.first { $0.options.contains(.mouseMoved) })
        let tracker = try XCTUnwrap(area.owner as? NSResponder)
        let event = try pointerEvent(at: location, in: panel)
        if leavingPanel {
            tracker.mouseExited(with: event)
        } else {
            tracker.mouseMoved(with: event)
        }
    }

    private func movePointer(overWindow index: Int, in controller: SwitcherPanelController) throws {
        let panel = try XCTUnwrap(controller.window)
        let list = try XCTUnwrap(collectionView(in: panel.contentView))
        let view = try XCTUnwrap(list.item(at: IndexPath(item: index, section: 0))).view
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.mouseMoved(with: try pointerEvent(at: view.convert(center, to: nil), in: panel))
    }

    private func pointerEvent(at location: NSPoint, in panel: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: location,
            modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ))
    }

    private func windows(_ count: Int) -> [WindowRecord] {
        let icon = NSImage(size: NSSize(width: 32, height: 32))
        return (0..<count).map { index in
            WindowRecord(
                id: CGWindowID(900_000 + index),
                element: AXUIElementCreateSystemWide(),
                application: .current,
                title: "Window \(index)",
                frame: CGRect(x: 0, y: 0, width: 800, height: 600),
                isMinimized: false,
                applicationIcon: icon
            )
        }
    }

    private func collectionView(in view: NSView?) -> NSCollectionView? {
        guard let view else { return nil }
        return view as? NSCollectionView ?? view.subviews.lazy.compactMap(collectionView).first
    }
}
