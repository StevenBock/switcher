import Foundation

public struct PointerLocation: Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Keeps the window the keys selected until the pointer really moves, since the switcher often opens under it.
public struct PointerMovementGate {
    /// Ignores a hand that is only resting on the mouse.
    private static let minimumDistance = 4.0

    private var startLocation: PointerLocation?

    public init() {}

    /// Call when a key opens the switcher or moves the selection.
    public mutating func reset(at location: PointerLocation) {
        startLocation = location
    }

    public mutating func clear() {
        startLocation = nil
    }

    public mutating func allowsSelection(at location: PointerLocation) -> Bool {
        guard let startLocation else { return true }
        let distance = hypot(location.x - startLocation.x, location.y - startLocation.y)
        guard distance >= Self.minimumDistance else { return false }
        self.startLocation = nil
        return true
    }
}
