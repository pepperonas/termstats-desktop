import AppKit
import CoreGraphics
import Foundation
import IOKit.ps

/// The machine-wide conditions the tick policy reads, kept current by system notifications
/// (no polling): display sleep and session (NSWorkspace), screen lock (distributed
/// `com.apple.screenIsLocked/Unlocked`), low power mode (`NSProcessInfoPowerStateDidChange`),
/// power source (an IOPS run-loop source; the source is read only when it fires).
/// Window visibility is the WallpaperController's.
///
/// Debug (only with TSD_LOG=1): `TSD_FAKE_CONDITIONS=<json>` at launch and the distributed
/// notification `io.celox.termstats-desktop.debug-conditions` (object = a JSON string) override
/// fields: displayAsleep, sessionActive, screenLocked, onBattery, lowPower, anyWindowVisible.
/// Each notification replaces the overrides; `{}` clears them.
@MainActor
final class PowerState {
    static let debugNotification = Notification.Name("io.celox.termstats-desktop.debug-conditions")

    private(set) var displayAsleep = false
    private(set) var sessionActive = true
    private(set) var screenLocked = false
    private(set) var onBattery = false
    private(set) var lowPower = false
    /// Debug overrides (TSD_LOG=1 only).
    private(set) var overrides: [String: Bool] = [:]

    /// Called after any change.
    var onChange: (() -> Void)?

    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?

    init() {
        screenLocked = Self.lockedNow()
        sessionActive = Self.onConsoleNow()
        displayAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        onBattery = Self.onBatteryNow()
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let env = ProcessInfo.processInfo.environment
        if env["TSD_LOG"] == "1", let json = env["TSD_FAKE_CONDITIONS"] { overrides = Self.parse(json) }
        Ticker.note("conditions at launch: displayAsleep=\(displayAsleep) sessionActive=\(sessionActive) "
                    + "locked=\(screenLocked) onBattery=\(onBattery) lowPower=\(lowPower)"
                    + (overrides.isEmpty ? "" : " overrides=\(overrides)"))

        let ws = NSWorkspace.shared.notificationCenter
        watch(ws, NSWorkspace.screensDidSleepNotification) { $0.displayAsleep = true }
        watch(ws, NSWorkspace.screensDidWakeNotification) { $0.displayAsleep = false }
        watch(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionActive = false }
        watch(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionActive = true }
        let dist = DistributedNotificationCenter.default()
        watch(dist, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked = true }
        watch(dist, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenLocked = false }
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
                Ticker.note("event: \(label)")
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
