import AVFAudio
import Foundation
import os

/// Turns a tap's buffer into the mono samples the core takes.
public enum Downmix {
    /// The mean of the buffer's channels, written into the front of `out` (grown only when too
    /// short, so the audio thread does not allocate once it has seen the largest buffer).
    /// Returns the frames written: 0 for an empty buffer, no channels or a non-float format.
    @discardableResult
    public static func mono(_ buffer: AVAudioPCMBuffer, into out: inout [Float]) -> Int {
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        guard frames > 0, channels > 0, let data = buffer.floatChannelData else { return 0 }
        if out.count < frames { out = [Float](repeating: 0, count: frames) }
        let scale = 1 / Float(channels)
        out.withUnsafeMutableBufferPointer { dst in
            if buffer.format.isInterleaved {
                // One buffer, channels side by side.
                let src = data[0]
                for i in 0..<frames {
                    var sum: Float = 0
                    for c in 0..<channels { sum += src[i * channels + c] }
                    dst[i] = sum * scale
                }
            } else {
                for i in 0..<frames { dst[i] = data[0][i] }
                for c in 1..<channels {
                    let src = data[c]
                    for i in 0..<frames { dst[i] += src[i] }
                }
                if channels > 1 { for i in 0..<frames { dst[i] *= scale } }
            }
        }
        return frames
    }
}

/// The audio thread's handle on the core. It HOLDS the bridge: as long as a tap (or the debug
/// signal) can call `push`, the bridge cannot be freed, whoever else lets go of it. `close()`
/// makes every later push a no-op; `Microphone.stop()` removes the tap and stops the engine
/// first, then closes, then drops its reference - only then can the bridge's `ts_free` run.
/// Thread-safe: `push` from the audio thread, `close`/`takeStats` from the main thread.
public final class AudioFeed: @unchecked Sendable {
    private let bridge: CoreBridge
    private let lock = OSAllocatedUnfairLock()
    private var scratch = [Float](repeating: 0, count: 4096)
    private var closed = false
    private var framesSinceStats = 0
    private var lastRate: Double = 0

    public init(bridge: CoreBridge) {
        self.bridge = bridge
    }

    /// Downmixes the buffer and feeds it. Returns the frames fed (0 once closed).
    @discardableResult
    public func push(_ buffer: AVAudioPCMBuffer) -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return 0 }
        let n = Downmix.mono(buffer, into: &scratch)
        guard n > 0 else { return 0 }
        let rate = buffer.format.sampleRate
        let ok = scratch.withUnsafeBufferPointer { bridge.feed($0.baseAddress!, count: n, sampleRate: rate) }
        guard ok else { return 0 }
        framesSinceStats += n
        lastRate = rate
        return n
    }

    /// No push feeds the core after this returns (a push in progress finishes first: same lock).
    public func close() {
        lock.lock()
        closed = true
        lock.unlock()
    }

    public var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    /// Frames fed since the last call, and the last sample rate (for the once-a-second log).
    public func takeStats() -> (frames: Int, rate: Double) {
        lock.lock()
        defer { lock.unlock() }
        let out = (framesSinceStats, lastRate)
        framesSinceStats = 0
        return out
    }
}

/// A deterministic test signal for the debug feed (`TSD_FAKE_AUDIO=<bpm>`) and the tests: a
/// decaying 55 Hz burst on every beat plus quiet noise, phase-continuous across buffers, two
/// channels (the right one inverted noise, so the downmix is exercised).
public struct BeatSignal: Sendable {
    public let bpm: Double
    public let sampleRate: Double
    private var position: Int = 0
    private var seed: UInt64 = 0x9E37_79B9_7F4A_7C15

    public init(bpm: Double, sampleRate: Double = 48000) {
        self.bpm = bpm
        self.sampleRate = sampleRate
    }

    /// Seconds of signal produced so far.
    public var elapsed: Double { Double(position) / sampleRate }

    private mutating func noise() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return Float(Double(seed >> 11) / Double(1 << 52) - 1)
    }

    /// The next `frames` frames as a stereo, non-interleaved float buffer.
    public mutating func next(frames: Int) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        let left = buffer.floatChannelData![0], right = buffer.floatChannelData![1]
        let beat = 60 / bpm
        for i in 0..<frames {
            let t = Double(position + i) / sampleRate
            let since = t.truncatingRemainder(dividingBy: beat)
            let kick = Float(0.85 * exp(-since * 14) * sin(2 * .pi * 55 * since))
            let n = 0.004 * noise()
            left[i] = kick + n
            right[i] = kick - n
        }
        position += frames
        return buffer
    }
}

/// What the app does about the microphone, from the permission, the device and whether the
/// process has a usage description (a bare binary has none: macOS may kill it on first use).
public enum MicrophoneDecision {
    public enum Permission: Sendable { case authorized, notDetermined, denied, restricted }

    public enum Action: Equatable, Sendable {
        /// Open the device and feed the core.
        case run
        /// Ask once (the system prompt is the user's); decide again when it answers.
        case requestAccess
        /// Do not listen; the core shows why.
        case show(AudioState)
    }

    /// Re-run the decision now? Only a status read, made on events (menu or settings window
    /// opened, unlock, session active, app active): when the microphone is wanted, the panels show
    /// "no permission" and the permission is granted now (the user allowed it in System Settings).
    public static func recheck(active: Bool, lastShown: AudioState?, permission: Permission) -> Bool {
        active && lastShown == .noPermission && permission == .authorized
    }

    /// `alreadyAsked`: a request was made this run - a still undetermined answer is not asked
    /// again (no retry loop), the panels say "access is off".
    public static func decide(permission: Permission, hasDevice: Bool, hasUsageString: Bool,
                              alreadyAsked: Bool) -> Action {
        guard hasUsageString else { return .show(.noPermission) }
        switch permission {
        case .denied, .restricted: return .show(.noPermission)
        case .notDetermined: return alreadyAsked ? .show(.noPermission) : .requestAccess
        case .authorized: return hasDevice ? .run : .show(.noDevice)
        }
    }
}
