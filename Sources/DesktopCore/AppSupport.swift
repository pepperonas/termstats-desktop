import Foundation

/// At most `limit` restarts within `window` seconds. The microphone's
/// `AVAudioEngineConfigurationChange` restart uses it: a device that keeps reconfiguring itself
/// must not make the app restart the engine in a loop. A refused restart is not counted.
public struct RestartBudget: Sendable {
    public static let limit = 3
    public static let window: Double = 60

    private var times: [Double] = []

    public init() {}

    /// True (and counted) when a restart at `now` (seconds, any monotonic clock) is within budget.
    public mutating func allow(now: Double) -> Bool {
        times.removeAll { now - $0 >= Self.window }
        guard times.count < Self.limit else { return false }
        times.append(now)
        return true
    }

    public mutating func reset() { times.removeAll() }
}

extension Settings {
    /// Which defaults the settings live in.
    public enum DefaultsChoice: Equatable, Sendable {
        /// `UserDefaults.standard`: inside the app bundle, whose id IS the domain (UserDefaults
        /// refuses a suite named like the process's own bundle id).
        case standard
        /// `UserDefaults(suiteName:)`: the bare binary, the tests, any other host.
        case suite(String)
    }

    /// The standard defaults when the bundle id equals `domain`, the named suite otherwise -
    /// both are the same file, `~/Library/Preferences/io.celox.termstats-desktop.plist`.
    public static func defaultsChoice(bundleIdentifier: String?) -> DefaultsChoice {
        bundleIdentifier == domain ? .standard : .suite(domain)
    }
}

/// Which input device the microphone opens.
public enum InputDeviceChoice {
    /// The device to select explicitly: the stored one when it is connected, else nil (the
    /// system default). A stored device that is not connected is never passed on.
    public static func explicit(stored: String?, connected: [String]) -> String? {
        guard let stored, connected.contains(stored) else { return nil }
        return stored
    }

    /// The device list changed. `running`: nil = the microphone is off; `.some(x)` = it was
    /// started for the explicit device x (nil inside = the system default). Restart when the
    /// effective device is a different one now, or when it had found no device.
    public static func restart(running: String??, stored: String?, connected: [String], noDevice: Bool) -> Bool {
        guard let running else { return false }
        return noDevice || explicit(stored: stored, connected: connected) != running
    }
}

/// The app's version (the bundle's `CFBundleShortVersionString`, from the VERSION file).
public enum AppVersion {
    /// "1.2.3": three dot-separated numbers without leading zeros, nothing else.
    public static func isPlainSemver(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return false }
        return parts.allSatisfy { p in
            !p.isEmpty && p.allSatisfy { $0.isASCII && $0.isNumber } && (p == "0" || p.first != "0")
        }
    }

    /// The line the menu shows; `app` nil = not from a bundle.
    public static func line(app: String?, core: String) -> String {
        "termstats Desktop \(app ?? "(dev build)") · core \(core)"
    }
}
