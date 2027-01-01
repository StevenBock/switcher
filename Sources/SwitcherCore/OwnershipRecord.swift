import Foundation

/// A file naming the copy of Switcher that currently owns Cmd+Tab. The watchdog reads it to tell a crash
/// from a normal exit, and a copy that is quitting reads it to avoid undoing another copy's takeover.
public struct OwnershipRecord {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Application Support rather than the temporary folder, where macOS deletes files that go unused for
    /// three days. Without the file, the watchdog can't restore Cmd+Tab after a crash.
    public static var standard: OwnershipRecord {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return OwnershipRecord(
            url: support
                .appendingPathComponent("com.steven.switcher", isDirectory: true)
                .appendingPathComponent("cmd-tab-owner", isDirectory: false)
        )
    }

    public func claim(for token: String) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try token.write(to: url, atomically: true, encoding: .utf8)
    }

    public func isHeld(by token: String) -> Bool {
        currentToken == token
    }

    public func isHeldByAnotherCopy(than token: String) -> Bool {
        currentToken.map { $0 != token } ?? false
    }

    /// Removes the record unless another copy has claimed it since.
    public func release(_ token: String) {
        guard isHeld(by: token) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private var currentToken: String? {
        try? String(contentsOf: url, encoding: .utf8)
    }
}
