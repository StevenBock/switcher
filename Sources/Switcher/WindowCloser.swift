import AppKit
import ApplicationServices

final class WindowCloser {
    func close(_ window: WindowRecord) -> Bool {
        AXUIElementSetMessagingTimeout(window.element, 0.1)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window.element,
            kAXCloseButtonAttribute as CFString,
            &value
        ) == .success,
        let value,
        CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return false
        }
        let closeButton = unsafeBitCast(value, to: AXUIElement.self)

        return AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success
    }
}
