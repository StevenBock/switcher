import Foundation

/// What the front app reports about its focused window when a session starts.
public enum FrontWindow<ID: Hashable>: Equatable {
    case window(ID)
    /// The app answered, and none of the listed windows has focus.
    case noWindow
    /// The app didn't answer.
    case unknown
}

/// Maintains a stable most-recently-used order while windows appear and disappear.
public struct WindowOrdering<ID: Hashable> {
    public private(set) var orderedIDs: [ID]

    public init(orderedIDs: [ID] = []) {
        self.orderedIDs = Self.uniqued(orderedIDs)
    }

    public mutating func merge(discoveredIDs: [ID], focusedID: ID?) -> [ID] {
        let discovered = Self.uniqued(discoveredIDs)
        let live = Set(discovered)
        var result = orderedIDs.filter(live.contains)

        for id in discovered where !result.contains(id) {
            result.append(id)
        }

        if let focusedID, live.contains(focusedID) {
            result.removeAll { $0 == focusedID }
            result.insert(focusedID, at: 0)
        }

        orderedIDs = result
        return result
    }

    /// Orders windows for a new session around the window that is in front right now.
    public mutating func beginSession(
        discoveredIDs: [ID],
        front: FrontWindow<ID>,
        frontAppIDs: Set<ID>
    ) -> (orderedIDs: [ID], frontWindowIsFirst: Bool) {
        switch front {
        case let .window(id):
            let ordered = merge(discoveredIDs: discoveredIDs, focusedID: id)
            return (ordered, ordered.first == id)
        case .noWindow:
            // A sheet or panel can hold focus while its app's listed window is still the one in front.
            let ordered = merge(discoveredIDs: discoveredIDs, focusedID: nil)
            return (ordered, ordered.first.map(frontAppIDs.contains) ?? false)
        case .unknown:
            // The best guess is the window of that app the user had most recently.
            let recent = merge(discoveredIDs: discoveredIDs, focusedID: nil).first(where: frontAppIDs.contains)
            return (merge(discoveredIDs: discoveredIDs, focusedID: recent), recent != nil)
        }
    }

    public mutating func promote(_ id: ID) {
        orderedIDs.removeAll { $0 == id }
        orderedIDs.insert(id, at: 0)
    }

    private static func uniqued(_ values: [ID]) -> [ID] {
        var seen = Set<ID>()
        return values.filter { seen.insert($0).inserted }
    }
}
