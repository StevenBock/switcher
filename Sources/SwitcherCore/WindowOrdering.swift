import Foundation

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

    public mutating func promote(_ id: ID) {
        orderedIDs.removeAll { $0 == id }
        orderedIDs.insert(id, at: 0)
    }

    private static func uniqued(_ values: [ID]) -> [ID] {
        var seen = Set<ID>()
        return values.filter { seen.insert($0).inserted }
    }
}
