import Darwin

/// Keeps memory regions (the wallpaper's IOSurfaces) wired while the dashboard runs.
///
/// Why: under memory pressure macOS moves pages that were not touched for a while to the
/// inactive list, and the next write to each such page is a soft fault. The surfaces are
/// written only every 2 s, in different rows each time - measured on this machine 600-900 faults
/// per @2x present, blit 3 ms instead of 0.3 ms (Task 9 fix round). Wired pages never fault.
/// While the dashboard is stopped (display asleep, locked, paused) the regions are unwired, so
/// hours of display sleep do not pin the memory.
///
/// Each region keeps its `owner` (the IOSurface) alive until it is unwired, so a region is never
/// unlocked after its memory went away. `lock`/`unlock` are `mlock`/`munlock` unless injected.
public final class MemoryWiring {
    public typealias Op = (UnsafeRawPointer, Int) -> Int32

    private struct Region {
        let start: UnsafeRawPointer
        let length: Int
        let owner: AnyObject
        var locked = false
    }

    private var regions: [Region] = []
    private let lock: Op
    private let unlock: Op
    public private(set) var isWired = false

    public init(lock: @escaping Op = { mlock($0, $1) }, unlock: @escaping Op = { munlock($0, $1) }) {
        self.lock = lock
        self.unlock = unlock
    }

    deinit {
        set(wired: false)
    }

    /// Adds a region; wired at once when the wiring is on. Returns false when that lock failed.
    @discardableResult
    public func add(_ start: UnsafeRawPointer, _ length: Int, owner: AnyObject) -> Bool {
        var region = Region(start: start, length: length, owner: owner)
        var ok = true
        if isWired {
            region.locked = lock(start, length) == 0
            ok = region.locked
        }
        regions.append(region)
        return ok
    }

    /// Wires or unwires every region; nothing happens when it is already in that state.
    /// Returns the number of regions that could not be locked (they are not unlocked later).
    @discardableResult
    public func set(wired: Bool) -> Int {
        guard wired != isWired else { return 0 }
        isWired = wired
        var failed = 0
        for i in regions.indices {
            if wired {
                regions[i].locked = lock(regions[i].start, regions[i].length) == 0
                if !regions[i].locked { failed += 1 }
            } else if regions[i].locked {
                _ = unlock(regions[i].start, regions[i].length)
                regions[i].locked = false
            }
        }
        return failed
    }
}
