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
        public var displayAsleep: Bool
        public var sessionActive: Bool
        public var screenLocked: Bool
        public var onBattery: Bool
        public var lowPower: Bool
        public var settings: Settings

        public init(userPaused: Bool, anyWindowVisible: Bool, displayAsleep: Bool, sessionActive: Bool,
                    screenLocked: Bool, onBattery: Bool, lowPower: Bool, settings: Settings) {
            self.userPaused = userPaused
            self.anyWindowVisible = anyWindowVisible
            self.displayAsleep = displayAsleep
            self.sessionActive = sessionActive
            self.screenLocked = screenLocked
            self.onBattery = onBattery
            self.lowPower = lowPower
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

    /// `invisibleFor`: seconds `anyWindowVisible` has been false (0 while visible).
    public static func plan(_ c: Conditions, invisibleFor: Double) -> Plan {
        let s = c.settings.clamped()
        let stop: String?
        if c.userPaused { stop = "paused" }
        else if c.displayAsleep { stop = "display asleep" }
        else if !c.sessionActive { stop = "session inactive" }
        else if c.screenLocked { stop = "locked" }
        else if s.pauseOnBattery && c.onBattery { stop = "on battery" }
        else if !c.anyWindowVisible && invisibleFor >= invisibleGrace { stop = "not visible" }
        else { stop = nil }

        let audio = s.equalizer || s.bpm || s.level
        var interval = s.interval
        var fps = Double(s.audioFPS)
        if c.lowPower {
            interval *= 2
            fps = max(minLowPowerFPS, fps / 2)
        }
        let framePeriod = audio ? 1 / fps : interval
        let sampleEvery = audio ? max(1, Int((interval * fps).rounded())) : 1
        let running = stop == nil
        return Plan(running: running, framePeriod: framePeriod, sampleEvery: sampleEvery,
                    microphone: running && audio, reason: stop ?? "ok")
    }

    /// Seconds until "not visible" may stop the dashboard (when to re-evaluate), 0 when it may now.
    public static func invisibleRemaining(invisibleFor: Double) -> Double {
        max(0, invisibleGrace - invisibleFor)
    }
}
