import AppKit
import CoreGraphics
import SwitcherCore

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int, _ enabled: Bool) -> CGError

/// Takes ownership of the native Cmd+Tab symbolic hotkeys. This is intentionally isolated because
/// Apple exposes no public API for replacing them. A separately packaged watchdog restores them if
/// Switcher crashes or is force-quit.
final class NativeShortcutController {
    private static let commandTabHotKey = 1
    private static let commandShiftTabHotKey = 2

    private(set) var hasOwnership = false
    private let record = OwnershipRecord.standard
    private var ownershipToken: String?

    func takeOwnership() -> Bool {
        guard !hasOwnership else { return true }
        let token = UUID().uuidString

        do {
            try record.claim(for: token)
            try startWatchdog(token: token)
        } catch {
            record.release(token)
            NSLog("Switcher: unable to start native-shortcut watchdog: %@", error.localizedDescription)
            return false
        }

        let forward = CGSSetSymbolicHotKeyEnabled(Self.commandTabHotKey, false)
        let backward = CGSSetSymbolicHotKeyEnabled(Self.commandShiftTabHotKey, false)
        guard forward == .success, backward == .success else {
            Self.restoreNativeSwitcher()
            record.release(token)
            NSLog("Switcher: native shortcut takeover failed: forward=%d backward=%d", forward.rawValue, backward.rawValue)
            return false
        }

        ownershipToken = token
        hasOwnership = true
        NSLog("Switcher: native Cmd+Tab ownership acquired")
        return true
    }

    func relinquishOwnership() {
        guard let ownershipToken else { return }
        // A copy that has taken over since still needs the native shortcuts off.
        if !record.isHeldByAnotherCopy(than: ownershipToken) {
            Self.restoreNativeSwitcher()
            record.release(ownershipToken)
        }
        self.ownershipToken = nil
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
            record.url.path,
        ]
        try process.run()
    }

    private enum WatchdogError: LocalizedError {
        case missingHelper

        var errorDescription: String? {
            "SwitcherWatchdog is missing from the application bundle"
        }
    }
}
