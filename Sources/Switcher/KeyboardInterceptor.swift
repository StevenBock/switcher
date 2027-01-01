import AppKit
import Carbon
import CoreGraphics
import SwitcherCore

final class KeyboardInterceptor {
    /// Cmd+Tab was pressed.
    var onInvoke: ((SwitchDirection) -> Void)?
    /// An arrow key was pressed while the switcher is open.
    var onMove: ((SwitchDirection) -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    var onFailure: (() -> Void)?
    var shouldCancelForMouseDown: (() -> Bool)?
    var windowAtMouseLocation: (() -> WindowRecord?)?
    var onWindowClick: ((WindowRecord) -> Void)?
    var dockActionAtMouseLocation: (() -> DockPreviewAction?)?
    var onDockWindowClick: ((WindowRecord) -> Void)?
    var onDockWindowClose: ((WindowRecord) -> Void)?

    private var keyboardTap: CFMachPort?
    private var keyboardRunLoopSource: CFRunLoopSource?
    private var keyboardRunLoop: CFRunLoop?
    private var keyboardThread: Thread?
    private var keyboardLoopStarted = false
    private var hotKeyEventHandler: EventHandlerRef?
    private var hotKeyRefs = [EventHotKeyRef]()
    private var mouseTap: CFMachPort?
    private var mouseRunLoopSource: CFRunLoopSource?
    private var healthTimer: Timer?
    private var failureReported = false
    /// Used by both the event tap's thread and the main thread. Only touch it through `withSession`.
    private var session = SwitcherSession()
    private let sessionLock = NSLock()

    private static let commandKeyCodes: [CGKeyCode] = [55, 54]
    private static let hotKeySignature: OSType = 0x5357_5452 // SWTR
    private static let forwardHotKeyID: UInt32 = 1
    private static let backwardHotKeyID: UInt32 = 2

    func start() -> Bool {
        guard keyboardTap == nil, mouseTap == nil else { return true }

        let keyboardMask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let mouseMask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.otherMouseDown.rawValue)

        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let keyboardTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: keyboardMask,
            callback: Self.keyboardEventCallback,
            userInfo: pointer
        ), let mouseTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mouseMask,
            callback: Self.mouseEventCallback,
            userInfo: pointer
        ) else {
            return false
        }

        guard let mouseSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, mouseTap, 0) else {
            CGEvent.tapEnable(tap: keyboardTap, enable: false)
            CGEvent.tapEnable(tap: mouseTap, enable: false)
            return false
        }

        self.keyboardTap = keyboardTap
        self.mouseTap = mouseTap
        mouseRunLoopSource = mouseSource
        CFRunLoopAddSource(CFRunLoopGetMain(), mouseSource, .commonModes)
        CGEvent.tapEnable(tap: mouseTap, enable: true)

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.runKeyboardEventLoop(tap: keyboardTap, ready: ready)
        }
        thread.name = "Switcher keyboard event tap"
        thread.qualityOfService = .userInteractive
        keyboardThread = thread
        thread.start()

        guard ready.wait(timeout: .now() + 2) == .success, keyboardLoopStarted else {
            stop()
            return false
        }

        guard installHotKeys() else {
            stop()
            return false
        }

        failureReported = false
        startHealthMonitor()
        return true
    }

    func stop() {
        healthTimer?.invalidate()
        healthTimer = nil

        hotKeyRefs.forEach { UnregisterEventHotKey($0) }
        hotKeyRefs.removeAll()
        if let hotKeyEventHandler {
            RemoveEventHandler(hotKeyEventHandler)
        }
        hotKeyEventHandler = nil

        if let source = mouseRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let mouseTap {
            CGEvent.tapEnable(tap: mouseTap, enable: false)
        }
        if let keyboardTap {
            CGEvent.tapEnable(tap: keyboardTap, enable: false)
        }
        if let keyboardRunLoop {
            CFRunLoopStop(keyboardRunLoop)
            CFRunLoopWakeUp(keyboardRunLoop)
        }

        mouseRunLoopSource = nil
        mouseTap = nil
        keyboardTap = nil
        keyboardThread = nil
        keyboardLoopStarted = false
        failureReported = false
        withSession { $0 = SwitcherSession() }
    }

    func endSession() {
        withSession { $0.end() }
    }

    private func installHotKeys() -> Bool {
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        var eventTypes = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            ),
        ]
        var handler: EventHandlerRef?
        guard InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyEventCallback,
            eventTypes.count,
            &eventTypes,
            pointer,
            &handler
        ) == noErr, let handler else {
            return false
        }
        hotKeyEventHandler = handler

        guard registerHotKey(id: Self.forwardHotKeyID, modifiers: UInt32(cmdKey)),
              registerHotKey(id: Self.backwardHotKeyID, modifiers: UInt32(cmdKey | shiftKey)) else {
            return false
        }
        return true
    }

    private func registerHotKey(id: UInt32, modifiers: UInt32) -> Bool {
        let identifier = EventHotKeyID(signature: Self.hotKeySignature, id: id)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(SwitcherSession.tabKey),
            modifiers,
            identifier,
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else {
            NSLog("Switcher: failed to register hot key %u (%d)", id, status)
            return false
        }
        hotKeyRefs.append(reference)
        return true
    }

    private func handleHotKeyEvent(_ event: EventRef) -> OSStatus {
        var identifier = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &identifier
        )
        guard status == noErr, identifier.signature == Self.hotKeySignature else {
            return OSStatus(eventNotHandledErr)
        }

        switch identifier.id {
        case Self.forwardHotKeyID:
            handleHotKey(.forward)
        case Self.backwardHotKeyID:
            handleHotKey(.backward)
        default:
            return OSStatus(eventNotHandledErr)
        }
        return noErr
    }

    func handleHotKey(_ direction: SwitchDirection) {
        // The previous session may be over but still waiting for its turn on the main queue.
        finishEndedSession()
        withSession { $0.hotKeyArrived() }
        onInvoke?(direction)
        carryOut(withSession { $0.hotKeyHandled() })
    }

    private func runKeyboardEventLoop(tap: CFMachPort, ready: DispatchSemaphore) {
        autoreleasepool {
            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
                ready.signal()
                return
            }

            let runLoop = CFRunLoopGetCurrent()
            keyboardRunLoop = runLoop
            keyboardRunLoopSource = source
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            keyboardLoopStarted = true
            ready.signal()
            CFRunLoopRun()
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            keyboardRunLoopSource = nil
            keyboardRunLoop = nil
        }
    }

    private func startHealthMonitor() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkTapHealth()
        }
        healthTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func checkTapHealth() {
        let keyboardHealthy = ensureEnabled(keyboardTap, name: "keyboard")
        let mouseHealthy = ensureEnabled(mouseTap, name: "mouse")
        guard keyboardHealthy, mouseHealthy else {
            guard !failureReported else { return }
            failureReported = true
            NSLog("Switcher: event tap recovery failed; restoring native Cmd+Tab")
            onFailure?()
            return
        }
        failureReported = false
    }

    private func ensureEnabled(_ tap: CFMachPort?, name: String) -> Bool {
        guard let tap else { return false }
        guard !CGEvent.tapIsEnabled(tap: tap) else { return true }
        CGEvent.tapEnable(tap: tap, enable: true)
        let recovered = CGEvent.tapIsEnabled(tap: tap)
        NSLog("Switcher: %@ event tap %@", name, recovered ? "re-enabled" : "remains disabled")
        return recovered
    }

    func handleKeyboard(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyboardTap { CGEvent.tapEnable(tap: keyboardTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let keyEvent: SwitcherSession.KeyEvent
        switch type {
        case .flagsChanged:
            keyEvent = .modifiersChanged
        case .keyUp:
            keyEvent = .keyUp(keyCode)
        default:
            keyEvent = .keyDown(keyCode, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        }

        let response = withSession { $0.handle(keyEvent, modifiers: SessionModifiers(event.flags)) }
        return carryOut(response) ? Unmanaged.passUnretained(event) : nil
    }

    /// Returns whether the front app should receive the key behind the response.
    @discardableResult
    private func carryOut(_ response: SwitcherSession.Response) -> Bool {
        switch response {
        case .pass:
            return true
        case .swallow:
            return false
        case let .move(direction):
            DispatchQueue.main.async { [weak self] in self?.onMove?(direction) }
            return false
        case let .ended(swallowingKey):
            DispatchQueue.main.async { [weak self] in self?.finishEndedSession() }
            return !swallowingKey
        case let .waitingForHotKey(number):
            // The hot key arrives as soon as the main thread is free. Starting the clock there keeps a busy
            // main thread from looking like a hot key that will never come.
            DispatchQueue.main.async { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard let self else { return }
                    self.carryOut(self.withSession { $0.stopWaiting(forHotKey: number) })
                }
            }
            return true
        }
    }

    private func finishEndedSession() {
        switch withSession({ $0.takeEnding() }) {
        case .commit:
            onCommit?()
        case .cancel:
            onCancel?()
        case nil:
            break
        }
    }

    private func handleMouse(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown, let action = dockActionAtMouseLocation?() {
            DispatchQueue.main.async { [weak self] in
                switch action {
                case let .activate(window):
                    self?.onDockWindowClick?(window)
                case let .close(window):
                    self?.onDockWindowClose?(window)
                }
            }
            return nil
        }

        guard withSession({ $0.isActive }) else { return Unmanaged.passUnretained(event) }

        if shouldCancelForMouseDown?() != false {
            endSession()
            DispatchQueue.main.async { [weak self] in self?.onCancel?() }
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown, let window = windowAtMouseLocation?() {
            endSession()
            releaseCommandModifier()
            DispatchQueue.main.async { [weak self] in self?.onWindowClick?(window) }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func withSession<Result>(_ body: (inout SwitcherSession) -> Result) -> Result {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return body(&session)
    }

    private func releaseCommandModifier() {
        let pressedKeyCodes = Self.commandKeyCodes.filter {
            CGEventSource.keyState(.combinedSessionState, key: $0)
        }
        let keyCodes = pressedKeyCodes.isEmpty ? [Self.commandKeyCodes[0]] : pressedKeyCodes

        for keyCode in keyCodes {
            guard let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else { continue }
            keyUp.flags = []
            keyUp.post(tap: .cghidEventTap)
        }
    }

    private static let keyboardEventCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let interceptor = Unmanaged<KeyboardInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
        return interceptor.handleKeyboard(type: type, event: event)
    }

    private static let mouseEventCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let interceptor = Unmanaged<KeyboardInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
        return interceptor.handleMouse(type: type, event: event)
    }

    private static let hotKeyEventCallback: EventHandlerUPP = { _, event, userInfo in
        guard let event, let userInfo else { return OSStatus(eventNotHandledErr) }
        let interceptor = Unmanaged<KeyboardInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
        return interceptor.handleHotKeyEvent(event)
    }
}

private extension SessionModifiers {
    init(_ flags: CGEventFlags) {
        self = []
        if flags.contains(.maskCommand) { insert(.command) }
        if flags.contains(.maskShift) { insert(.shift) }
        if flags.contains(.maskAlternate) { insert(.option) }
        if flags.contains(.maskControl) { insert(.control) }
    }
}
