import AppKit
import CoreGraphics
import SwitcherCore

final class SwitcherPanelController: NSWindowController, NSCollectionViewDataSource {
    private static let itemIdentifier = NSUserInterfaceItemIdentifier("WindowItem")
    private static let itemSpacing: CGFloat = 12

    private let collectionView = NSCollectionView()
    private var windows = [WindowRecord]()
    private var thumbnails = [CGWindowID: NSImage]()
    private var selection: SelectionState?
    private var preparedSignature: [String]?
    private var pointerMovementGate = PointerMovementGate()

    var onWindowChosen: ((WindowRecord) -> Void)?

    var isPresented: Bool { window?.isVisible == true }

    var containsMouse: Bool {
        guard let frame = window?.frame else { return false }
        return frame.contains(NSEvent.mouseLocation)
    }

    var selectedWindow: WindowRecord? {
        guard let index = selection?.selectedIndex, windows.indices.contains(index) else { return nil }
        return windows[index]
    }

    func windowAtMouseLocation() -> WindowRecord? {
        guard isPresented, let panel = window else { return nil }
        let pointInWindow = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let pointInCollection = collectionView.convert(pointInWindow, from: nil)
        let visibleItem = collectionView.visibleItems().first { item in
            let pointInItem = item.view.convert(pointInWindow, from: nil)
            return item.view.bounds.contains(pointInItem)
        }
        let indexPath = visibleItem.flatMap { collectionView.indexPath(for: $0) }
            ?? collectionView.indexPathForItem(at: pointInCollection)
        guard let indexPath,
              windows.indices.contains(indexPath.item) else {
            return nil
        }

        selection?.select(indexPath.item)
        collectionView.selectionIndexPaths = [indexPath]
        return windows[indexPath.item]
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

    /// Resolves image representations, creates collection items, and lays out the hidden window.
    /// Calling this from background-cache updates keeps first presentation off the rendering hot path.
    func prepare(windows: [WindowRecord], thumbnails: [CGWindowID: NSImage]) {
        let signature = contentSignature(windows: windows, thumbnails: thumbnails)
        self.windows = windows
        self.thumbnails = thumbnails
        guard signature != preparedSignature else { return }
        preparedSignature = signature
        selection = nil
        collectionView.selectionIndexPaths = []

        windows.forEach { predecode($0.applicationIcon) }
        thumbnails.values.forEach(predecode)
        // Resizing lays out the collection view, which would ask for windows that are gone unless it has
        // the new count first.
        collectionView.reloadData()
        resizePanel(for: windows.count)
        window?.contentView?.layoutSubtreeIfNeeded()
        collectionView.layoutSubtreeIfNeeded()
        window?.contentView?.displayIfNeeded()
    }

    func present(
        windows: [WindowRecord],
        direction: SwitchDirection,
        frontWindowIsFirst: Bool = true,
        thumbnails: [CGWindowID: NSImage] = [:]
    ) {
        prepare(windows: windows, thumbnails: thumbnails)
        // Recenter for the display containing the pointer even when the prepared content is unchanged.
        resizePanel(for: windows.count)
        selection = SelectionState(
            count: windows.count,
            direction: direction,
            frontWindowIsFirst: frontWindowIsFirst,
            isMinimized: { windows[$0].isMinimized }
        )
        pointerMovementGate.reset(at: pointerLocation(NSEvent.mouseLocation))
        applySelection()
        window?.orderFrontRegardless()
    }

    func advance(_ direction: SwitchDirection) {
        pointerMovementGate.reset(at: pointerLocation(NSEvent.mouseLocation))
        selection?.advance(direction)
        applySelection()
    }

    func updateThumbnail(_ image: NSImage, for windowID: CGWindowID) {
        thumbnails[windowID] = image
        guard let index = windows.firstIndex(where: { $0.id == windowID }) else { return }
        collectionView.reloadItems(at: [IndexPath(item: index, section: 0)])
    }

    func dismiss() {
        window?.orderOut(nil)
        selection = nil
        pointerMovementGate.clear()
        collectionView.selectionIndexPaths = []
    }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        windows.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: Self.itemIdentifier, for: indexPath)
        guard let item = item as? WindowCollectionItem else { return item }
        let record = windows[indexPath.item]
        item.onHover = { [weak self] event in
            self?.selectWindow(at: indexPath.item, for: event)
        }
        item.onClick = { [weak self] in
            self?.chooseWindow(at: indexPath.item)
        }
        item.configure(window: record, thumbnail: thumbnails[record.id])
        return item
    }

    private func buildContent() {
        guard let panel = window as? NSPanel else { return }

        let material = NSVisualEffectView()
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 18
        material.layer?.masksToBounds = true

        let title = NSTextField(labelWithString: "Windows")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.translatesAutoresizingMaskIntoConstraints = false

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 220, height: 166)
        layout.minimumInteritemSpacing = Self.itemSpacing
        layout.minimumLineSpacing = Self.itemSpacing
        layout.sectionInset = NSEdgeInsets(top: 4, left: 20, bottom: 20, right: 20)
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

        material.addSubview(title)
        material.addSubview(scrollView)
        panel.contentView = material
        material.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))

        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: material.leadingAnchor, constant: 22),
            title.topAnchor.constraint(equalTo: material.topAnchor, constant: 15),
            scrollView.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            scrollView.bottomAnchor.constraint(equalTo: material.bottomAnchor),
        ])
    }

    private func resizePanel(for count: Int) {
        let columns = max(1, min(count, 5))
        let rows = max(1, min(3, Int(ceil(Double(count) / Double(columns)))))
        let width = CGFloat(columns * 220 + max(0, columns - 1) * 12 + 40)
        let height = CGFloat(rows * 166 + max(0, rows - 1) * 12 + 64)
        let size = NSSize(width: min(width, 1200), height: min(height, 610))

        let mousePoint = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mousePoint) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2
        )
        window?.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func applySelection() {
        guard let selectedIndex = selection?.selectedIndex else { return }
        let indexPath = IndexPath(item: selectedIndex, section: 0)
        collectionView.selectionIndexPaths = [indexPath]
        collectionView.scrollToItems(at: [indexPath], scrollPosition: [.centeredHorizontally, .centeredVertically])
    }

    private func selectWindow(at index: Int, for event: NSEvent) {
        guard isPresented, windows.indices.contains(index) else { return }
        let location = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        guard pointerMovementGate.allowsSelection(at: pointerLocation(location)) else { return }
        selection?.select(index)
        guard selection?.selectedIndex == index else { return }
        collectionView.selectionIndexPaths = [IndexPath(item: index, section: 0)]
    }

    override func mouseMoved(with event: NSEvent) {
        deselectIfPointerLeftWindows(event)
    }

    override func mouseExited(with event: NSEvent) {
        deselectIfPointerLeftWindows(event)
    }

    /// Without this, releasing Command would switch to a window the pointer had already left.
    private func deselectIfPointerLeftWindows(_ event: NSEvent) {
        guard isPresented, !isOverWindow(event.locationInWindow) else { return }
        let previousIndex = selection?.selectedIndex
        selection?.returnToKeyboardSelection()
        guard let index = selection?.selectedIndex, index != previousIndex else { return }
        collectionView.selectionIndexPaths = [IndexPath(item: index, section: 0)]
    }

    /// Counts each half of the gap between two windows as part of the nearer one, so the highlight doesn't
    /// flash elsewhere while the pointer crosses it.
    private func isOverWindow(_ pointInPanel: NSPoint) -> Bool {
        let point = collectionView.convert(pointInPanel, from: nil)
        guard collectionView.visibleRect.contains(point) else { return false }
        return collectionView.visibleItems().contains {
            $0.view.frame.insetBy(dx: -Self.itemSpacing / 2, dy: -Self.itemSpacing / 2).contains(point)
        }
    }

    private func chooseWindow(at index: Int) {
        guard isPresented, windows.indices.contains(index) else { return }
        selection?.select(index)
        onWindowChosen?(windows[index])
    }

    private func pointerLocation(_ point: NSPoint) -> PointerLocation {
        PointerLocation(x: Double(point.x), y: Double(point.y))
    }

    private func contentSignature(windows: [WindowRecord], thumbnails: [CGWindowID: NSImage]) -> [String] {
        windows.map { window in
            let iconIdentity = ObjectIdentifier(window.applicationIcon).hashValue
            let thumbnailIdentity = thumbnails[window.id].map { ObjectIdentifier($0).hashValue } ?? 0
            return "\(window.id)|\(window.title)|\(window.isMinimized)|\(iconIdentity)|\(thumbnailIdentity)"
        }
    }

    private func predecode(_ image: NSImage) {
        var rect = NSRect(origin: .zero, size: image.size)
        _ = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}

