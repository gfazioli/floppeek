import Foundation

/// An IFF 8SVX sound: signed 8-bit samples at a rate of the file's choosing, a
/// one-shot part played once and a repeat part that loops while a note is held, raw
/// or Fibonacci-delta compressed, mono or stereo. Only the first octave is read: an
/// instrument file may carry the same sample again at half speed for each lower
/// octave, and the first is the sound itself.
public struct SVXSound: Sendable {
    public enum Compression: Equatable, Sendable { case none, fibonacciDelta }

    /// Samples per second.
    public let rate: Int
    /// One or two channels (left, right) of equal length.
    public let channels: [[Int8]]
    /// The first `oneShot` samples play once; the next `repeatCount` loop. A sound
    /// with no repeat part is a one-shot.
    public let oneShot: Int
    public let repeatCount: Int
    public let octaves: Int
    public let compression: Compression
    /// 0 … 1, from the header's fixed-point volume (65536 = full).
    public let volume: Double
    public let name: String?
    public let author: String?
    public let copyright: String?
    public let annotations: [String]
    /// The samples the header promises for the first octave: more than `sampleCount`
    /// when the body ends early, so the waveform shows where the sound is cut.
    public let promisedSamples: Int

    /// No Amiga sample is this long; a lying header must not make an extension
    /// allocate what it asks for. 16 M samples is ten minutes at 28 kHz.
    public static let maxSamples = 1 << 24

    public init(data: Data) throws {
        try self.init(form: IFFForm(data: data))
    }

    public init(form: IFFForm) throws {
        guard form.type == "8SVX" else { throw IFFError.unsupportedType(form.type) }
        let cannot = "This sound cannot be played."
        guard let headerData = form.chunk("VHDR") else {
            throw IFFError.unreadable(IFFFault("No VHDR chunk.", "The sound has no header.", comment: "no VHDR chunk"))
        }
        let header = [UInt8](headerData)
        guard header.count >= 20 else {
            throw IFFError.unreadable(IFFFault("A short VHDR chunk.", "The sound has no header.",
                                               chunk: "VHDR", comment: "\(header.count) bytes, 20 expected"))
        }
        let oneShotHi = Int(be32(header, 0)), repeatHi = Int(be32(header, 4))
        let rate = Int(be16(header, 12))
        let octaves = max(1, Int(header[14]))
        let compressionByte = header[15]
        let volumeFixed = Int(Int32(bitPattern: be32(header, 16)))
        guard rate > 0 else {
            throw IFFError.unreadable(IFFFault("No sample rate.", cannot, chunk: "VHDR", comment: "0 samples a second"))
        }
        let compression: Compression
        switch compressionByte {
        case 0: compression = .none
        case 1: compression = .fibonacciDelta
        default:
            throw IFFError.unreadable(IFFFault("Unknown compression (\(compressionByte)).", cannot,
                                               chunk: "BODY", comment: "unknown compression (\(compressionByte))"))
        }
        guard let packed = form.chunk("BODY").map({ [UInt8]($0) }) else {
            throw IFFError.unreadable(IFFFault("No BODY chunk.", "The sound has no samples.", comment: "no BODY chunk"))
        }

        // CHAN: 2 left, 4 right, 6 both; stereo stores all of the left channel, then
        // all of the right, each compressed on its own.
        let chan = form.chunk("CHAN").map { be32([UInt8]($0), 0) } ?? 2
        let stereo = chan == 6

        // The boundary comes from the length BODY declares, so a file cut short loses
        // the end of the right channel instead of moving left samples into it
        let declared = form.chunks.first { $0.id == "BODY" }?.declaredLength ?? packed.count
        let half = declared / 2
        let halves: [[UInt8]] = stereo
            ? [Array(packed.prefix(half)), Array(packed.dropFirst(half).prefix(half))]
            : [packed]
        var channels: [[Int8]] = halves.map { half in
            switch compression {
            case .none: half.prefix(Self.maxSamples).map { Int8(bitPattern: $0) }
            case .fibonacciDelta: Self.unpackFibonacci(half)
            }
        }

        // The first octave is oneShot + repeat samples; a header that says none, or
        // more than the body holds, gets the whole body.
        let available = channels.map(\.count).min() ?? 0
        if available == 0 {
            throw IFFError.unreadable(form.emptyBodyFault("An empty BODY chunk.", "The sound has no samples.", comment: "no samples"))
        }
        var oneShot = oneShotHi, repeatCount = repeatHi
        let firstOctave = oneShotHi + repeatHi
        if firstOctave == 0 {
            oneShot = available
            repeatCount = 0
        } else if firstOctave > available {
            oneShot = min(oneShotHi, available)
            repeatCount = available - oneShot
        }
        let length = oneShot + repeatCount
        channels = channels.map { Array($0.prefix(length)) }

        self.rate = rate
        self.channels = channels
        self.oneShot = oneShot
        self.repeatCount = repeatCount
        self.octaves = octaves
        self.compression = compression
        // 0 is read as unset, not as silence: a preview that played nothing at Play would
        // look broken, and players of the time (SoX, FFmpeg) ignore the field altogether
        self.volume = volumeFixed <= 0 ? 1 : min(1, Double(volumeFixed) / 65536)
        self.name = form.text("NAME")
        self.author = form.text("AUTH")
        self.copyright = form.text("(c) ")
        self.annotations = form.all("ANNO").compactMap(IFFForm.text)
        self.promisedSamples = max(firstOctave, oneShot + repeatCount)
    }

    public var sampleCount: Int { oneShot + repeatCount }
    public var duration: Double { Double(sampleCount) / Double(rate) }
    public var loops: Bool { repeatCount > 0 }

    /// Fibonacci-delta, from the 8SVX specification (Steve Hayes): a pad byte, the
    /// first sample, then two 4-bit codes a byte (high first), each adding a step
    /// from a Fibonacci-like table to the running value. n bytes give 2(n - 2)
    /// samples. The value wraps as the original's signed byte arithmetic does.
    static let fibonacci: [Int8] = [-34, -21, -13, -8, -5, -3, -2, -1, 0, 1, 2, 3, 5, 8, 13, 21]

    static func unpackFibonacci(_ source: [UInt8]) -> [Int8] {
        guard source.count > 2 else { return [] }
        var value = Int8(bitPattern: source[1])
        var out = [Int8]()
        out.reserveCapacity(min((source.count - 2) * 2, maxSamples))
        for byte in source.dropFirst(2) {
            if out.count + 2 > maxSamples { break }
            value = value &+ fibonacci[Int(byte >> 4)]
            out.append(value)
            value = value &+ fibonacci[Int(byte & 0x0F)]
            out.append(value)
        }
        return out
    }
}
