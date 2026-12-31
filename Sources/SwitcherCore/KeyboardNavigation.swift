import Foundation

public enum KeyboardNavigation {
    // macOS hardware-independent virtual key codes.
    private static let leftArrow: Int64 = 123
    private static let rightArrow: Int64 = 124
    private static let downArrow: Int64 = 125
    private static let upArrow: Int64 = 126

    public static func direction(forKeyCode keyCode: Int64) -> SwitchDirection? {
        switch keyCode {
        case rightArrow, downArrow:
            return .forward
        case leftArrow, upArrow:
            return .backward
        default:
            return nil
        }
    }
}
