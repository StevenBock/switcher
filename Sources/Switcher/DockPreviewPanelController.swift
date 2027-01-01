import AppKit
import CoreGraphics

enum DockPreviewAction {
    case activate(WindowRecord)
    case close(WindowRecord)
}

final class DockPreviewPanelController: NSWindowController, NSCollectionViewDataSource {
    private static let itemIdentifier = NSUserInterfaceItemIdentifier("DockWindowItem")

    private let titleLabel = NSTextField(labelWithString: "")
    private let collectionView = NSCollectionView()
    private var windows = [WindowRecord]()
    private var thumbnails = [CGWindowID: NSImage]()
    private var anchorFrame = CGRect.zero

    var onWindowChosen: ((WindowRecord) -> Void)?
    var onWindowCloseRequested: ((WindowRecord) -> Void)?
    var onPointerPresenceChanged: ((Bool) -> Void)?
    var onClosed: (() -> Void)?

    var isPresented: Bool { window?.isVisible == true }

    func actionAtMouseLocation() -> DockPreviewAction? {
        guard isPresented, let panel = window else { return nil }
        let pointInWindow = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let pointInCollection = collectionView.convert(pointInWindow, from: nil)
        let visibleItem = collectionView.visibleItems().first { item in
            let pointInItem = item.view.convert(pointInWindow, from: nil)
            return item.view.bounds.contains(pointInItem)
        }
        let indexPath = visibleItem.flatMap { collectionView.indexPath(for: $0) }
            ?? collectionView.indexPathForItem(at: pointInCollection)
        guard let indexPath, windows.indices.contains(indexPath.item) else { return nil }
        if let item = visibleItem as? WindowCollectionItem {
            let pointInItem = item.view.convert(pointInWindow, from: nil)
            if item.isCloseButton(at: pointInItem) {
                return .close(windows[indexPath.item])
            }
        }
        collectionView.selectionIndexPaths = [indexPath]
        return .activate(windows[indexPath.item])
    }

