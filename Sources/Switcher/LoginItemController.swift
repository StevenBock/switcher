import Foundation
import ServiceManagement

/// Registers the running app bundle as a login item through `SMAppService`.
///
/// Only an installed copy (in `/Applications` or `~/Applications`) may register itself, so a
/// development build under `build/` never becomes the copy macOS launches at login.
enum LoginItemController {
    static var isInstalledCopy: Bool {
        isInstalled(Bundle.main.bundleURL)
    }

    static func isInstalled(_ bundleURL: URL) -> Bool {
        let bundlePath = bundleURL.resolvingSymlinksInPath().path
        let roots = [
            "/Applications/",
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path + "/",
        ]
        return roots.contains { bundlePath.hasPrefix($0) }
    }

    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static var isEnabled: Bool {
        status == .enabled
    }

    /// Toggles registration. Returns an error message when the change isn't allowed.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        guard isInstalledCopy else {
            return "Only a copy in the Applications folder can launch at login."
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
