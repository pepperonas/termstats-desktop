import AVFAudio
import DesktopCore
import Foundation

@MainActor
enum DownmixTests {
    /// A float buffer with the given channels' samples (all channels the same length).
    static func buffer(_ channels: [[Float]], rate: Double = 48000, interleaved: Bool = false) -> AVAudioPCMBuffer {
        let frames = channels.first?.count ?? 0
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate,
                                   channels: AVAudioChannelCount(channels.count), interleaved: interleaved)!
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(frames, 1)))!
        b.frameLength = AVAudioFrameCount(frames)
        if interleaved {
            for (c, samples) in channels.enumerated() {
                for (i, v) in samples.enumerated() { b.floatChannelData![0][i * channels.count + c] = v }
            }
        } else {
            for (c, samples) in channels.enumerated() {
                for (i, v) in samples.enumerated() { b.floatChannelData![c][i] = v }
            }
        }
        return b
    }

    static func run() {
        let t = TestRunner.shared
        t.suite("Downmix") {
            t.runTest(name: "stereo L=1, R=-1 gives zeros") {
                var out: [Float] = []
                let n = Downmix.mono(buffer([[1, 1, 1, 1], [-1, -1, -1, -1]]), into: &out)
                try assertEqual(n, 4)
                try assertEqual(Array(out.prefix(4)), [0, 0, 0, 0])
            }
            t.runTest(name: "stereo is the mean of the channels") {
                var out: [Float] = []
                Downmix.mono(buffer([[1, 0.5], [0, 0.5]]), into: &out)
                try assertEqual(Array(out.prefix(2)), [0.5, 0.5])
            }
            t.runTest(name: "mono passes through unchanged") {
                var out: [Float] = []
                let n = Downmix.mono(buffer([[0.25, -0.5, 1]]), into: &out)
                try assertEqual(n, 3)
                try assertEqual(Array(out.prefix(3)), [0.25, -0.5, 1])
            }
            t.runTest(name: "interleaved stereo is downmixed too") {
                var out: [Float] = []
                Downmix.mono(buffer([[1, 0.2], [-1, 0.4]], interleaved: true), into: &out)
                try assertEqual(out[0], 0)
                try assertTrue(abs(out[1] - 0.3) < 1e-6, "\(out[1])")
            }
            t.runTest(name: "an empty buffer writes nothing") {
                var out: [Float] = [7, 7]
                try assertEqual(Downmix.mono(buffer([[], []]), into: &out), 0)
                try assertEqual(out, [7, 7])
            }
            t.runTest(name: "the output only grows: no allocation once it is large enough") {
                var out = [Float](repeating: 9, count: 8)
                Downmix.mono(buffer([[1, 1]]), into: &out)
                try assertEqual(out.count, 8)
                try assertEqual(Array(out.prefix(3)), [1, 1, 9])
            }
            t.runTest(name: "an empty buffer is not fed: the feed reports 0 frames") {
                guard let core = CoreBridge(options: CoreOptions(views: CoreOptions.audioViews)) else { throw CoreBridgeTests.failure("no bridge") }
                let feed = AudioFeed(bridge: core)
                try assertEqual(feed.push(buffer([[], []])), 0)
                try assertEqual(feed.takeStats().frames, 0)
                try assertEqual(feed.push(buffer([[0.1, 0.1, 0.1]])), 3)
                try assertEqual(feed.takeStats().frames, 3)
                // An empty buffer at another rate is not fed at all: the rate the core saw stays.
                try assertEqual(feed.push(buffer([[], []], rate: 44100)), 0)
                try assertEqual(feed.takeStats().rate, 48000)
            }
        }
    }
}