    init() {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        super.init(window: panel)
        buildContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(windows: [WindowRecord], thumbnails: [CGWindowID: NSImage], anchorFrame: CGRect) {
        guard !windows.isEmpty else {
            dismiss()
            return
        }
        self.windows = windows
        self.thumbnails = thumbnails
        self.anchorFrame = anchorFrame
        titleLabel.stringValue = windows[0].applicationName
        collectionView.reloadData()
        resizeAndPositionPanel()
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.orderFrontRegardless()
    }

    func dismiss() {
        guard isPresented else { return }
        window?.orderOut(nil)
        collectionView.selectionIndexPaths = []
        onClosed?()
    }

    func removeWindow(_ windowID: CGWindowID) {
        guard let index = windows.firstIndex(where: { $0.id == windowID }) else { return }
        windows.remove(at: index)
        thumbnails.removeValue(forKey: windowID)
        collectionView.selectionIndexPaths = []
        if windows.isEmpty {
            dismiss()
        } else {
            collectionView.reloadData()
            window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        windows.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: Self.itemIdentifier, for: indexPath)
        guard let item = item as? WindowCollectionItem, windows.indices.contains(indexPath.item) else { return item }
        let record = windows[indexPath.item]
        item.onHover = { [weak self] _ in
            self?.collectionView.selectionIndexPaths = [indexPath]
        }
        item.onClick = { [weak self] in
            self?.onWindowChosen?(record)
        }
        item.onClose = { [weak self] in
            self?.onWindowCloseRequested?(record)
        }
        item.configure(window: record, thumbnail: thumbnails[record.id], showsCloseButton: true)
        return item
    }

    private func buildContent() {
        guard let panel = window as? NSPanel else { return }

        let material = DockPreviewTrackingView()
        material.onPointerPresenceChanged = { [weak self] inside in
            self?.onPointerPresenceChanged?(inside)
        }
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 16
        material.layer?.masksToBounds = true

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 220, height: 166)
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 12
        layout.sectionInset = NSEdgeInsets(top: 2, left: 16, bottom: 16, right: 16)
        collectionView.collectionViewLayout = layout
        collectionView.dataSource = self
        collectionView.isSelectable = true
        collectionView.backgroundColors = [.clear]
        collectionView.register(WindowCollectionItem.self, forItemWithIdentifier: Self.itemIdentifier)

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = collectionView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        material.addSubview(titleLabel)
        material.addSubview(scrollView)
        panel.contentView = material

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: material.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(equalTo: material.trailingAnchor, constant: -18),
            titleLabel.topAnchor.constraint(equalTo: material.topAnchor, constant: 13),
            scrollView.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 7),
            scrollView.bottomAnchor.constraint(equalTo: material.bottomAnchor),
        ])
    }

    private func resizeAndPositionPanel() {
        guard let anchor = DockPreviewAnchor(quartzFrame: anchorFrame) else { return }

        let itemPitch = CGFloat(232)
        let maximumColumns = max(1, min(5, Int((anchor.visibleFrame.width - 32 + 12) / itemPitch)))
        let columns = max(1, min(windows.count, maximumColumns))
        let totalRows = max(1, Int(ceil(Double(windows.count) / Double(columns))))
        let visibleRows = min(totalRows, 3)
        let width = CGFloat(columns * 220 + max(0, columns - 1) * 12 + 32)
        let height = CGFloat(visibleRows * 166 + max(0, visibleRows - 1) * 12 + 55)
        let size = NSSize(
            width: min(width, anchor.visibleFrame.width - 16),
            height: min(height, anchor.visibleFrame.height - 16)
        )

        let edge = nearestEdge(to: anchor.appKitFrame, in: anchor.screenFrame)
        let gap: CGFloat = 10
        var origin: NSPoint
        switch edge {
        case .bottom:
            origin = NSPoint(
                x: anchor.appKitFrame.midX - size.width / 2,
                y: max(anchor.appKitFrame.maxY + gap, anchor.visibleFrame.minY + 8)
            )
        case .left:
            origin = NSPoint(
                x: max(anchor.appKitFrame.maxX + gap, anchor.visibleFrame.minX + 8),
                y: anchor.appKitFrame.midY - size.height / 2
            )
        case .right:
            origin = NSPoint(
                x: min(anchor.appKitFrame.minX - size.width - gap, anchor.visibleFrame.maxX - size.width - 8),
                y: anchor.appKitFrame.midY - size.height / 2
            )
        case .top:
            origin = NSPoint(
                x: anchor.appKitFrame.midX - size.width / 2,
                y: min(anchor.appKitFrame.minY - size.height - gap, anchor.visibleFrame.maxY - size.height - 8)
            )
        }

        origin.x = min(max(origin.x, anchor.visibleFrame.minX + 8), anchor.visibleFrame.maxX - size.width - 8)
        origin.y = min(max(origin.y, anchor.visibleFrame.minY + 8), anchor.visibleFrame.maxY - size.height - 8)
        window?.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func nearestEdge(to frame: CGRect, in screen: CGRect) -> DockEdge {
        let distances: [(DockEdge, CGFloat)] = [
            (.bottom, abs(frame.minY - screen.minY)),
            (.left, abs(frame.minX - screen.minX)),
            (.right, abs(screen.maxX - frame.maxX)),
            (.top, abs(screen.maxY - frame.maxY)),
        ]
        return distances.min { $0.1 < $1.1 }?.0 ?? .bottom
    }
}

private enum DockEdge {
    case bottom
    case left
    case right
    case top
}

private struct DockPreviewAnchor {
    let appKitFrame: CGRect
    let screenFrame: CGRect
    let visibleFrame: CGRect

    init?(quartzFrame: CGRect) {
        let center = CGPoint(x: quartzFrame.midX, y: quartzFrame.midY)
        guard let screen = NSScreen.screens.first(where: { screen in
            guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDisplayBounds(CGDirectDisplayID(displayID.uint32Value)).contains(center)
        }), let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }

        let quartzScreenFrame = CGDisplayBounds(CGDirectDisplayID(displayID.uint32Value))
        appKitFrame = CGRect(
            x: screen.frame.minX + quartzFrame.minX - quartzScreenFrame.minX,
            y: screen.frame.maxY - (quartzFrame.minY - quartzScreenFrame.minY) - quartzFrame.height,
            width: quartzFrame.width,
            height: quartzFrame.height
        )
        screenFrame = screen.frame
        visibleFrame = screen.visibleFrame
    }
}

private final class DockPreviewTrackingView: NSVisualEffectView {
    var onPointerPresenceChanged: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        onPointerPresenceChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onPointerPresenceChanged?(false)
    }
}
