import AppKit
import Carbon
import CoreGraphics
import SwitcherCore

final class KeyboardInterceptor {
    var onInvoke: ((SwitchDirection) -> Void)?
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
    private var sessionIsActive = false
    private let sessionLock = NSLock()

    private static let tabKeyCode: Int64 = 48
    private static let escapeKeyCode: Int64 = 53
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
        setSessionActive(false)
    }

    func endSession() {
        setSessionActive(false)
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
            UInt32(Self.tabKeyCode),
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

    private func handleHotKey(_ event: EventRef) -> OSStatus {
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

        let direction: SwitchDirection
        switch identifier.id {
        case Self.forwardHotKeyID:
            direction = .forward
        case Self.backwardHotKeyID:
            direction = .backward
        default:
            return OSStatus(eventNotHandledErr)
        }

        setSessionActive(true)
        onInvoke?(direction)
        return noErr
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

    private func handleKeyboard(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyboardTap { CGEvent.tapEnable(tap: keyboardTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let commandIsDown = flags.contains(.maskCommand)
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        if type == .flagsChanged, isSessionActive(), !commandIsDown {
            setSessionActive(false)
            DispatchQueue.main.async { [weak self] in self?.onCommit?() }
            return Unmanaged.passUnretained(event)
        }

        if keyCode == Self.escapeKeyCode, type == .keyDown, isSessionActive() {
            setSessionActive(false)
            DispatchQueue.main.async { [weak self] in self?.onCancel?() }
            return nil
        }

        if isSessionActive(), let direction = KeyboardNavigation.direction(forKeyCode: keyCode) {
            if type == .keyDown {
                DispatchQueue.main.async { [weak self] in self?.onInvoke?(direction) }
            }
            return nil
        }

        // Cmd+Tab itself is owned by RegisterEventHotKey. Passing it onward lets Carbon deliver the
        // press on the main event loop; the disabled native symbolic hot key cannot open the Dock UI.
        return Unmanaged.passUnretained(event)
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

        guard isSessionActive() else { return Unmanaged.passUnretained(event) }

        if shouldCancelForMouseDown?() != false {
            setSessionActive(false)
            DispatchQueue.main.async { [weak self] in self?.onCancel?() }
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown, let window = windowAtMouseLocation?() {
            setSessionActive(false)
            releaseCommandModifier()
            DispatchQueue.main.async { [weak self] in self?.onWindowClick?(window) }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func isSessionActive() -> Bool {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return sessionIsActive
    }

    private func setSessionActive(_ active: Bool) {
        sessionLock.lock()
        sessionIsActive = active
        sessionLock.unlock()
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
        return interceptor.handleHotKey(event)
    }
}
