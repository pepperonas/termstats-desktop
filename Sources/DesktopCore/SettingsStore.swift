import Foundation

/// The ONE place the app's settings live. Every UI (menu, settings window) and every outside
/// source (the reload notification) reads `current` and writes through `update` / `replace`;
/// nobody keeps a copy to write back later. A write applies its change to the store's current
/// value, so a field changed elsewhere is never reverted by a stale copy. Observers hear every
/// change, with the source that caused it.
@MainActor
public final class SettingsStore {
    /// Who changed the settings (so a UI can skip refreshing itself mid-action).
    public enum Source: Sendable, Equatable { case window, menu, reload, other }

    public private(set) var current: Settings
    private let persist: (Settings) -> Void
    private var observers: [(id: Int, call: (Settings, Settings, Source) -> Void)] = []
    private var nextID = 0

    /// `persist` is called after every change (the app saves to the defaults; tests pass nothing).
    public init(_ initial: Settings, persist: @escaping (Settings) -> Void = { _ in }) {
        current = initial.clamped()
        self.persist = persist
    }

    /// Applies `change` to the CURRENT settings, clamps, persists, notifies. Returns the result.
    @discardableResult
    public func update(from source: Source, _ change: (inout Settings) -> Void) -> Settings {
        var next = current
        change(&next)
        return set(next.clamped(), from: source, save: true)
    }

    /// Replaces everything (a reload from the defaults: already stored, so not saved again).
    @discardableResult
    public func replace(_ settings: Settings, from source: Source) -> Settings {
        set(settings.clamped(), from: source, save: false)
    }

    private func set(_ next: Settings, from source: Source, save: Bool) -> Settings {
        let old = current
        current = next
        if save { persist(next) }
        for observer in observers { observer.call(old, next, source) }
        return next
    }

    /// `call(old, new, source)` after every change. Returns a token for `unobserve`.
    @discardableResult
    public func observe(_ call: @escaping (Settings, Settings, Source) -> Void) -> Int {
        nextID += 1
        observers.append((nextID, call))
        return nextID
    }

    public func unobserve(_ token: Int) {
        observers.removeAll { $0.id == token }
    }
}

extension Settings {
    /// An opacity as an 8-bit alpha: clamped to 0...1, NaN = 0 (never a trap in the conversion).
    public static func alpha(_ opacity: Double) -> UInt8 {
        guard opacity.isFinite else { return opacity == .infinity ? 255 : 0 }
        return UInt8((min(max(opacity, 0), 1) * 255).rounded())
    }
}
