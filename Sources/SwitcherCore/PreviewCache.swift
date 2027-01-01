import Foundation

/// Window previews and when each was captured.
///
/// Capturing one app's windows never affects another's. Previews are only dropped by `discard(except:)`,
/// which expects every open window.
public struct PreviewCache<ID: Hashable, Image> {
    private var entries = [ID: (image: Image, capturedAt: Date)]()
    private let maximumAge: TimeInterval

    public init(maximumAge: TimeInterval) {
        self.maximumAge = maximumAge
    }

    public func images(for ids: [ID]) -> [ID: Image] {
        var images = [ID: Image]()
        for id in ids { images[id] = entries[id]?.image }
        return images
    }

    public mutating func store(_ image: Image, for id: ID, capturedAt: Date) {
        entries[id] = (image, capturedAt)
    }

    public func idsNeedingCapture(from ids: [ID], now: Date, onlyMissing: Bool) -> Set<ID> {
        Set(ids.filter { id in
            guard let entry = entries[id] else { return true }
            return !onlyMissing && now.timeIntervalSince(entry.capturedAt) >= maximumAge
        })
    }

    public mutating func discard(except openIDs: Set<ID>) {
        entries = entries.filter { openIDs.contains($0.key) }
    }
}
