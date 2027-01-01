/// Modifier keys that matter to a switcher session.
public struct SessionModifiers: OptionSet {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let command = SessionModifiers(rawValue: 1 << 0)
    public static let shift = SessionModifiers(rawValue: 1 << 1)
    public static let option = SessionModifiers(rawValue: 1 << 2)
    public static let control = SessionModifiers(rawValue: 1 << 3)
}

/// The keyboard side of a hold-Command session.
///
/// The event tap sees every key on its own thread. Tab presses also reach the main thread as hot keys,
/// which can be much later when the main thread is busy. This keeps the two in step: releasing Command
/// ends the session only after every Tab press before the release has been handled.
public struct SwitcherSession: Equatable {
    public enum KeyEvent: Equatable {
        case keyDown(Int64, isRepeat: Bool = false)
        case keyUp(Int64)
        case modifiersChanged
    }

    /// What to do with an event the tap has received.
    public enum Response: Equatable {
        /// Deliver it unchanged.
        case pass
        /// Hide it from the front app.
        case swallow
        /// Hide it and move the selection.
        case move(SwitchDirection)
        /// The session is over. `takeEnding()` says how.
        case ended(swallowingKey: Bool)
        /// Deliver it. Command is up, but this hot key, counted from the first ever, is still on its way to
        /// the main thread.
        case waitingForHotKey(Int)
    }

    public enum Ending: Equatable {
        case commit
        case cancel
    }

    // macOS hardware-independent virtual key codes.
    public static let tabKey: Int64 = 48
    private static let escapeKey: Int64 = 53
    /// 3, 4, 5, and 6, which macOS itself combines with Cmd+Shift to take screenshots.
    private static let screenshotKeys: Set<Int64> = [20, 21, 22, 23]

    public private(set) var isActive = false
    private var commandIsDown = false
    private var tabPressesInFlight = 0
    private var hotKeysArrived = 0
    private var ending: Ending?

    public init() {}

    public mutating func handle(_ event: KeyEvent, modifiers: SessionModifiers) -> Response {
        let commandWasDown = commandIsDown
        commandIsDown = modifiers.contains(.command)
        guard commandIsDown else {
            if case .keyDown = event { return endAfterRelease(userIsTyping: true) }
            return endAfterRelease(userIsTyping: false)
        }
        // Don't let a press that macOS never delivered hold up every later session.
        if !commandWasDown { tabPressesInFlight = 0 }

        switch event {
        case .modifiersChanged:
            return .pass
        case let .keyUp(key):
            return isActive && KeyboardNavigation.direction(forKeyCode: key) != nil ? .swallow : .pass
        case let .keyDown(key, isRepeat):
            if key == Self.tabKey {
                // macOS only turns this into a hot key if it gets through. The hot keys are exactly Cmd+Tab
                // and Cmd+Shift+Tab, and holding Tab doesn't repeat them.
                if !isRepeat, modifiers.isDisjoint(with: [.option, .control]) { tabPressesInFlight += 1 }
                return .pass
            }
            guard isActive else { return .pass }
            if key == Self.escapeKey { return end(.cancel, swallowingKey: true) }
            if let direction = KeyboardNavigation.direction(forKeyCode: key) { return .move(direction) }
            // Anything else is a shortcut meant for the switcher, so the front app must not act on it.
            let isScreenshot = modifiers.contains(.shift) && Self.screenshotKeys.contains(key)
            return isScreenshot ? .pass : .swallow
        }
    }

    /// Call when the hot key for a Tab press arrives, before acting on it.
    public mutating func hotKeyArrived() {
        tabPressesInFlight = max(0, tabPressesInFlight - 1)
        hotKeysArrived += 1
        isActive = true
    }

    /// Call after acting on a hot key. Ends the session if Command was released in the meantime.
    public mutating func hotKeyHandled() -> Response {
        commandIsDown ? .pass : endAfterRelease(userIsTyping: false)
    }

    /// Ends the session if it is still waiting for this hot key, which macOS evidently never delivered.
    public mutating func stopWaiting(forHotKey number: Int) -> Response {
        guard number > hotKeysArrived, !commandIsDown else { return .pass }
        tabPressesInFlight = 0
        return endAfterRelease(userIsTyping: false)
    }

    /// Returns how the session ended, the first time it is asked.
    public mutating func takeEnding() -> Ending? {
        defer { ending = nil }
        return ending
    }

    /// Ends the session for a reason other than the keyboard, such as a click.
    public mutating func end() {
        isActive = false
        ending = nil
    }

    private mutating func endAfterRelease(userIsTyping: Bool) -> Response {
        guard isActive else { return .pass }
        guard tabPressesInFlight == 0 else { return .waitingForHotKey(hotKeysArrived + 1) }
        // Typing without Command means its release was missed. The user has moved on, so don't switch.
        return end(userIsTyping ? .cancel : .commit, swallowingKey: false)
    }

    private mutating func end(_ ending: Ending, swallowingKey: Bool) -> Response {
        isActive = false
        self.ending = ending
        return .ended(swallowingKey: swallowingKey)
    }
}
