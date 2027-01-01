import Foundation

/// A switch that Switcher has requested and macOS may not have finished.
///
/// For a moment after a switch, the system still reports the old window in front. Believing it would make
/// a quick second Cmd+Tab pick the window that is already on its way, instead of going back.
public struct PendingSwitch<ID: Hashable>: Equatable {
    private static var gracePeriod: TimeInterval { 1 }

    private let from: ID?
    private let to: ID
    private let requestedAt: TimeInterval

    public init(from: ID?, to: ID, requestedAt: TimeInterval) {
        self.from = from
        self.to = to
        self.requestedAt = requestedAt
    }

    /// Returns the window to treat as being in front, given what the system reports.
    public func resolve(_ reported: FrontWindow<ID>, now: TimeInterval) -> FrontWindow<ID> {
        guard now - requestedAt < Self.gracePeriod else { return reported }
        // Any window other than the old one means something newer happened, such as a click.
        if case let .window(id) = reported, id != from { return reported }
        return .window(to)
    }
}
