import AppKit
import CoreGraphics
import Foundation
import DesktopCore
import IOKit.ps

/// The machine-wide conditions the tick policy reads, kept current by system notifications
/// (no polling): display sleep and session (NSWorkspace), screen lock (distributed
/// `com.apple.screenIsLocked/Unlocked`), space changes (`activeSpaceDidChange`), low power mode
/// (`NSProcessInfoPowerStateDidChange`), power source (an IOPS run-loop source; the source is
/// read only when it fires). Display/session/lock follow `SystemState`: wake, session-active,
/// unlock and space change re-read all three (`CGSessionCopyCurrentDictionary`,
/// `CGDisplayIsAsleep`), so a missed edge heals without a timer. Every event also makes the app
/// re-read the windows' occlusion. Window visibility is the WallpaperController's.
///
/// Debug (only with TSD_LOG=1): `TSD_FAKE_CONDITIONS=<json>` at launch and the distributed
/// notification `io.celox.termstats-desktop.debug-conditions` (object = a JSON string) override
/// fields: displayAsleep, sessionActive, screenLocked, onBattery, lowPower, anyWindowVisible,
/// visibilityKnown.
/// Each notification replaces the overrides; `{}` clears them.
@MainActor
final class PowerState {
    static let debugNotification = Notification.Name("io.celox.termstats-desktop.debug-conditions")

    private(set) var system: SystemState
    var displayAsleep: Bool { system.displayAsleep }
    var sessionActive: Bool { system.sessionActive }
    var screenLocked: Bool { system.screenLocked }
    private(set) var onBattery = false
    private(set) var lowPower = false
    /// Debug overrides (TSD_LOG=1 only).
    private(set) var overrides: [String: Bool] = [:]

    /// Called after any change.
    var onChange: (() -> Void)?

    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?

    init() {
        system = SystemState(Self.reading())
        onBattery = Self.onBatteryNow()
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let env = ProcessInfo.processInfo.environment
        if env["TSD_LOG"] == "1", let json = env["TSD_FAKE_CONDITIONS"] { overrides = Self.parse(json) }
        Ticker.note("conditions at launch: displayAsleep=\(displayAsleep) sessionActive=\(sessionActive) "
                    + "locked=\(screenLocked) onBattery=\(onBattery) lowPower=\(lowPower)"
                    + (overrides.isEmpty ? "" : " overrides=\(overrides)"))

        let ws = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()
        for (center, name, event) in [
            (ws, NSWorkspace.screensDidSleepNotification, SystemEvent.displaySleep),
            (ws, NSWorkspace.screensDidWakeNotification, .displayWake),
            (ws, NSWorkspace.sessionDidResignActiveNotification, .sessionResign),
            (ws, NSWorkspace.sessionDidBecomeActiveNotification, .sessionActive),
            (ws, NSWorkspace.activeSpaceDidChangeNotification, .spaceChanged),
            (dist, Notification.Name("com.apple.screenIsLocked"), .locked),
            (dist, Notification.Name("com.apple.screenIsUnlocked"), .unlocked)
        ] as [(NotificationCenter, Notification.Name, SystemEvent)] {
            watch(center, name) { $0.system.apply(event, reading: PowerState.reading()) }
        }
        watch(NotificationCenter.default, .NSProcessInfoPowerStateDidChange) {
            $0.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        if env["TSD_LOG"] == "1" {
            let token = dist.addObserver(forName: Self.debugNotification, object: nil, queue: .main) { [weak self] note in
                let json = note.object as? String ?? "{}"
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.overrides = Self.parse(json)
                    Ticker.note("debug conditions: \(self.overrides)")
                    self.onChange?()
                }
            }
            tokens.append((dist, token))
        }

        // Power source: a run-loop source that fires on every change; read the source then only.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                let state = Unmanaged<PowerState>.fromOpaque(context).takeUnretainedValue()
                let now = PowerState.onBatteryNow()
                guard now != state.onBattery else { return }
                state.onBattery = now
                Ticker.note("power source: \(now ? "battery" : "AC")")
                state.onChange?()
            }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping @MainActor (PowerState) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let label = note.name.rawValue
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                Ticker.note("event: \(label) -> displayAsleep=\(self.displayAsleep) sessionActive=\(self.sessionActive) locked=\(self.screenLocked)")
                self.onChange?()
            }
        }
        tokens.append((center, token))
    }

    /// A field with its debug override applied.
    func value(_ key: String, _ real: Bool) -> Bool { overrides[key] ?? real }

    static func parse(_ json: String) -> [String: Bool] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object.compactMapValues { $0 as? Bool }
    }

    /// Display, console and lock as they are now (cheap; no timer reads it).
    static func reading() -> SystemReading {
        SystemReading(displayAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0, onConsole: onConsoleNow(), locked: lockedNow())
    }

    /// `CGSSessionScreenIsLocked` is present (and true) only while the screen is locked.
    static func lockedNow() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// Whether this session owns the console (false while another user is switched in).
    static func onConsoleNow() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        return (dict[kCGSessionOnConsoleKey as String] as? Bool) ?? true
    }

    static func onBatteryNow() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }
}
