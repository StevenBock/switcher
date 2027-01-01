import Foundation

/// Decides which of two running copies of Switcher keeps Cmd+Tab.
///
/// The newest wins, so opening a rebuilt copy replaces the one before it. Comparing start times, rather
/// than having each copy quit any other it finds, keeps two copies that start together from both quitting.
public struct RunningCopy: Equatable {
    private let processIdentifier: Int32
    private let startedAt: Date?

    /// - Parameter startedAt: Nil if the process has already exited.
    public init(processIdentifier: Int32, startedAt: Date?) {
        self.processIdentifier = processIdentifier
        self.startedAt = startedAt
    }

    public func replaces(_ other: RunningCopy) -> Bool {
        let start = startedAt ?? .distantPast
        let otherStart = other.startedAt ?? .distantPast
        return start == otherStart ? processIdentifier > other.processIdentifier : start > otherStart
    }
}
