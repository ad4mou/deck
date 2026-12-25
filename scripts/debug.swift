// Sends a command to a running debug build and prints its state.
// Usage: swift scripts/debug.swift hover com.apple.finder   (see DebugHarness.swift)
import Foundation

let out = "/tmp/deck-state.json"
try? FileManager.default.removeItem(atPath: out)
DistributedNotificationCenter.default().postNotificationName(.init("app.deck.debug"),
    object: CommandLine.arguments.dropFirst().joined(separator: " "), userInfo: nil, deliverImmediately: true)
for _ in 0..<20 where !FileManager.default.fileExists(atPath: out) { usleep(50_000) }
print((try? String(contentsOfFile: out, encoding: .utf8)) ?? "no answer")
