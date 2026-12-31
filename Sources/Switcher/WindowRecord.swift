import AppKit
import ApplicationServices
import CoreGraphics

final class WindowRecord {
    let id: CGWindowID
    let element: AXUIElement
    let application: NSRunningApplication
    let title: String
    let frame: CGRect
    let isMinimized: Bool
    let applicationIcon: NSImage

    init(
        id: CGWindowID,
        element: AXUIElement,
        application: NSRunningApplication,
        title: String,
        frame: CGRect,
        isMinimized: Bool,
        applicationIcon: NSImage? = nil
    ) {
        self.id = id
        self.element = element
        self.application = application
        self.title = title
        self.frame = frame
        self.isMinimized = isMinimized
        self.applicationIcon = applicationIcon
            ?? application.icon
            ?? NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
            ?? NSImage()
    }

    var applicationName: String {
        application.localizedName ?? "Application"
    }

}
