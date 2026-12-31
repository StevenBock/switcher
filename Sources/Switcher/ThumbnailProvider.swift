import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Maintains a warm preview cache. Shareable-content discovery and capture happen before the switcher
/// is requested, so opening the panel normally requires no screen-capture work.
final class ThumbnailProvider {
    private var cache = [CGWindowID: NSImage]()
    private var capturedAt = [CGWindowID: Date]()
    private var refreshInFlight = false
    private var pendingWindows: [WindowRecord]?
    private var completionHandlers = [() -> Void]()
    private let maximumCachedAge: TimeInterval = 8

    func cachedThumbnails(for windows: [WindowRecord]) -> [CGWindowID: NSImage] {
        let liveIDs = Set(windows.map(\.id))
        return cache.filter { liveIDs.contains($0.key) }
    }

    func prewarm(for windows: [WindowRecord], forceMissing: Bool = false, completion: (() -> Void)? = nil) {
        if let completion { completionHandlers.append(completion) }
        guard CGPreflightScreenCaptureAccess(), !windows.isEmpty else {
            completeWaiters()
            return
        }
        let liveIDs = Set(windows.map(\.id))
        cache = cache.filter { liveIDs.contains($0.key) }
        capturedAt = capturedAt.filter { liveIDs.contains($0.key) }
        let now = Date()
        let targets = windows.filter { window in
            guard let captured = capturedAt[window.id] else { return true }
            return forceMissing ? cache[window.id] == nil : now.timeIntervalSince(captured) >= maximumCachedAge
        }
        guard !targets.isEmpty else {
            if !refreshInFlight { completeWaiters() }
            return
        }

        if refreshInFlight {
            pendingWindows = windows
            return
        }
        refreshInFlight = true

        let requested = Set(targets.map(\.id))
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { [weak self] content, error in
            guard let self else { return }
            guard let content, error == nil else {
                DispatchQueue.main.async { self.finishRefresh() }
                return
            }

            let matching = content.windows.filter { requested.contains($0.windowID) }
            self.capture(matching, maximumConcurrent: 3)
        }
    }

    private func capture(_ windows: [SCWindow], maximumConcurrent: Int) {
        guard !windows.isEmpty else {
            DispatchQueue.main.async { [weak self] in self?.finishRefresh() }
            return
        }

        let stateQueue = DispatchQueue(label: "com.steven.switcher.thumbnail-batch")
        var nextIndex = 0
        var remaining = windows.count

        func startNext() {
            stateQueue.async { [weak self] in
                guard let self else { return }
                guard nextIndex < windows.count else { return }
                let screenWindow = windows[nextIndex]
                nextIndex += 1

                let configuration = SCStreamConfiguration()
                configuration.width = 440
                configuration.height = 280
                configuration.showsCursor = false
                configuration.ignoreShadowsSingleWindow = false
                configuration.scalesToFit = true

                let filter = SCContentFilter(desktopIndependentWindow: screenWindow)
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { [weak self] image, _ in
                    if let self, let image {
                        DispatchQueue.main.async {
                            let nsImage = NSImage(cgImage: image, size: .zero)
                            self.cache[screenWindow.windowID] = nsImage
                            self.capturedAt[screenWindow.windowID] = Date()
                        }
                    }

                    stateQueue.async { [weak self] in
                        remaining -= 1
                        if nextIndex < windows.count {
                            startNext()
                        }
                        if remaining == 0 {
                            DispatchQueue.main.async { self?.finishRefresh() }
                        }
                    }
                }
            }
        }

        for _ in 0..<min(maximumConcurrent, windows.count) {
            startNext()
        }
    }

    private func finishRefresh() {
        refreshInFlight = false
        if let pendingWindows {
            self.pendingWindows = nil
            prewarm(for: pendingWindows)
            return
        }
        completeWaiters()
    }

    private func completeWaiters() {
        let handlers = completionHandlers
        completionHandlers.removeAll()
        handlers.forEach { $0() }
    }
}
