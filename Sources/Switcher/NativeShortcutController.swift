import AppKit
import CoreGraphics

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int, _ enabled: Bool) -> CGError

/// Takes ownership of the native Cmd+Tab symbolic hotkeys. This is intentionally isolated because
/// Apple exposes no public API for replacing them. A separately packaged watchdog restores them if
/// Switcher crashes or is force-quit.
final class NativeShortcutController {
    private static let commandTabHotKey = 1
    private static let commandShiftTabHotKey = 2
    private static let ownershipFile = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("com.steven.switcher.owner", isDirectory: false)

    private(set) var hasOwnership = false
    private var ownershipToken: String?

    func takeOwnership() -> Bool {
        guard !hasOwnership else { return true }
        let token = UUID().uuidString

        do {
            try token.write(to: Self.ownershipFile, atomically: true, encoding: .utf8)
            try startWatchdog(token: token)
        } catch {
            try? FileManager.default.removeItem(at: Self.ownershipFile)
            NSLog("Switcher: unable to start native-shortcut watchdog: %@", error.localizedDescription)
            return false
        }

        let forward = CGSSetSymbolicHotKeyEnabled(Self.commandTabHotKey, false)
        let backward = CGSSetSymbolicHotKeyEnabled(Self.commandShiftTabHotKey, false)
        guard forward == .success, backward == .success else {
            Self.restoreNativeSwitcher()
            try? FileManager.default.removeItem(at: Self.ownershipFile)
            NSLog("Switcher: native shortcut takeover failed: forward=%d backward=%d", forward.rawValue, backward.rawValue)
            return false
        }

        ownershipToken = token
        hasOwnership = true
        NSLog("Switcher: native Cmd+Tab ownership acquired")
        return true
    }

    func relinquishOwnership() {
        guard hasOwnership || ownershipToken != nil else { return }
        Self.restoreNativeSwitcher()
        removeOwnershipFileIfCurrent()
        ownershipToken = nil
        hasOwnership = false
        NSLog("Switcher: native Cmd+Tab ownership released")
    }

    static func restoreNativeSwitcher() {
        _ = CGSSetSymbolicHotKeyEnabled(commandTabHotKey, true)
        _ = CGSSetSymbolicHotKeyEnabled(commandShiftTabHotKey, true)
    }

    private func startWatchdog(token: String) throws {
        let helper = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/SwitcherWatchdog", isDirectory: false)
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw WatchdogError.missingHelper
        }

        let process = Process()
        process.executableURL = helper
        process.arguments = [
            String(ProcessInfo.processInfo.processIdentifier),
            token,
            Self.ownershipFile.path,
        ]
        try process.run()
    }

    private func removeOwnershipFileIfCurrent() {
        guard
            let ownershipToken,
            let current = try? String(contentsOf: Self.ownershipFile, encoding: .utf8),
            current == ownershipToken
        else { return }
        try? FileManager.default.removeItem(at: Self.ownershipFile)
    }

    private enum WatchdogError: LocalizedError {
        case missingHelper

        var errorDescription: String? {
            "SwitcherWatchdog is missing from the application bundle"
        }
    }
}
