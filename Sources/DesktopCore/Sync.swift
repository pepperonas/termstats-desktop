import CoreGraphics

/// Sends core options only when they changed: `ts_set_options` marks every row dirty, so a
/// settings change that does not touch them (pause, opacity, input device) must not call it.
public struct CoreOptionsSync: Sendable {
    private var last: CoreOptions?

    public init() {}

    /// Already sent (the bridge was created with them).
    public init(sent: CoreOptions) { last = sent }

    /// True (and remembered) when `options` differ from the last ones sent.
    public mutating func needsUpdate(_ options: CoreOptions) -> Bool {
        guard options != last else { return false }
        last = options
        return true
    }
}

/// What the selected screens look like: a screen-parameter notification rebuilds the windows
/// only when this changed (ids, frames, visible frames, scales, in order).
public struct ScreenSignature: Equatable, Sendable {
    public struct Screen: Equatable, Sendable {
        public var id: String
        public var frame: CGRect
        public var visibleFrame: CGRect
        public var scale: CGFloat

        public init(id: String, frame: CGRect, visibleFrame: CGRect, scale: CGFloat) {
            self.id = id
            self.frame = frame
            self.visibleFrame = visibleFrame
            self.scale = scale
        }
    }

    public let screens: [Screen]

    public init(_ screens: [Screen]) { self.screens = screens }
}

/// Reports the first event of each kind once (a frozen wallpaper should leave one log line,
/// not one per tick).
public struct OnceLog: Sendable {
    private var seen: Set<String> = []

    public init() {}

    /// True the first time `kind` is passed, false after that.
    public mutating func first(_ kind: String) -> Bool {
        seen.insert(kind).inserted
    }
}
