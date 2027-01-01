import AppKit
import ApplicationServices
import CoreGraphics
import SwitcherCore

@_silgen_name("_AXUIElementGetWindow")
private func AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Creates an Accessibility element from a remote token. Used to reach windows on other Spaces,
/// which `kAXWindowsAttribute` omits.
@_silgen_name("_AXUIElementCreateWithRemoteToken")
private func AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

/// Reads one Accessibility element, and remembers whether its app was too busy to answer.
private struct ElementReader {
    let element: AXUIElement
    private(set) var appWasBusy = false

    init(_ element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, 0.1)
    }

    mutating func attribute<T>(_ name: String, as type: T.Type = T.self) -> T? {
        var value: CFTypeRef?
        guard succeeded(AXUIElementCopyAttributeValue(element, name as CFString, &value)), let value else {
            return nil
        }
        return value as? T
    }

    mutating func windowID() -> CGWindowID? {
        var windowID = CGWindowID(0)
        guard succeeded(AXUIElementGetWindow(element, &windowID)), windowID != 0 else { return nil }
        return windowID
    }

    mutating func frame() -> CGRect {
        guard
            let positionValue = attribute(kAXPositionAttribute, as: AXValue.self),
            let sizeValue = attribute(kAXSizeAttribute, as: AXValue.self)
        else {
            return .zero
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue, .cgPoint, &position)
        AXValueGetValue(sizeValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }

    private mutating func succeeded(_ error: AXError) -> Bool {
        if error == .cannotComplete { appWasBusy = true }
        return error == .success
    }
}

/// Continuously builds window state away from the keyboard callback. All cache and MRU mutations happen
/// on main; expensive Accessibility calls run on one serial utility queue.
final class WindowRepository {
    private struct DiscoveryResult {
        let recordsByID: [CGWindowID: WindowRecord]
        let focusedID: CGWindowID?
    }

    private var ordering = WindowOrdering<CGWindowID>()
    private var dockOrderings = [pid_t: WindowOrdering<CGWindowID>]()
    private var recordsByID = [CGWindowID: WindowRecord]()
    private var focusedID: CGWindowID?
    private var pendingSwitch: PendingSwitch<CGWindowID>?
    private var timer: DispatchSourceTimer?
    private var workspaceObservers = [NSObjectProtocol]()
    private var onRefresh: (([WindowRecord]) -> Void)?
    private var iconCache = [String: NSImage]()
    private let discoveryQueue = DispatchQueue(label: "com.steven.switcher.window-discovery", qos: .utility)

    // Discovery-queue state. Accessibility only lists windows on the current Space, so elements
    // seen earlier are kept for windows that Core Graphics reports still exist elsewhere.
    private var cachedElements = [CGWindowID: (pid: pid_t, element: AXUIElement)]()
    private var remoteTokenSearches = [pid_t: Set<CGWindowID>]()
    private var lastRecords = [CGWindowID: WindowRecord]()

