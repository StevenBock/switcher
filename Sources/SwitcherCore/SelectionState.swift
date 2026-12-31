import Foundation

public enum SwitchDirection: Equatable {
    case forward
    case backward
}

/// Pure selection state for a Windows-style hold-the-modifier switcher session.
public struct SelectionState: Equatable {
    public private(set) var count: Int
    public private(set) var selectedIndex: Int?

    public init(count: Int, direction: SwitchDirection) {
        self.count = max(0, count)
        guard count > 0 else {
            selectedIndex = nil
            return
        }

        // The MRU item at index zero is normally the window already in front.
        if count == 1 {
            selectedIndex = 0
        } else {
            selectedIndex = direction == .forward ? 1 : count - 1
        }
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
    }

    public mutating func select(_ index: Int) {
        guard index >= 0, index < count else { return }
        selectedIndex = index
    }
}
