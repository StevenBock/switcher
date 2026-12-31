import AppKit
import ApplicationServices
import CoreGraphics
import SwitcherCore

struct DockItemHit {
    let identity: String
    let title: String
    let bundleIdentifier: String?
    let applicationURL: URL?
    let quartzFrame: CGRect
}

/// Watches pointer movement without adding continuous traffic to the Cmd+Tab event tap.
final class DockHoverMonitor {
    var onHoverSettled: ((DockItemHit) -> Void)?
    var onDismiss: (() -> Void)?

    private let locator = DockAccessibilityLocator()
    private let inspectionQueue = DispatchQueue(label: "com.steven.switcher.dock-inspection", qos: .userInitiated)
    private var hoverState = DockHoverState<String>()
    private var hoveredItem: DockItemHit?
    private var globalMonitor: Any?
    private var pendingQuartzPoint: CGPoint?
    private var samplingWorkItem: DispatchWorkItem?
    private var showWorkItem: DispatchWorkItem?
    private var hideWorkItem: DispatchWorkItem?
    private var inspectionInFlight = false
    private var generation = 0
    private var isRunning = false

    private let sampleInterval: TimeInterval = 1.0 / 30.0
    private let hoverDelay: TimeInterval = 0.14
    private let dismissDelay: TimeInterval = 0.20

    func start() {
        guard !isRunning else { return }
        isRunning = true
        generation += 1

        let movementMask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
        ]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: movementMask) { [weak self] event in
            guard let self else { return }
            let type = event.type
            let point = event.cgEvent?.location
            DispatchQueue.main.async {
                switch type {
                case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                    self.cancelAndDismiss()
                default:
                    if let point { self.queueInspection(at: point) }
                }
            }
        }

        if let point = CGEvent(source: nil)?.location {
            queueInspection(at: point)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        generation += 1
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        globalMonitor = nil
        cancelWorkItems()
        pendingQuartzPoint = nil
        hoveredItem = nil
        hoverState.reset()
        onDismiss?()
    }

    func setPreviewContainsPointer(_ containsPointer: Bool) {
        apply(hoverState.setPreviewContainsPointer(containsPointer))
    }

    func previewClosed() {
        hoverState.previewClosed()
    }

    private func queueInspection(at point: CGPoint) {
        guard isRunning else { return }
        pendingQuartzPoint = point
        scheduleInspectionIfNeeded()
    }

    private func scheduleInspectionIfNeeded() {
        guard isRunning, pendingQuartzPoint != nil, samplingWorkItem == nil, !inspectionInFlight else { return }
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.samplingWorkItem = nil
            self.startInspection()
        }
        samplingWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + sampleInterval, execute: workItem)
    }

    private func startInspection() {
        guard isRunning, let point = pendingQuartzPoint else { return }
        pendingQuartzPoint = nil
        inspectionInFlight = true
        let requestGeneration = generation

        inspectionQueue.async { [weak self] in
            guard let self else { return }
            let item = self.locator.applicationDockItem(at: point)
            DispatchQueue.main.async {
                self.inspectionInFlight = false
                if self.isRunning, self.generation == requestGeneration {
                    self.consume(item)
                }
                self.scheduleInspectionIfNeeded()
            }
        }
    }

    private func consume(_ item: DockItemHit?) {
        hoveredItem = item
        apply(hoverState.pointerMoved(over: item?.identity))
    }

    private func apply(_ action: DockHoverAction<String>) {
        switch action {
        case .none:
            break
        case let .scheduleShow(identity):
            showWorkItem?.cancel()
            hideWorkItem?.cancel()
            hideWorkItem = nil
            let workItem = DispatchWorkItem { [weak self] in
                guard let self,
                      self.isRunning,
                      self.hoverState.dockItem == identity,
                      let item = self.hoveredItem,
                      item.identity == identity else { return }
                self.showWorkItem = nil
                self.onHoverSettled?(item)
            }
            showWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelay, execute: workItem)
        case .cancelPendingShow:
            showWorkItem?.cancel()
            showWorkItem = nil
        case .scheduleHide:
            showWorkItem?.cancel()
            showWorkItem = nil
            hideWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.isRunning, self.hoverState.dockItem == nil,
                      !self.hoverState.previewContainsPointer else { return }
                self.hideWorkItem = nil
                self.onDismiss?()
            }
            hideWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + dismissDelay, execute: workItem)
        case .cancelPendingHide:
            hideWorkItem?.cancel()
            hideWorkItem = nil
        }
    }

    private func cancelAndDismiss() {
        generation += 1
        cancelWorkItems()
        pendingQuartzPoint = nil
        hoveredItem = nil
        hoverState.reset()
        onDismiss?()
    }

    private func cancelWorkItems() {
        samplingWorkItem?.cancel()
        showWorkItem?.cancel()
        hideWorkItem?.cancel()
        samplingWorkItem = nil
        showWorkItem = nil
        hideWorkItem = nil
    }
}

