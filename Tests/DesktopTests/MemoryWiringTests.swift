import DesktopCore
import Foundation

@MainActor
enum MemoryWiringTests {
    final class Log: @unchecked Sendable {
        var calls: [String] = []
        var failLock: Set<Int> = []
    }

    static func make(_ log: Log) -> MemoryWiring {
        MemoryWiring(lock: { p, n in log.calls.append("lock \(Int(bitPattern: p)) \(n)")
                         return log.failLock.contains(Int(bitPattern: p)) ? -1 : 0 },
                     unlock: { p, n in log.calls.append("unlock \(Int(bitPattern: p)) \(n)"); return 0 })
    }

    static func p(_ v: Int) -> UnsafeRawPointer { UnsafeRawPointer(bitPattern: v)! }

    static func run() {
        let t = TestRunner.shared
        t.suite("MemoryWiring") {
            t.runTest(name: "wired only while running AND the setting keeps memory resident") {
                try assertTrue(MemoryWiring.wanted(running: true, keepResident: true))
                try assertFalse(MemoryWiring.wanted(running: true, keepResident: false), "setting off: no wiring request")
                try assertFalse(MemoryWiring.wanted(running: false, keepResident: true))
                try assertFalse(MemoryWiring.wanted(running: false, keepResident: false))
            }
            t.runTest(name: "a failed lock's error code is kept as it was at that call") {
                let log = Log()
                log.failLock = [0x2000]
                let w = make(log)
                w.add(p(0x1000), 64, owner: NSObject())
                w.add(p(0x2000), 32, owner: NSObject())
                w.set(wired: true)
                try assertEqual(w.lastError, -1)
            }
            t.runTest(name: "nothing is wired until asked") {
                let log = Log()
                let w = make(log)
                w.add(p(0x1000), 64, owner: NSObject())
                try assertEqual(log.calls, [])
                try assertFalse(w.isWired)
            }
            t.runTest(name: "wiring locks every region once; asking again does nothing") {
                let log = Log()
                let w = make(log)
                w.add(p(0x1000), 64, owner: NSObject())
                w.add(p(0x2000), 32, owner: NSObject())
                try assertEqual(w.set(wired: true), 0)
                try assertEqual(w.set(wired: true), 0)
                try assertEqual(log.calls, ["lock 4096 64", "lock 8192 32"])
                try assertTrue(w.isWired)
            }
            t.runTest(name: "a region added while wired is wired at once") {
                let log = Log()
                let w = make(log)
                w.set(wired: true)
                w.add(p(0x3000), 16, owner: NSObject())
                try assertEqual(log.calls, ["lock 12288 16"])
            }
            t.runTest(name: "unwiring unlocks what was locked, and only that") {
                let log = Log()
                log.failLock = [0x2000]
                let w = make(log)
                w.add(p(0x1000), 64, owner: NSObject())
                w.add(p(0x2000), 32, owner: NSObject())
                try assertEqual(w.set(wired: true), 1, "one lock failed")
                w.set(wired: false)
                try assertEqual(log.calls, ["lock 4096 64", "lock 8192 32", "unlock 4096 64"])
                try assertFalse(w.isWired)
            }
            t.runTest(name: "released while wired: everything is unlocked, owners still alive at that moment") {
                let log = Log()
                weak var weakOwner: NSObject?
                do {
                    let w = make(log)
                    // The only strong reference to the owner is the wiring's.
                    let start = p(0x1000)
                    @MainActor func addOwner() { let owner = NSObject(); weakOwner = owner; w.add(start, 64, owner: owner) }
                    addOwner()
                    w.set(wired: true)
                    log.calls.removeAll()
                    try assertTrue(weakOwner != nil, "the wiring keeps the owner (the surface) alive")
                }
                try assertEqual(log.calls, ["unlock 4096 64"])
                try assertTrue(weakOwner == nil)
            }
            t.runTest(name: "released while not wired: nothing is unlocked") {
                let log = Log()
                do {
                    let w = make(log)
                    w.add(p(0x1000), 64, owner: NSObject())
                    w.set(wired: true)
                    w.set(wired: false)
                    log.calls.removeAll()
                }
                try assertEqual(log.calls, [])
            }
        }
    }
}
