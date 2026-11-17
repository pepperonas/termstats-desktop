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
/// unlocked after its memory went away. `lock`/`unlock` are `mlock`/`munlock` unless injected;
/// an op returns 0 or an error code (the default ops capture `errno` at the call itself).
///
/// Cost: the wired memory is 2 surfaces x grid pixels x 4 bytes per display (Retina 2980x1672 ->
/// 2 x 19.9 MB, a 1490x836 external -> 2 x 5 MB, together ~50 MB) taken out of what the system can
/// compress or swap. The setting `keepMemoryResident` (default on) switches it off.
public final class MemoryWiring {
    public typealias Op = (UnsafeRawPointer, Int) -> Int32

    /// Wire only while the dashboard runs and the setting asks for it.
    public static func wanted(running: Bool, keepResident: Bool) -> Bool { running && keepResident }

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
    /// The error code of the last failed lock (0 = none).
    public private(set) var lastError: Int32 = 0

    public init(lock: @escaping Op = { mlock($0, $1) == 0 ? 0 : errno },
                unlock: @escaping Op = { munlock($0, $1) == 0 ? 0 : errno }) {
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
            let code = lock(start, length)
            region.locked = code == 0
            if code != 0 { lastError = code }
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
                let code = lock(regions[i].start, regions[i].length)
                regions[i].locked = code == 0
                if code != 0 { failed += 1; lastError = code }
            } else if regions[i].locked {
                _ = unlock(regions[i].start, regions[i].length)
                regions[i].locked = false
            }
        }
        return failed
    }
}
