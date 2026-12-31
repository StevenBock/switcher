public enum DockHoverAction<ID: Equatable>: Equatable {
    case none
    case scheduleShow(ID)
    case cancelPendingShow
    case scheduleHide
    case cancelPendingHide
}

/// Keeps Dock-item hover and preview-panel hover from fighting over presentation timing.
public struct DockHoverState<ID: Equatable> {
    public private(set) var dockItem: ID?
    public private(set) var previewContainsPointer = false

    public init() {}

    public mutating func pointerMoved(over item: ID?) -> DockHoverAction<ID> {
        guard item != dockItem else {
            return item == nil ? .none : .cancelPendingHide
        }

        dockItem = item
        if let item {
            return .scheduleShow(item)
        }
        return previewContainsPointer ? .cancelPendingShow : .scheduleHide
    }

    public mutating func setPreviewContainsPointer(_ containsPointer: Bool) -> DockHoverAction<ID> {
        previewContainsPointer = containsPointer
        if containsPointer {
            return .cancelPendingHide
        }
        return dockItem == nil ? .scheduleHide : .cancelPendingHide
    }

    public mutating func previewClosed() {
        previewContainsPointer = false
    }

    public mutating func reset() {
        dockItem = nil
        previewContainsPointer = false
    }
}
