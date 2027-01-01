import Foundation

public enum SwitchDirection: Equatable {
    case forward
    case backward
}

/// Pure selection state for a Windows-style hold-the-modifier switcher session.
public struct SelectionState: Equatable {
    public private(set) var count: Int
    public private(set) var selectedIndex: Int?
    /// What the keys last selected. The pointer only borrows the selection from it.
    private var keyboardIndex: Int?

    /// - Parameters:
    ///   - frontWindowIsFirst: Whether index zero is the window already in front. It isn't when the front
    ///     app has no window, for example after its last one closes or the desktop is clicked.
    ///   - isMinimized: Whether the window at an index is minimized. Only used when no listed window is in
    ///     front, so a window the user just put away isn't brought straight back.
    public init(
        count: Int,
        direction: SwitchDirection,
        frontWindowIsFirst: Bool = true,
        isMinimized: (Int) -> Bool = { _ in false }
    ) {
        self.count = max(0, count)
        guard count > 0 else {
            selectedIndex = nil
            return
        }

        switch direction {
        case .backward:
            selectedIndex = count - 1
        case .forward where frontWindowIsFirst:
            selectedIndex = min(1, count - 1)
        case .forward:
            selectedIndex = (0..<count).first { !isMinimized($0) } ?? 0
        }
        keyboardIndex = selectedIndex
    }

    public mutating func advance(_ direction: SwitchDirection) {
        guard count > 0 else { return }
        let current = selectedIndex ?? 0
        switch direction {
        case .forward:
            selectedIndex = (current + 1) % count
        case .backward:
            selectedIndex = (current - 1 + count) % count
        }
        keyboardIndex = selectedIndex
    }

    /// Selects the window under the pointer.
    public mutating func select(_ index: Int) {
        guard index >= 0, index < count else { return }
        selectedIndex = index
    }

    /// Call when the pointer is no longer over a window.
    public mutating func returnToKeyboardSelection() {
        selectedIndex = keyboardIndex
    }
}
