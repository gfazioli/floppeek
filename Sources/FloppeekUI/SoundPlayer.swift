import AVFoundation
import FloppeekCore
import Observation

/// Plays an 8SVX sound as the Amiga would: the one-shot part once, then the repeat
/// part once, or again and again while Loop is on, until `stop`. Turning Loop on or
/// off while it plays takes effect at the end of the current pass. The samples go to
/// the engine at the file's own rate; the mixer converts. It never starts by itself.
@MainActor @Observable
public final class SoundPlayer {
    public private(set) var isPlaying = false
    public private(set) var looping = false
    /// Why the last `play` failed (no audio device, say), or nil.
    public private(set) var failure: String?

    public let sound: SVXSound
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let oneShot: AVAudioPCMBuffer?
    private let repeatPart: AVAudioPCMBuffer?
    /// Bumped by every play and stop, so a finished buffer's callback from an
    /// earlier play cannot stop a later one.
    private var generation = 0

    public init(sound: SVXSound) {
        self.sound = sound
        let channels = AVAudioChannelCount(max(1, sound.channels.count))
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(sound.rate), channels: channels)!
        oneShot = Self.buffer(sound, format: format, range: 0 ..< sound.oneShot)
        repeatPart = Self.buffer(sound, format: format, range: sound.oneShot ..< sound.sampleCount)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// From the first sample.
    public func play() {
        stop()
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            failure = "No sound: \(error.localizedDescription)"
            return
        }
        failure = nil
        generation += 1
        guard oneShot != nil || repeatPart != nil else { return }
        if let oneShot {
            if repeatPart == nil {
                schedule(oneShot, options: [], endsPlay: true)
            } else {
                node.scheduleBuffer(oneShot)
            }
        }
        if let repeatPart { schedule(repeatPart, options: looping ? .loops : [], endsPlay: !looping) }
        node.play()
        isPlaying = true
    }

    public func stop() {
        generation += 1
        node.stop()
        if engine.isRunning { engine.pause() }
        isPlaying = false
    }

    /// Loop on or off. While playing, a held note goes on looping after the current
    /// pass, or a looping one plays its repeat part once more and stops.
    public func setLooping(_ on: Bool) {
        guard on != looping else { return }
        looping = on
        guard isPlaying, let repeatPart else { return }
        if on {
            // queued after the pass under way; that pass's end no longer stops anything
            schedule(repeatPart, options: .loops, endsPlay: false)
        } else {
            schedule(repeatPart, options: .interruptsAtLoop, endsPlay: true)
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, options: AVAudioPlayerNodeBufferOptions, endsPlay: Bool) {
        guard endsPlay else {
            node.scheduleBuffer(buffer, at: nil, options: options)
            return
        }
        let current = generation
        node.scheduleBuffer(buffer, at: nil, options: options, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == current, !self.looping || self.repeatPart == nil else { return }
                self.stop()
            }
        }
    }

    /// The sample under the playhead, in the sound's own samples, or nil when not
    /// playing. Past the one-shot part it wraps around the repeat part.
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