private final class DockAccessibilityLocator {
    private var dockElement: AXUIElement?
    private var dockProcessIdentifier: pid_t?

    func applicationDockItem(at point: CGPoint) -> DockItemHit? {
        guard let dockElement = currentDockElement() else { return nil }

        var hitElement: AXUIElement?
        let hitResult = AXUIElementCopyElementAtPosition(
            dockElement,
            Float(point.x),
            Float(point.y),
            &hitElement
        )

        let itemElement: AXUIElement?
        if hitResult == .success, let hitElement {
            itemElement = applicationDockItem(ascendingFrom: hitElement)
        } else {
            itemElement = applicationDockItem(descendingFrom: dockElement, at: point, depth: 5)
        }

        guard let itemElement,
              copyAttribute(itemElement, kAXIsApplicationRunningAttribute as CFString, as: Bool.self) != false,
              let frame = frame(of: itemElement) else {
            return nil
        }

        let title = copyAttribute(itemElement, kAXTitleAttribute as CFString, as: String.self) ?? "Application"
        let applicationURL = copyAttribute(itemElement, kAXURLAttribute as CFString, as: URL.self)
        let bundleIdentifier = applicationURL.flatMap { Bundle(url: $0)?.bundleIdentifier }
        let identity = bundleIdentifier ?? applicationURL?.standardizedFileURL.path ?? title

        return DockItemHit(
            identity: identity,
            title: title,
            bundleIdentifier: bundleIdentifier,
            applicationURL: applicationURL,
            quartzFrame: frame
        )
    }

    private func currentDockElement() -> AXUIElement? {
        let runningDock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        guard let processIdentifier = runningDock?.processIdentifier else {
            dockElement = nil
            dockProcessIdentifier = nil
            return nil
        }
        if processIdentifier != dockProcessIdentifier || dockElement == nil {
            dockProcessIdentifier = processIdentifier
            dockElement = AXUIElementCreateApplication(processIdentifier)
            if let dockElement {
                AXUIElementSetMessagingTimeout(dockElement, 0.05)
            }
        }
        return dockElement
    }

    private func applicationDockItem(ascendingFrom element: AXUIElement) -> AXUIElement? {
        var current: AXUIElement? = element
        for _ in 0..<6 {
            guard let candidate = current else { return nil }
            if isApplicationDockItem(candidate) { return candidate }
            current = copyAttribute(candidate, kAXParentAttribute as CFString, as: AXUIElement.self)
        }
        return nil
    }

    private func applicationDockItem(descendingFrom element: AXUIElement, at point: CGPoint, depth: Int) -> AXUIElement? {
        if isApplicationDockItem(element), frame(of: element)?.contains(point) == true {
            return element
        }
        guard depth > 0,
              let children = copyAttribute(element, kAXChildrenAttribute as CFString, as: [AXUIElement].self) else {
            return nil
        }
        for child in children.reversed() {
            if let match = applicationDockItem(descendingFrom: child, at: point, depth: depth - 1) {
                return match
            }
        }
        return nil
    }

    private func isApplicationDockItem(_ element: AXUIElement) -> Bool {
        copyAttribute(element, kAXRoleAttribute as CFString, as: String.self) == (kAXDockItemRole as String)
            && copyAttribute(element, kAXSubroleAttribute as CFString, as: String.self) == (kAXApplicationDockItemSubrole as String)
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue = copyAttribute(element, kAXPositionAttribute as CFString, as: AXValue.self),
              let sizeValue = copyAttribute(element, kAXSizeAttribute as CFString, as: AXValue.self),
              AXValueGetType(positionValue) == .cgPoint,
              AXValueGetType(sizeValue) == .cgSize else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue, .cgPoint, &position),
              AXValueGetValue(sizeValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private func copyAttribute<T>(_ element: AXUIElement, _ attribute: CFString, as type: T.Type) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success, let value else {
            return nil
        }
        return value as? T
    }
}
