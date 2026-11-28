import AVFoundation
import FloppeekCore
import Observation

/// Plays an 8SVX sound as the Amiga would: the one-shot part once, then the repeat
/// part looping for as long as the note is held (until `stop`), or the whole sound
/// once. The samples go to the engine at the file's own rate; the mixer converts.
/// It never starts by itself.
@MainActor @Observable
public final class SoundPlayer {
    public private(set) var isPlaying = false
    /// Why the last `play` failed (no audio device, say), or nil.
    public private(set) var failure: String?

    private let sound: SVXSound
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private let oneShot: AVAudioPCMBuffer?
    private let loop: AVAudioPCMBuffer?
    private let whole: AVAudioPCMBuffer?
    /// Bumped by every play and stop, so a finished buffer's callback from an
    /// earlier play cannot stop a later one.
    private var generation = 0

    public init(sound: SVXSound) {
        self.sound = sound
        let channels = AVAudioChannelCount(max(1, sound.channels.count))
        format = AVAudioFormat(standardFormatWithSampleRate: Double(sound.rate), channels: channels)!
        oneShot = Self.buffer(sound, format: format, range: 0 ..< sound.oneShot)
        loop = Self.buffer(sound, format: format, range: sound.oneShot ..< sound.sampleCount)
        whole = Self.buffer(sound, format: format, range: 0 ..< sound.sampleCount)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// Plays from the start. `looping` holds the note: the repeat part plays until
    /// `stop`; otherwise the sound plays once, its repeat part a single time.
    public func play(looping: Bool) {
        stop()
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            failure = "No sound: \(error.localizedDescription)"
            return
        }
        failure = nil
        generation += 1
        let current = generation
        if looping, sound.loops, let loop {
            if let oneShot { node.scheduleBuffer(oneShot) }
            node.scheduleBuffer(loop, at: nil, options: .loops)
        } else if let whole {
            node.scheduleBuffer(whole, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.generation == current else { return }
                    self.stop()
                }
            }
        } else {
            return
        }
        node.play()
        isPlaying = true
    }

    public func stop() {
        generation += 1
        node.stop()
        if engine.isRunning { engine.pause() }
        isPlaying = false
    }

    /// The sample under the playhead, in the sound's own samples, or nil when not
    /// playing. Past the one-shot part, a held note wraps around the repeat part.
    public var position: Int? {
        guard isPlaying, let rendered = node.lastRenderTime, let time = node.playerTime(forNodeTime: rendered) else { return nil }
        let played = max(0, Int(time.sampleTime))
        guard played >= sound.oneShot, sound.repeatCount > 0 else { return min(played, max(0, sound.sampleCount - 1)) }
        return sound.oneShot + (played - sound.oneShot) % sound.repeatCount
    }

    static func buffer(_ sound: SVXSound, format: AVAudioFormat, range: Range<Int>) -> AVAudioPCMBuffer? {
        guard !range.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(range.count)),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(range.count)
        let gain = Float(sound.volume) / 128
        for (c, samples) in sound.channels.enumerated() {
            let out = data[c]
            for (i, s) in range.enumerated() { out[i] = Float(samples[s]) * gain }
        }
        return buffer
    }
}
