import AppKit
import ApplicationServices
import CoreGraphics
import SwitcherCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let dockPreviewsDefaultsKey = "DockWindowPreviewsEnabled"

    private let repository = WindowRepository()
    private let activator = WindowActivator()
    private let closer = WindowCloser()
    private let thumbnailProvider = ThumbnailProvider()
    private let panelController = SwitcherPanelController()
    private let dockPreviewPanel = DockPreviewPanelController()
    private let dockHoverMonitor = DockHoverMonitor()
    private let permissionWindow = PermissionWindowController()
    private let nativeShortcuts = NativeShortcutController()

    private var keyboardInterceptor: KeyboardInterceptor?
    private var permissionTimer: Timer?
    private var statusItem: NSStatusItem?
    private var started = false
    private var initialCachePublished = false
    private var dockPreviewApplicationPID: pid_t?
    private var dockPreviewsEnabled: Bool = {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: AppDelegate.dockPreviewsDefaultsKey) != nil else { return true }
        return defaults.bool(forKey: AppDelegate.dockPreviewsDefaultsKey)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.arguments.contains("--restore-native-switcher") {
            NativeShortcutController.restoreNativeSwitcher()
            NSApp.terminate(nil)
            return
        }

        panelController.onWindowChosen = { [weak self] window in
            self?.activate(window)
        }
        dockPreviewPanel.onWindowChosen = { [weak self] window in
            self?.activate(window)
        }
        dockPreviewPanel.onWindowCloseRequested = { [weak self] window in
            self?.close(window)
        }
        dockPreviewPanel.onPointerPresenceChanged = { [weak self] containsPointer in
            self?.dockHoverMonitor.setPreviewContainsPointer(containsPointer)
        }
        dockPreviewPanel.onClosed = { [weak self] in
            self?.dockHoverMonitor.previewClosed()
        }
        dockHoverMonitor.onHoverSettled = { [weak self] item in
            self?.showDockPreview(for: item)
        }
        dockHoverMonitor.onDismiss = { [weak self] in
            self?.dismissDockPreview()
        }
        // The demo never takes over Cmd+Tab, so it must leave alone a copy that has.
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            setupStatusItem()
            showDemoSwitcher()
            return
        }
        SingleInstance.replaceOlderCopies { [weak self] in
            // Repairs a stale native-shortcut state left by a much older build before its watchdog existed.
            NativeShortcutController.restoreNativeSwitcher()
            self?.setupStatusItem()
            self?.ensureAccessibilityPermission()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        keyboardInterceptor?.stop()
        dockHoverMonitor.stop()
        repository.stop()
        nativeShortcuts.relinquishOwnership()
    }

    private func ensureAccessibilityPermission() {
        if AccessibilityPermission.isGranted {
            permissionWindow.close()
            startSwitcherIfNeeded()
            return
        }

        AccessibilityPermission.requestPrompt()
        permissionWindow.show { [weak self] in
            AccessibilityPermission.openSystemSettings()
            self?.startPermissionPolling()
        }
        startPermissionPolling()
    }

    private func startPermissionPolling() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard AccessibilityPermission.isGranted else { return }
            timer.invalidate()
            self?.permissionTimer = nil
            self?.permissionWindow.close()
            self?.startSwitcherIfNeeded()
            self?.rebuildStatusMenu()
        }
    }

    private func startSwitcherIfNeeded() {
        guard !started else { return }
        started = true

        repository.start { [weak self] windows in
            guard let self else { return }
            self.thumbnailProvider.discardThumbnails(except: windows)
            if !self.initialCachePublished {
                self.initialCachePublished = true
                self.thumbnailProvider.prewarm(for: windows) { [weak self] in
                    guard let self else { return }
                    let thumbnails = self.thumbnailProvider.cachedThumbnails(for: windows)
                    self.panelController.prepare(windows: windows, thumbnails: thumbnails)
                    self.startKeyboardTakeoverIfNeeded()
                }
            } else {
                self.thumbnailProvider.prewarm(for: windows)
                if !self.panelController.isPresented {
                    let thumbnails = self.thumbnailProvider.cachedThumbnails(for: windows)
                    self.panelController.prepare(windows: windows, thumbnails: thumbnails)
                }
            }
        }

        if dockPreviewsEnabled {
            dockHoverMonitor.start()
        }

        rebuildStatusMenu()
    }

    private func startKeyboardTakeoverIfNeeded() {
        guard keyboardInterceptor == nil, !nativeShortcuts.hasOwnership else { return }
        let interceptor = KeyboardInterceptor()
        interceptor.onInvoke = { [weak self] direction in
            self?.handleInvoke(direction)
        }
        interceptor.onMove = { [weak self] direction in
            self?.panelController.advance(direction)
        }
        interceptor.onCommit = { [weak self] in
            self?.commitSelection()
        }
        interceptor.onCancel = { [weak self] in
            self?.panelController.dismiss()
        }
        interceptor.onFailure = { [weak self, weak interceptor] in
            guard let self, let interceptor, self.keyboardInterceptor === interceptor else { return }
            interceptor.stop()
            self.keyboardInterceptor = nil
            self.panelController.dismiss()
            self.nativeShortcuts.relinquishOwnership()
            self.rebuildStatusMenu()
            self.showCaptureFailure()
        }
        interceptor.shouldCancelForMouseDown = { [weak self] in
            guard let self else { return true }
            return !self.panelController.containsMouse
        }
        interceptor.windowAtMouseLocation = { [weak self] in
            self?.panelController.windowAtMouseLocation()
        }
        interceptor.onWindowClick = { [weak self] window in
            self?.activate(window)
        }
        interceptor.dockActionAtMouseLocation = { [weak self] in
            self?.dockPreviewPanel.actionAtMouseLocation()
        }
        interceptor.onDockWindowClick = { [weak self] window in
            self?.activate(window)
        }
        interceptor.onDockWindowClose = { [weak self] window in
            self?.close(window)
        }

        guard interceptor.start() else {
            started = false
            repository.stop()
            permissionWindow.show { AccessibilityPermission.openSystemSettings() }
            return
        }

        guard nativeShortcuts.takeOwnership() else {
            interceptor.stop()
            started = false
            keyboardInterceptor = nil
            repository.stop()
            showTakeoverFailure()
            rebuildStatusMenu()
            return
        }

        keyboardInterceptor = interceptor
        rebuildStatusMenu()
    }

    private func handleInvoke(_ direction: SwitchDirection) {
        dismissDockPreview()
        if panelController.isPresented {
            panelController.advance(direction)
            return
        }

        let (windows, frontWindowIsFirst) = repository.beginSession()
        guard !windows.isEmpty else {
            // With nothing on screen, Command shortcuts should keep reaching the front app.
            keyboardInterceptor?.endSession()
            NSSound.beep()
            return
        }

        let thumbnails = thumbnailProvider.cachedThumbnails(for: windows)
        panelController.present(
            windows: windows,
            direction: direction,
            frontWindowIsFirst: frontWindowIsFirst,
            thumbnails: thumbnails
        )
        thumbnailProvider.prewarm(for: windows, forceMissing: true)
    }

    private func commitSelection() {
        guard let window = panelController.selectedWindow else {
            panelController.dismiss()
            return
        }

        activate(window)
    }

    private func activate(_ window: WindowRecord) {
        keyboardInterceptor?.endSession()
        panelController.dismiss()
        dismissDockPreview()
        repository.promote(window.id)
        activator.activate(window)
    }

    private func close(_ window: WindowRecord) {
        guard closer.close(window) else {
            NSSound.beep()
            return
        }
        // Invalidate any pending thumbnail completion so it cannot reinsert the closing window.
        dockPreviewApplicationPID = nil
        dockPreviewPanel.removeWindow(window.id)
        repository.refresh()
    }

    private func showDockPreview(for item: DockItemHit) {
        guard dockPreviewsEnabled, !panelController.isPresented,
              let application = runningApplication(for: item) else {
            dismissDockPreview()
            return
        }

        let windows = repository.dockSnapshot(for: application)
        guard windows.count >= 2 else {
            dismissDockPreview()
            return
        }

        dockPreviewApplicationPID = application.processIdentifier
        let thumbnails = thumbnailProvider.cachedThumbnails(for: windows)
        dockPreviewPanel.present(windows: windows, thumbnails: thumbnails, anchorFrame: item.quartzFrame)
        thumbnailProvider.prewarm(for: windows, forceMissing: true) { [weak self] in
            guard let self, self.dockPreviewApplicationPID == application.processIdentifier else { return }
            let refreshedWindows = self.repository.dockSnapshot(for: application)
            guard refreshedWindows.count >= 2 else {
                self.dismissDockPreview()
                return
            }
            let refreshedThumbnails = self.thumbnailProvider.cachedThumbnails(for: refreshedWindows)
            self.dockPreviewPanel.present(
                windows: refreshedWindows,
                thumbnails: refreshedThumbnails,
                anchorFrame: item.quartzFrame
            )
        }
    }

    private func dismissDockPreview() {
        dockPreviewApplicationPID = nil
        dockPreviewPanel.dismiss()
    }

    private func runningApplication(for item: DockItemHit) -> NSRunningApplication? {
        if let bundleIdentifier = item.bundleIdentifier,
           let application = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first(where: { !$0.isTerminated }) {
            return application
        }

        if let expectedPath = item.applicationURL?.standardizedFileURL.path,
           let application = NSWorkspace.shared.runningApplications.first(where: {
               $0.bundleURL?.standardizedFileURL.path == expectedPath && !$0.isTerminated
           }) {
            return application
        }

        let namedApplications = NSWorkspace.shared.runningApplications.filter {
            $0.localizedName == item.title && !$0.isTerminated && $0.activationPolicy == .regular
        }
        return namedApplications.count == 1 ? namedApplications[0] : nil
    }

    private func showDemoSwitcher() {
        let applications = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.activationPolicy == .regular
        }
        let fallback = NSRunningApplication.current
        let source = applications.isEmpty ? [fallback] : Array(applications.prefix(8))
        let element = AXUIElementCreateSystemWide()
        let demoWindows = source.enumerated().map { index, application in
            WindowRecord(
                id: CGWindowID(900_000 + index),
                element: element,
                application: application,
                title: index == 0 ? "Current Window" : "Example Window \(index + 1)",
                frame: CGRect(x: 100, y: 100, width: 1200, height: 800),
                isMinimized: index == source.count - 1 && source.count > 2
            )
        }
        panelController.present(windows: demoWindows, direction: .forward)
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Switcher")
        statusItem = item
        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        statusItem?.menu = makeStatusMenu()
    }

    func makeStatusMenu(isInstalledCopy: Bool = LoginItemController.isInstalledCopy) -> NSMenu {
        let menu = NSMenu()
        // Otherwise AppKit ignores `isEnabled` and enables every item that has a working action.
        menu.autoenablesItems = false

        let status = NSMenuItem(
            title: AccessibilityPermission.isGranted ? "Accessibility: Granted" : "Accessibility: Required",
            action: nil,
            keyEquivalent: ""
        )
        status.isEnabled = false
        menu.addItem(status)

        let shortcutStatus = NSMenuItem(
            title: nativeShortcuts.hasOwnership ? "Cmd+Tab: Replaced" : "Cmd+Tab: Native",
            action: nil,
            keyEquivalent: ""
        )
        shortcutStatus.isEnabled = false
        menu.addItem(shortcutStatus)

        if !AccessibilityPermission.isGranted {
            menu.addItem(withTitle: "Grant Accessibility…", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        }

        let previewsTitle = CGPreflightScreenCaptureAccess() ? "Window Previews: Enabled" : "Enable Window Previews…"
        let previews = menu.addItem(withTitle: previewsTitle, action: #selector(requestScreenRecording), keyEquivalent: "")
        previews.isEnabled = !CGPreflightScreenCaptureAccess()

        let dockPreviews = menu.addItem(
            withTitle: "Dock Window Previews",
            action: #selector(toggleDockPreviews),
            keyEquivalent: ""
        )
        dockPreviews.state = dockPreviewsEnabled ? .on : .off
        dockPreviews.isEnabled = AccessibilityPermission.isGranted

        let launchAtLogin = menu.addItem(
            withTitle: isInstalledCopy ? "Launch at Login" : "Launch at Login (install to ~/Applications first)",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLogin.state = isInstalledCopy && LoginItemController.isEnabled ? .on : .off
        launchAtLogin.isEnabled = isInstalledCopy

        menu.addItem(.separator())
        menu.addItem(withTitle: "About Switcher", action: #selector(showAbout), keyEquivalent: "")
        menu.addItem(withTitle: "Restore Native Cmd+Tab and Quit", action: #selector(restoreAndQuit), keyEquivalent: "")
        menu.addItem(withTitle: "Quit Switcher", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        return menu
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityPermission.requestPrompt()
        AccessibilityPermission.openSystemSettings()
        startPermissionPolling()
    }

    @objc private func requestScreenRecording() {
        let granted = CGRequestScreenCaptureAccess()
        if granted {
            rebuildStatusMenu()
        } else {
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleDockPreviews() {
        dockPreviewsEnabled.toggle()
        UserDefaults.standard.set(dockPreviewsEnabled, forKey: Self.dockPreviewsDefaultsKey)
        if dockPreviewsEnabled, started {
            dockHoverMonitor.start()
        } else {
            dockHoverMonitor.stop()
        }
        rebuildStatusMenu()
    }

    @objc private func toggleLaunchAtLogin() {
        if let message = LoginItemController.setEnabled(!LoginItemController.isEnabled) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not change Launch at Login"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        rebuildStatusMenu()
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Switcher"
        alert.informativeText = "A personal Windows-style window switcher.\n\nUse Cmd+Tab to switch individual windows, or hover over a running app in the Dock to preview and focus one of its open windows."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showTakeoverFailure() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Switcher could not replace Cmd+Tab"
        alert.informativeText = "The keyboard monitor started, but macOS did not hand over its native Cmd+Tab shortcuts. Quit Switcher and run the build script again."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showCaptureFailure() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Switcher restored native Cmd+Tab"
        alert.informativeText = "Keyboard interception stopped and could not be recovered automatically, so Switcher restored the normal macOS shortcut. Quit and reopen Switcher to try again."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func restoreAndQuit() {
        nativeShortcuts.relinquishOwnership()
        NSApp.terminate(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
