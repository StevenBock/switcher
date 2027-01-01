/// Keeps windows listed while their app is too busy to describe them.
///
/// A window that drops out of the list for one refresh comes back at the end of the
/// most-recently-used order, so a brief stall would otherwise lose the app's place.
public enum WindowCarryOver {
    /// What an app failed to answer during a refresh.
    public enum Unanswered<ID: Hashable> {
        /// Which windows it has.
        case windowList
        /// Questions about these windows.
        case windows(Set<ID>)
    }

    public static func merge<ID: Hashable, Window>(
        found: [ID: Window],
        unanswered: Unanswered<ID>,
        previous: [ID: Window],
        stillExists: (ID) -> Bool
    ) -> [ID: Window] {
        switch unanswered {
        case .windowList:
            return previous.filter { stillExists($0.key) }
        case let .windows(ids):
            var result = found
            for id in ids where stillExists(id) {
                if let last = previous[id] { result[id] = last }
            }
            return result
        }
    }
}
