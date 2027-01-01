import AppKit
import SwitcherCore

/// Keeps one copy of Switcher running, because two would fight over Cmd+Tab.
enum SingleInstance {
    /// Quits every older copy, then calls `start`. If a newer copy is running, quits this one instead.
    static func replaceOlderCopies(then start: @escaping () -> Void) {
        let copies = Bundle.main.bundleIdentifier.map(NSRunningApplication.runningApplications) ?? []
        let others = copies.filter { $0 != .current && !$0.isTerminated }
        let this = RunningCopy(.current)
        guard others.allSatisfy({ this.replaces(RunningCopy($0)) }) else {
            NSApp.terminate(nil)
            return
        }
        guard !others.isEmpty else {
            start()
            return
        }

        others.forEach { $0.terminate() }
        let deadline = Date(timeIntervalSinceNow: 2)
        var forced = false
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
            let remaining = others.filter { !$0.isTerminated }
            if remaining.isEmpty {
                timer.invalidate()
                // After a forced quit, the old copy's watchdog turns native Cmd+Tab back on within 0.2
                // seconds. Starting sooner would let it undo this copy's takeover.
                DispatchQueue.main.asyncAfter(deadline: .now() + (forced ? 0.5 : 0), execute: start)
            } else if Date() > deadline {
                // A copy that is showing an alert ignores a normal request to quit.
                forced = true
                remaining.forEach { $0.forceTerminate() }
            }
        }
    }
}

extension RunningCopy {
    init(_ application: NSRunningApplication) {
        let processIdentifier = application.processIdentifier
        self.init(processIdentifier: processIdentifier, startedAt: Self.startTime(of: processIdentifier))
    }

    /// Asks the kernel, because `NSRunningApplication.launchDate` is nil for a copy run from a shell.
    static func startTime(of processIdentifier: pid_t) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processIdentifier]
        guard sysctl(&query, u_int(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }
}
