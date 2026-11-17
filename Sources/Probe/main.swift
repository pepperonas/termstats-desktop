import DesktopCore
import Foundation

// Prints one dashboard frame as plain text: the check that the static core links and draws.
//   swift run Probe [WIDTHxHEIGHT] [THEME]
let args = CommandLine.arguments.dropFirst()
var width = 120, height = 36, theme = "default"
for arg in args {
    let parts = arg.split(separator: "x")
    if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) {
        (width, height) = (w, h)
    } else {
        theme = arg
    }
}

guard let core = CoreBridge(options: CoreOptions(interval: 0.5, theme: theme)) else {
    FileHandle.standardError.write(Data("Probe: unknown theme '\(theme)'; known: \(CoreBridge.themes.joined(separator: ", "))\n".utf8))
    exit(2)
}

// Three samples half a second apart: the first only primes the counters, the charts need two after it.
var now = ProcessInfo.processInfo.systemUptime
core.sample(now: now)
for _ in 0..<2 {
    Thread.sleep(forTimeInterval: 0.5)
    now = ProcessInfo.processInfo.systemUptime
    core.sample(now: now)
}

guard let frame = core.draw(width: width, height: height, now: now) else {
    FileHandle.standardError.write(Data("Probe: the core drew nothing\n".utf8))
    exit(1)
}
for y in 0..<frame.height {
    var line = frame.text(row: y)
    while line.last == " " { line.removeLast() }
    print(line)
}
print("termstats-native \(CoreBridge.version), ABI \(CoreBridge.abiVersion), \(frame.width)x\(frame.height), \(frame.dirtyRows.count) dirty rows")
