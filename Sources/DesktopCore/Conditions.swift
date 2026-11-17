import Foundation

/// The clock behind the "not visible" rule. `sawVisible`: `.visible` was reported at least once
/// since the windows were (re)built - before that a "not visible" report is not trusted. The
/// clock counts only while nothing else stops the dashboard: it restarts when another stop
/// reason clears, so the grace period after a wake or an unlock is a real one.
public struct VisibilityClock: Sendable {
    public private(set) var sawVisible = false
    private var since: Double?

    public init() {}

    /// New windows: forget what was seen.
    public mutating func rebuilt() {
        sawVisible = false
        since = nil
    }

    /// Returns the seconds the windows have been invisible (0 while visible or blocked).
    public mutating func update(visible: Bool, blocked: Bool, now: Double) -> Double {
        if visible { sawVisible = true; since = nil; return 0 }
        if blocked { since = nil; return 0 }
        let start = since ?? now
        since = start
        return now - start
    }
}

/// A fresh read of the session/display state (`CGSessionCopyCurrentDictionary`, `CGDisplayIsAsleep`).
public struct SystemReading: Sendable {
    public var displayAsleep: Bool
    public var onConsole: Bool
    public var locked: Bool
    public init(displayAsleep: Bool, onConsole: Bool, locked: Bool) {
        self.displayAsleep = displayAsleep
        self.onConsole = onConsole
        self.locked = locked
    }
}

public enum SystemEvent: Sendable {
    case displaySleep, displayWake, sessionResign, sessionActive, locked, unlocked, spaceChanged
}

/// Display sleep, session and lock, kept by notifications. A stop edge sets its field. Every
/// event that can end a stop (wake, session active, unlock) and a space change re-read ALL three
/// states, so a missed edge heals at the next of them; the event's own field keeps the edge's
/// value (a reading taken in the same instant may still be stale).
public struct SystemState: Equatable, Sendable {
    public var displayAsleep: Bool
    public var sessionActive: Bool
    public var screenLocked: Bool

    public init(displayAsleep: Bool, sessionActive: Bool, screenLocked: Bool) {
        self.displayAsleep = displayAsleep
        self.sessionActive = sessionActive
        self.screenLocked = screenLocked
    }

    public init(_ r: SystemReading) {
        self.init(displayAsleep: r.displayAsleep, sessionActive: r.onConsole, screenLocked: r.locked)
    }

    /// `reading` is used only by the healing events and the space change.
    public mutating func apply(_ event: SystemEvent, reading: @autoclosure () -> SystemReading) {
        switch event {
        case .displaySleep: displayAsleep = true
        case .sessionResign: sessionActive = false
        case .locked: screenLocked = true
        case .displayWake: self = SystemState(reading()); displayAsleep = false
        case .sessionActive: self = SystemState(reading()); sessionActive = true
        case .unlocked: self = SystemState(reading()); screenLocked = false
        case .spaceChanged: self = SystemState(reading())
        }
    }
}
