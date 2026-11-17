import Foundation

/// Decides, from the machine's state, whether the dashboard runs at all, how often it draws and
/// samples, and whether the microphone should be open. Pure: the app gathers the conditions and
/// keeps the clock (`invisibleFor`), this only maps them to a plan.
public enum TickPolicy {
    /// Occlusion was unreliable in the spike (macOS said "visible" while both displays were
    /// covered, and it can flicker): "not visible" alone stops the dashboard only after this long.
    public static let invisibleGrace: Double = 10
    /// Low power never halves the audio frame rate below this.
    public static let minLowPowerFPS: Double = 10

    public struct Conditions: Equatable, Sendable {
        public var userPaused: Bool
        public var anyWindowVisible: Bool
        /// `.visible` was reported at least once since the windows were (re)built. Until then a
        /// "not visible" report is not trusted (it can be wrong for desktop-level windows).
        public var visibilityKnown: Bool
        public var displayAsleep: Bool
        public var sessionActive: Bool
        public var screenLocked: Bool
        public var onBattery: Bool
        public var lowPower: Bool
        /// The microphone (or the debug signal) delivers sound. Without it an audio view only
        /// shows why there is none, so the dashboard interval is enough.
        public var audioLive: Bool
        public var settings: Settings

        public init(userPaused: Bool, anyWindowVisible: Bool, visibilityKnown: Bool, displayAsleep: Bool,
                    sessionActive: Bool, screenLocked: Bool, onBattery: Bool, lowPower: Bool,
                    audioLive: Bool = true, settings: Settings) {
            self.userPaused = userPaused
            self.anyWindowVisible = anyWindowVisible
            self.visibilityKnown = visibilityKnown
            self.displayAsleep = displayAsleep
            self.sessionActive = sessionActive
            self.screenLocked = screenLocked
            self.onBattery = onBattery
            self.lowPower = lowPower
            self.audioLive = audioLive
            self.settings = settings
        }
    }

    public struct Plan: Equatable, Sendable {
        public var running: Bool
        /// Seconds between frames (draws).
        public var framePeriod: Double
        /// Every n-th frame also samples the machine.
        public var sampleEvery: Int
        public var microphone: Bool
        /// The condition that stopped it, or "ok".
        public var reason: String
        /// The sampling interval in effect (the setting, doubled on low power): the core's chart
        /// titles and axes are computed from it.
        public var interval: Double

        public init(running: Bool, framePeriod: Double, sampleEvery: Int, microphone: Bool, reason: String,
                    interval: Double = 0) {
            self.interval = interval
            self.running = running
            self.framePeriod = framePeriod
            self.sampleEvery = sampleEvery
            self.microphone = microphone
            self.reason = reason
        }

        /// Whether a one-off redraw (settings change, rebuild) makes sense: not while nobody can
        /// see the screen (display asleep, locked, another session) - resume redraws in full anyway.
        public var mayRedraw: Bool {
            running || !TickPolicy.unseen.contains(reason)
        }

        /// Seconds between samples.
        public var samplePeriod: Double { framePeriod * Double(sampleEvery) }

        /// Same timer: running state, frame period and sample stride (the reason may differ).
        public func sameCadence(as other: Plan) -> Bool {
            running == other.running && framePeriod == other.framePeriod && sampleEvery == other.sampleEvery
        }

        public var logLine: String {
            String(format: "plan: running=%@ frame=%.3f sampleEvery=%d mic=%@ reason=%@",
                   running ? "true" : "false", framePeriod, sampleEvery, microphone ? "true" : "false", reason)
        }
    }

    /// Stop reasons under which nobody sees the screen.
    static let unseen: Set<String> = ["display asleep", "session inactive", "locked"]

    /// The stop reason other than visibility, nil when none applies.
    public static func blocked(_ c: Conditions) -> String? {
        if c.userPaused { return "paused" }
        if c.displayAsleep { return "display asleep" }
        if !c.sessionActive { return "session inactive" }
        if c.screenLocked { return "locked" }
        if c.settings.pauseOnBattery && c.onBattery { return "on battery" }
        return nil
    }

    /// `invisibleFor`: seconds `anyWindowVisible` has been false (0 while visible).
    public static func plan(_ c: Conditions, invisibleFor: Double) -> Plan {
        let s = c.settings.clamped()
        let stop: String?
        if let reason = blocked(c) { stop = reason }
        else if s.pauseWhenHidden && c.visibilityKnown && !c.anyWindowVisible && invisibleFor >= invisibleGrace {
            stop = "not visible"
        }
        else { stop = nil }

        let audio = s.equalizer || s.bpm || s.level
        var interval = s.interval
        var fps = Double(s.audioFPS)
        if c.lowPower {
            interval *= 2
            fps = max(minLowPowerFPS, fps / 2)
        }
        // The audio frame rate only while sound arrives; the microphone stays wanted either way.
        let fast = audio && c.audioLive
        let framePeriod = fast ? 1 / fps : interval
        let sampleEvery = fast ? max(1, Int((interval * fps).rounded())) : 1
        let running = stop == nil
        return Plan(running: running, framePeriod: framePeriod, sampleEvery: sampleEvery,
                    microphone: running && audio, reason: stop ?? "ok", interval: interval)
    }

    /// Seconds until "not visible" may stop the dashboard (when to re-evaluate), 0 when it may now.
    public static func invisibleRemaining(invisibleFor: Double) -> Double {
        max(0, invisibleGrace - invisibleFor)
    }
}