    func start(onRefresh: @escaping ([WindowRecord]) -> Void) {
        guard timer == nil else { return }
        self.onRefresh = onRefresh

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.requestRefresh()
            }
        }

        let timer = DispatchSource.makeTimerSource(queue: discoveryQueue)
        timer.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in self?.discoverAndPublish() }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(center.removeObserver)
        workspaceObservers.removeAll()
        onRefresh = nil
    }

    /// Returns only already-cached values and performs no cross-process calls.
    func snapshot() -> [WindowRecord] {
        let ids = ordering.merge(discoveredIDs: Array(recordsByID.keys), focusedID: focusedID)
        return ids.compactMap { recordsByID[$0] }
    }

    /// Returns the windows for a new switcher session, and whether the first one is the window in front.
    ///
    /// The cache can be two seconds old, so this asks the front app which window has focus. That is a few
    /// short calls to one app, and everything else still comes from the cache.
    func beginSession() -> (windows: [WindowRecord], frontWindowIsFirst: Bool) {
        let application = NSWorkspace.shared.frontmostApplication
        let reported = application.map(frontWindow) ?? .noWindow
        if let application, reported != .unknown { forgetClosedWindows(of: application) }
        let front = pendingSwitch?.resolve(reported, now: ProcessInfo.processInfo.systemUptime) ?? reported
        switch front {
        case let .window(id):
            focusedID = id
        case .noWindow:
            focusedID = nil
        case .unknown:
            break
        }

        let frontAppWindows = recordsByID.filter {
            $0.value.application.processIdentifier == application?.processIdentifier
        }
        let session = ordering.beginSession(
            discoveredIDs: Array(recordsByID.keys),
            front: front,
            frontAppIDs: Set(frontAppWindows.keys)
        )
        return (session.orderedIDs.compactMap { recordsByID[$0] }, session.frontWindowIsFirst)
    }

    func snapshot(for application: NSRunningApplication) -> [WindowRecord] {
        snapshot().filter { $0.application.processIdentifier == application.processIdentifier }
    }

    /// Preserves each application's first-presented Dock order while Cmd+Tab remains MRU-ordered.
    func dockSnapshot(for application: NSRunningApplication) -> [WindowRecord] {
        let processIdentifier = application.processIdentifier
        let discovered = snapshot(for: application)
        var dockOrdering = dockOrderings[processIdentifier] ?? WindowOrdering<CGWindowID>()
        let orderedIDs = dockOrdering.merge(discoveredIDs: discovered.map(\.id), focusedID: nil)
        dockOrderings[processIdentifier] = dockOrdering
        return orderedIDs.compactMap { recordsByID[$0] }
    }

    func refresh() {
        requestRefresh()
    }

    func promote(_ id: CGWindowID) {
        pendingSwitch = PendingSwitch(
            from: focusedID,
            to: id,
            requestedAt: ProcessInfo.processInfo.systemUptime
        )
        ordering.promote(id)
        focusedID = id
    }

    private func requestRefresh() {
        discoveryQueue.async { [weak self] in self?.discoverAndPublish() }
    }

    private func discoverAndPublish() {
        let startedAt = CFAbsoluteTimeGetCurrent()
        let result = discover()
        let duration = CFAbsoluteTimeGetCurrent() - startedAt
        if duration > 0.25 {
            NSLog("Switcher: background window refresh took %.0f ms", duration * 1_000)
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.recordsByID = result.recordsByID
            self.focusedID = result.focusedID
            self.onRefresh?(self.snapshot())
        }
    }

    private func discover() -> DiscoveryResult {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let applications = NSWorkspace.shared.runningApplications.filter {
            $0.processIdentifier != ownPID
                && !$0.isTerminated
                && $0.activationPolicy == .regular
        }
        let existingWindows = windowIDsAcrossSpaces()

        var records = [CGWindowID: WindowRecord]()
        for application in applications {
            let icon = resolvedIcon(for: application)
            let existing = existingWindows[application.processIdentifier] ?? []
            for (id, record) in windows(for: application, icon: icon, existing: existing) {
                records[id] = record
            }
        }
        lastRecords = records

        let livePIDs = Set(applications.map(\.processIdentifier))
        cachedElements = cachedElements.filter { id, entry in
            livePIDs.contains(entry.pid) && existingWindows[entry.pid]?.contains(id) == true
        }
        remoteTokenSearches = remoteTokenSearches.filter { livePIDs.contains($0.key) }

        return DiscoveryResult(recordsByID: records, focusedID: focusedWindowID())
    }

    private func windows(
        for application: NSRunningApplication,
        icon: NSImage,
        existing: Set<CGWindowID>
    ) -> [CGWindowID: WindowRecord] {
        let pid = application.processIdentifier
        let previous = lastRecords.filter { $0.value.application.processIdentifier == pid }

        var app = ElementReader(AXUIElementCreateApplication(pid))
        let elements = app.attribute(kAXWindowsAttribute, as: [AXUIElement].self) ?? []
        if app.appWasBusy {
            return WindowCarryOver.merge(
                found: [:],
                unanswered: .windowList,
                previous: previous,
                stillExists: existing.contains
            )
        }

        var found = [CGWindowID: WindowRecord]()
        var unanswered = Set<CGWindowID>()
        func add(_ element: AXUIElement, expectedID: CGWindowID? = nil) {
            var window = ElementReader(element)
            let record = record(for: &window, application: application, icon: icon, expectedID: expectedID)
            if let record { found[record.id] = record }
            guard window.appWasBusy else { return }
            // Even without an answer, the element itself tells which known window it is.
            let id = record?.id ?? expectedID ?? previous.first { CFEqual($0.value.element, element) }?.key
            if let id { unanswered.insert(id) }
        }
        elements.forEach { add($0) }

        // Windows on other Spaces (including full-screen apps) exist in Core Graphics but not in
        // the Accessibility list. Recover them from earlier sightings, then by remote token.
        for id in existing.subtracting(found.keys).subtracting(unanswered) {
            guard let cached = cachedElements[id], cached.pid == pid else { continue }
            add(cached.element, expectedID: id)
        }

        let missing = existing.subtracting(found.keys).subtracting(unanswered)
        if missing.isEmpty {
            remoteTokenSearches[pid] = nil
        } else if remoteTokenSearches[pid] != missing {
            remoteTokenSearches[pid] = missing
            for (id, element) in windowElementsByRemoteToken(pid: pid, wanted: missing) {
                add(element, expectedID: id)
            }
        }

        for record in found.values {
            cachedElements[record.id] = (pid, record.element)
        }
        return WindowCarryOver.merge(
            found: found,
            unanswered: .windows(unanswered),
            previous: previous,
            stillExists: existing.contains
        )
    }

    private func record(
        for window: inout ElementReader,
        application: NSRunningApplication,
        icon: NSImage?,
        expectedID: CGWindowID? = nil
    ) -> WindowRecord? {
        guard window.attribute(kAXRoleAttribute, as: String.self) == kAXWindowRole else { return nil }
        guard let windowID = window.windowID(), windowID == expectedID ?? windowID else { return nil }

        let frame = window.frame()
        guard frame.width >= 80, frame.height >= 50 else { return nil }

        let rawTitle = window.attribute(kAXTitleAttribute, as: String.self) ?? ""
        let title = rawTitle.isEmpty ? (application.localizedName ?? "Untitled Window") : rawTitle
        let minimized = window.attribute(kAXMinimizedAttribute, as: Bool.self) ?? false

        return WindowRecord(
            id: windowID,
            element: window.element,
            application: application,
            title: title,
            frame: frame,
            isMinimized: minimized,
            applicationIcon: icon
        )
    }

    /// Normal-layer windows for every process across all Spaces. Window numbers and owner PIDs
    /// do not require Screen Recording permission.
    private func windowIDsAcrossSpaces() -> [pid_t: Set<CGWindowID>] {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else {
            return [:]
        }

        var result = [pid_t: Set<CGWindowID>]()
        for window in info {
            guard
                (window[kCGWindowLayer as String] as? Int) == 0,
                let id = window[kCGWindowNumber as String] as? CGWindowID,
                let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                let boundsDictionary = window[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
                bounds.width >= 80, bounds.height >= 50
            else { continue }
            result[pid, default: []].insert(id)
        }
        return result
    }

    /// Probes an application's Accessibility element identifiers for the wanted windows. Bounded in
    /// both identifiers and time, and only rerun when the set of missing windows changes.
    private func windowElementsByRemoteToken(pid: pid_t, wanted: Set<CGWindowID>) -> [CGWindowID: AXUIElement] {
        var found = [CGWindowID: AXUIElement]()
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid.littleEndian) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: UInt32(0x636f_636f).littleEndian) { Data($0) })

        let deadline = CFAbsoluteTimeGetCurrent() + 0.1
        for elementID in UInt64(0)..<1_000 {
            if found.count == wanted.count || CFAbsoluteTimeGetCurrent() > deadline { break }
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID.littleEndian) { Data($0) })
            guard let element = AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue() else {
                continue
            }
            AXUIElementSetMessagingTimeout(element, 0.1)
            var windowID = CGWindowID(0)
            guard AXUIElementGetWindow(element, &windowID) == .success, wanted.contains(windowID) else {
                continue
            }
            found[windowID] = element
        }
        return found
    }

    private func resolvedIcon(for application: NSRunningApplication) -> NSImage {
        let cacheKey = application.bundleIdentifier
            ?? application.bundleURL?.path
            ?? "pid:\(application.processIdentifier)"
        if let cached = iconCache[cacheKey] {
            return cached
        }

        let resolved: NSImage
        if let icon = application.icon, icon.isValid {
            resolved = icon
        } else if let bundleURL = application.bundleURL {
            let icon = NSWorkspace.shared.icon(forFile: bundleURL.path)
            resolved = icon.isValid
                ? icon
                : (NSImage(systemSymbolName: "app.fill", accessibilityDescription: application.localizedName) ?? NSImage())
        } else {
            resolved = NSImage(systemSymbolName: "app.fill", accessibilityDescription: application.localizedName) ?? NSImage()
        }
        iconCache[cacheKey] = resolved
        return resolved
    }

    private func focusedWindowID() -> CGWindowID? {
        guard let application = NSWorkspace.shared.frontmostApplication,
              var window = focusedWindow(of: application).window else { return nil }
        return window.windowID()
    }

    /// Asks the front app for its focused window, and lists that window if it opened since the last refresh.
    private func frontWindow(of application: NSRunningApplication) -> FrontWindow<CGWindowID> {
        let focused = focusedWindow(of: application)
        guard var window = focused.window else { return focused.appWasBusy ? .unknown : .noWindow }
        guard let id = window.windowID() else { return window.appWasBusy ? .unknown : .noWindow }
        if recordsByID[id] != nil { return .window(id) }

        guard application.activationPolicy == .regular,
              let record = record(for: &window, application: application, icon: nil) else {
            return window.appWasBusy ? .unknown : .noWindow
        }
        recordsByID[id] = record
        return .window(id)
    }

    /// Drops the front app's windows that closed since the last refresh, so Cmd+Tab can't pick one.
    private func forgetClosedWindows(of application: NSRunningApplication) {
        for (id, record) in recordsByID
        where record.application.processIdentifier == application.processIdentifier {
            var window = ElementReader(record.element)
            let isOpen = window.attribute(kAXRoleAttribute, as: String.self) != nil
            if window.appWasBusy { return }
            if !isOpen { recordsByID[id] = nil }
        }
    }

    private func focusedWindow(of application: NSRunningApplication) -> (window: ElementReader?, appWasBusy: Bool) {
        var app = ElementReader(AXUIElementCreateApplication(application.processIdentifier))
        let element = app.attribute(kAXFocusedWindowAttribute, as: AXUIElement.self)
        return (element.map(ElementReader.init), app.appWasBusy)
    }
}
