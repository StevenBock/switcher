public struct PointerLocation: Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Prevents a panel appearing beneath a stationary cursor from being treated as pointer navigation.
public struct PointerMovementGate {
    private var initialLocation: PointerLocation?

    public init() {}

    public mutating func reset(at location: PointerLocation) {
        initialLocation = location
    }

    public mutating func clear() {
        initialLocation = nil
    }

    public mutating func allowsSelection(at location: PointerLocation, tolerance: Double = 0.5) -> Bool {
        guard let initialLocation else { return true }
        let moved = abs(location.x - initialLocation.x) > tolerance
            || abs(location.y - initialLocation.y) > tolerance
        guard moved else { return false }
        self.initialLocation = nil
        return true
    }
}
