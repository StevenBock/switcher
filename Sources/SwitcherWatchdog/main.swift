import CoreGraphics
import Darwin
import Foundation

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int, _ enabled: Bool) -> CGError

guard CommandLine.arguments.count == 4, let parentPID = pid_t(CommandLine.arguments[1]) else {
    exit(64)
}

let token = CommandLine.arguments[2]
let ownershipFile = URL(fileURLWithPath: CommandLine.arguments[3])

while getppid() == parentPID {
    usleep(200_000)
}

guard
    let currentToken = try? String(contentsOf: ownershipFile, encoding: .utf8),
    currentToken == token
else {
    exit(0)
}

_ = CGSSetSymbolicHotKeyEnabled(1, true)
_ = CGSSetSymbolicHotKeyEnabled(2, true)
try? FileManager.default.removeItem(at: ownershipFile)
