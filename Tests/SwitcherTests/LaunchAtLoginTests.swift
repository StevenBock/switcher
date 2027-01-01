import AppKit
import XCTest
@testable import Switcher

final class LaunchAtLoginTests: XCTestCase {
    override class func setUp() {
        _ = NSApplication.shared
    }

    func testDevelopmentBuildCannotToggleLaunchAtLogin() throws {
        XCTAssertFalse(try launchAtLoginItem(isInstalledCopy: false).isEnabled)
    }

    func testInstalledCopyCanToggleLaunchAtLogin() throws {
        XCTAssertTrue(try launchAtLoginItem(isInstalledCopy: true).isEnabled)
    }

    func testOnlyCopiesInAnApplicationsFolderAreInstalled() {
        let home = FileManager.default.homeDirectoryForCurrentUser

        XCTAssertTrue(LoginItemController.isInstalled(URL(fileURLWithPath: "/Applications/Switcher.app")))
        XCTAssertTrue(LoginItemController.isInstalled(home.appendingPathComponent("Applications/Switcher.app")))
        XCTAssertFalse(LoginItemController.isInstalled(home.appendingPathComponent("switcher/build/Switcher.app")))
        XCTAssertFalse(LoginItemController.isInstalled(URL(fileURLWithPath: "/ApplicationsOld/Switcher.app")))
    }

    private func launchAtLoginItem(isInstalledCopy: Bool) throws -> NSMenuItem {
        let delegate = AppDelegate()
        let menu = delegate.makeStatusMenu(isInstalledCopy: isInstalledCopy)
        // AppKit does this as the menu opens, and by default it re-enables items.
        withExtendedLifetime(delegate) { menu.update() }
        return try XCTUnwrap(menu.items.first { $0.title.hasPrefix("Launch at Login") })
    }
}
