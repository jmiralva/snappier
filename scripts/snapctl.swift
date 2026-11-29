// Sends a debug command to a running Snappier with the debug bridge on
// (`defaults write dev.snappier.app debugBridge -bool true`, then relaunch).
//
//   swiftc scripts/snapctl.swift -o build/snapctl
//   build/snapctl edit path=/path/to/capture.png
//   build/snapctl drag x1=100 y1=100 x2=300 y2=200
//   build/snapctl key chars=r
//   build/snapctl key chars=c mods=cmd
//   build/snapctl type "text=Hello"
//
// Coordinates are window points from the top-left of Snappier's key window.
import Foundation

let args = CommandLine.arguments.dropFirst()
guard let command = args.first else {
    FileHandle.standardError.write(Data("usage: snapctl <command> [key=value ...]\n".utf8))
    exit(2)
}
var info: [String: String] = ["command": command]
for pair in args.dropFirst() {
    guard let eq = pair.firstIndex(of: "=") else { continue }
    info[String(pair[..<eq])] = String(pair[pair.index(after: eq)...])
}
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("dev.snappier.debug"),
    object: nil,
    userInfo: info,
    deliverImmediately: true
)
