import AppKit
import ApplicationServices

final class WindowActivator {
    func activate(_ window: WindowRecord) {
        if window.isMinimized {
            AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }

        let appElement = AXUIElementCreateApplication(window.application.processIdentifier)
        // Busy apps stay listed. By default, each call to one could hold up the main thread for seconds.
        AXUIElementSetMessagingTimeout(appElement, 0.1)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, window.element)
        window.application.activate(options: [.activateAllWindows])
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)

        // Some applications accept focus only after their activation has reached the next run-loop turn.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            AXUIElementSetAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, window.element)
            AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        }
    }
}