final class WindowCollectionItem: NSCollectionViewItem {
    private let preview = NSImageView()
    private let icon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let appLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton()

    var onHover: ((NSEvent) -> Void)?
    var onClick: (() -> Void)?
    var onClose: (() -> Void)?

    override var isSelected: Bool {
        didSet { updateSelectionAppearance() }
    }

    override func loadView() {
        let root = WindowItemView()
        root.interactiveSubview = closeButton
        root.onHover = { [weak self] event in self?.onHover?(event) }
        root.onClick = { [weak self] in self?.onClick?() }
        root.wantsLayer = true
        root.layer?.cornerRadius = 11
        root.layer?.borderWidth = 2

        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 7
        preview.layer?.masksToBounds = true
        preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor

        icon.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        appLabel.font = .systemFont(ofSize: 11)
        appLabel.textColor = .secondaryLabelColor
        appLabel.lineBreakMode = .byTruncatingTail

        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close window")
        closeButton.imagePosition = .imageOnly
        closeButton.imageScaling = .scaleProportionallyDown
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.toolTip = "Close Window"
        closeButton.target = self
        closeButton.action = #selector(closeRequested)
        closeButton.wantsLayer = true
        closeButton.layer?.cornerRadius = 11
        closeButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        closeButton.isHidden = true

        [preview, icon, titleLabel, appLabel, closeButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview($0)
        }

        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            preview.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            preview.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            preview.heightAnchor.constraint(equalToConstant: 112),
            icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 9),
            icon.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 8),
            icon.widthAnchor.constraint(equalToConstant: 30),
            icon.heightAnchor.constraint(equalToConstant: 30),
            titleLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            titleLabel.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 7),
            appLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            appLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            appLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            closeButton.trailingAnchor.constraint(equalTo: preview.trailingAnchor, constant: -6),
            closeButton.topAnchor.constraint(equalTo: preview.topAnchor, constant: 6),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),
        ])

        view = root
        updateSelectionAppearance()
    }

    func configure(window: WindowRecord, thumbnail: NSImage?, showsCloseButton: Bool = false) {
        representedObject = window
        preview.image = thumbnail ?? window.applicationIcon
        icon.image = window.applicationIcon
        titleLabel.stringValue = window.title
        appLabel.stringValue = window.applicationName + (window.isMinimized ? " · Minimized" : "")
        closeButton.isHidden = !showsCloseButton
    }

    func isCloseButton(at pointInView: NSPoint) -> Bool {
        !closeButton.isHidden && closeButton.frame.insetBy(dx: -4, dy: -4).contains(pointInView)
    }

    private func updateSelectionAppearance() {
        view.layer?.borderColor = isSelected ? NSColor.controlAccentColor.cgColor : NSColor.clear.cgColor
        view.layer?.backgroundColor = isSelected
            ? NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
            : NSColor.white.withAlphaComponent(0.05).cgColor
    }

    @objc private func closeRequested() {
        onClose?()
    }
}

private final class WindowItemView: NSView {
    weak var interactiveSubview: NSView?
    var onHover: ((NSEvent) -> Void)?
    var onClick: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        onHover?(event)
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let interactiveSubview, !interactiveSubview.isHidden {
            let pointInSubview = interactiveSubview.convert(point, from: self)
            if interactiveSubview.bounds.contains(pointInSubview) {
                return interactiveSubview.hitTest(pointInSubview) ?? interactiveSubview
            }
        }
        return bounds.contains(point) ? self : nil
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
