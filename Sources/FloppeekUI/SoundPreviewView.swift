import FloppeekCore
import SwiftUI

/// The Quick Look preview of an 8SVX sound: the disk preview's blue screen and window,
/// holding the facts, the waveform (the repeat part on the ghost dither, in orange),
/// a ruler, the Play and Loop gadgets, the time and a level meter, then the file's
/// strings. Nothing sounds until Play is pressed; Space stays Quick Look's.
public struct SoundPreviewView: View {
    private let player: SoundPlayer
    private let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(player: SoundPlayer, fileName: String) {
        self.player = player
        title = player.sound.name ?? (fileName as NSString).deletingPathExtension
    }

    private var sound: SVXSound { player.sound }
    private static let fontSize: CGFloat = 16

    static func wellRange(stereo: Bool) -> (preferred: CGFloat, min: CGFloat, max: CGFloat) {
        stereo ? (258, 130, 482) : (192, 96, 320)
    }

    /// 760 wide; tall enough for the well at its preferred height and every string.
    public static func preferredSize(_ sound: SVXSound) -> CGSize {
        let rows = sound.stringRows(columns: 88).count
        let well = wellRange(stereo: sound.channels.count == 2).preferred
        return CGSize(width: 760, height: 190 + well + (rows > 0 ? 10 + 18 * CGFloat(rows) : 0) + (sound.damage == nil ? 0 : 18))
    }

    public var body: some View {
        AmigaWindow(title: title) {
            GeometryReader { space in
                let rows = sound.stringRows(columns: Int(space.size.width / 8))
                let facts: CGFloat = sound.damage == nil ? 34 : 52
                let strings: CGFloat = rows.isEmpty ? 0 : 12 + 18 * CGFloat(rows.count) - 2
                let range = Self.wellRange(stereo: sound.channels.count == 2)
                let room = space.size.height - facts - 12 - 4 - 16 - 12 - 32
                let well = max(range.min, min(range.max, room - strings))
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sound.summary).foregroundStyle(Workbench.orange)
                        Text(sound.details).foregroundStyle(Workbench.white)
                        if let damage = sound.damage { Text(damage).foregroundStyle(Workbench.white) }
                    }
                    .lineLimit(1)
                    .textSelection(.enabled)
                    WaveWell(sound: sound)
                        .frame(height: well)
                        .overlay(alignment: .topLeading) { Playhead(player: player, width: space.size.width) }
                        .padding(.top, 12)
                        .accessibilityElement()
                        .accessibilityLabel(sound.waveformDescription)
                    Ruler(sound: sound, width: space.size.width)
                        .frame(height: 16)
                        .padding(.top, 4)
                    Controls(player: player, reduceMotion: reduceMotion)
                        .frame(height: 32)
                        .padding(.top, 12)
                    if !rows.isEmpty && room - well >= strings {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                (Text(row.label).foregroundColor(Workbench.orange) + Text(row.value).foregroundColor(Workbench.white))
                                    .lineLimit(1)
                                    .frame(height: 16)
                            }
                        }
                        .textSelection(.enabled)
                        .padding(.top, 12)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .font(Topaz.font(Self.fontSize))
            .padding(12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Workbench.blue)
        .onDisappear { player.stop() }
    }
}

// MARK: The well

/// The waveform, drawn once per size: per lane the repeat part's dither, the zero
/// line, one bar per 2 pt column from its lowest to its highest sample (joined to the
/// column before, so the line never breaks), white in the one-shot part and orange
/// in the repeat part, the repeat marker and its flag, and the channel's letter.
/// Columns past what the file held are solid blue: a damaged sound visibly ends early.
private struct WaveWell: View, Equatable {
    let sound: SVXSound

    nonisolated static func == (a: WaveWell, b: WaveWell) -> Bool { a.sound.channels == b.sound.channels }

    var body: some View {
        Canvas { context, size in
            let lanes = sound.channels.count
            let laneHeight = lanes == 2 ? ((size.height - 2) / 2).rounded(.down) : size.height
            let columns = max(1, Int(size.width / 2))
            let total = max(1, sound.promisedSamples)
            let repeatColumn = sound.loops ? sound.oneShot * columns / total : columns
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Workbench.black))
            if lanes == 2 {
                context.fill(Path(CGRect(x: 0, y: laneHeight, width: size.width, height: 2)), with: .color(Workbench.blue))
            }
            for (lane, samples) in sound.channels.enumerated() {
                let top = CGFloat(lane) * (laneHeight + 2)
                Self.drawLane(&context, samples: samples, top: top, height: laneHeight, width: size.width,
                              columns: columns, total: total, oneShot: sound.oneShot, repeatColumn: repeatColumn,
                              loops: sound.loops)
                if lanes == 2 {
                    let tag = CGRect(x: size.width - 4 - 16, y: top + 4, width: 16, height: 20)
                    context.fill(Path(tag), with: .color(Workbench.black))
                    context.draw(Text(lane == 0 ? "L" : "R").font(Topaz.font(16)).foregroundColor(.white),
                                 at: CGPoint(x: tag.midX, y: tag.midY))
                }
            }
        }
    }

    static func drawLane(_ context: inout GraphicsContext, samples: [Int8], top: CGFloat, height: CGFloat, width: CGFloat,
                         columns: Int, total: Int, oneShot: Int, repeatColumn: Int, loops: Bool) {
        let repeatX = CGFloat(repeatColumn * 2)
        // 1. The repeat part's ground: blue on black, 2 pt cells
        if loops {
            context.fill(ghostDither(CGRect(x: repeatX, y: top, width: CGFloat(columns) * 2 - repeatX, height: height)),
                         with: .color(Workbench.blue))
        }
        // 2. The zero line
        let centre = top + (height / 4).rounded(.down) * 2
        context.fill(Path(CGRect(x: 0, y: centre, width: repeatX, height: 2)), with: .color(Workbench.blue))
        if loops {
            context.fill(Path(CGRect(x: repeatX, y: centre, width: width - repeatX, height: 2)), with: .color(Workbench.black))
        }
        // 3. The wave
        let half = ((height / 2 - 6) / 2).rounded(.down)
        let lift = { (value: Int8) in (Double(value) / 128 * half).rounded() * 2 }
        var white = Path(), orange = Path(), missing = Path()
        var previous: Int8?
        for column in 0 ..< columns {
            let start = column * total / columns
            let end = max(start + 1, (column + 1) * total / columns)
            let x = CGFloat(column) * 2
            guard start < samples.count else {
                missing.addRect(CGRect(x: x, y: top, width: 2, height: height))
                continue
            }
            let slice = samples[start ..< min(end, samples.count)]
            var low = slice.min() ?? 0, high = slice.max() ?? 0
            if let previous { low = min(low, previous); high = max(high, previous) }
            previous = slice.last
            let y = centre - lift(high)
            let bar = CGRect(x: x, y: y, width: 2, height: centre - lift(low) - y + 2)
            if start < oneShot { white.addRect(bar) } else { orange.addRect(bar) }
        }
        context.fill(white, with: .color(Workbench.white))
        context.fill(orange, with: .color(Workbench.orange))
        context.fill(missing, with: .color(Workbench.blue))
        // 4. The repeat marker and its flag
        if loops {
            context.fill(Path(CGRect(x: repeatX, y: top, width: 2, height: height)), with: .color(Workbench.orange))
            context.fill(Path(CGRect(x: repeatX + 2, y: top, width: 8, height: 8)), with: .color(Workbench.orange))
        }
    }
}

/// 2 pt wide across the whole well, in complement, only while playing: a layer of
/// its own, so the wave is not redrawn.
private struct Playhead: View {
    let player: SoundPlayer
    let width: CGFloat

    var body: some View {
        if player.isPlaying {
            // a 2 pt column moves at most every few frames: thirty a second is enough
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                let columns = max(1, Int(width / 2))
                let total = max(1, player.sound.promisedSamples)
                let x = CGFloat((player.position ?? 0) * columns / total * 2)
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
                    .offset(x: x)
                    .blendMode(.difference)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct Ruler: View {
    let sound: SVXSound
    let width: CGFloat

    var body: some View {
        let end = String(format: "%.2f s", sound.duration)
        let columns = max(1, Int(width / 2))
        let marker = CGFloat(sound.oneShot * columns / max(1, sound.promisedSamples) * 2)
        // `repeat` 4 pt right of the marker; too near the end label, 4 pt left of it;
        // too near the `0` as well, not at all
        let right = width - CGFloat(end.count) * 8
        let label: CGFloat? = !sound.loops ? nil
            : marker + 4 + 48 <= right - 16 ? marker + 4
            : marker - 4 - 48 >= 8 + 16 ? marker - 4 - 48 : nil
        ZStack(alignment: .topLeading) {
            Text("0").foregroundStyle(Workbench.white)
            Text(end).foregroundStyle(Workbench.white).frame(maxWidth: .infinity, alignment: .trailing)
            if let label { Text("repeat").foregroundStyle(Workbench.orange).offset(x: label) }
        }
        .lineLimit(1)
    }
}

// MARK: The controls

private struct Controls: View {
    let player: SoundPlayer
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button(action: { player.isPlaying ? player.stop() : player.play() }) {
                HStack(spacing: 10) {
                    Glyph(stop: player.isPlaying)
                    Text(player.isPlaying ? "Stop" : "Play")
                }
            }
            .buttonStyle(GadgetStyle(kind: player.isPlaying ? .stop : .play, width: 104))
            .accessibilityLabel(player.isPlaying ? "Stop" : "Play")
            if player.sound.loops {
                Button(action: { player.setLooping(!player.looping) }) {
                    HStack(spacing: 10) {
                        // the lamp: black while off, orange while the gadget is in
                        Rectangle()
                            .fill(player.looping ? Workbench.orange : Workbench.black)
                            .frame(width: 8, height: 8)
                        Text("Loop")
                    }
                }
                .buttonStyle(GadgetStyle(kind: .loop(on: player.looping), width: 88))
                .padding(.leading, 8)
                .accessibilityLabel("Loop")
                .accessibilityAddTraits(player.looping ? .isSelected : [])
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.isPlaying)) { _ in
                HStack(spacing: 0) {
                    Text(time).foregroundStyle(Workbench.white).padding(.leading, 16)
                    Spacer(minLength: 16)
                    if !reduceMotion { LevelMeter(player: player) }
                }
            }
        }
        if let failure = player.failure {
            Text(failure).foregroundStyle(Workbench.white).lineLimit(1)
        }
    }

    private var time: String {
        let position = Double(player.position ?? 0) / Double(player.sound.rate)
        return String(format: "%.2f / %.2f s", player.isPlaying ? position : 0, player.sound.duration)
    }
}

/// Play's triangle (eight 2 pt rows, 2 to 8 pt wide and back) or Stop's square, drawn:
/// Topaz has no such glyphs.
private struct Glyph: View {
    let stop: Bool

    var body: some View {
        if stop {
            Rectangle().frame(width: 12, height: 12)
        } else {
            Canvas { context, _ in
                for (row, width) in [2, 4, 6, 8, 8, 6, 4, 2].enumerated() {
                    context.fill(Path(CGRect(x: 0, y: CGFloat(row) * 2, width: CGFloat(width), height: 2)), with: .foreground)
                }
            }
            .frame(width: 8, height: 16)
        }
    }
}

/// A Workbench gadget: a 2 pt bevel lit from the top left, reversed while pressed (or
/// while a toggle is in), the content moved 2 pt right and down.
private struct GadgetStyle: ButtonStyle {
    enum Kind: Equatable { case play, stop, loop(on: Bool) }
    let kind: Kind
    let width: CGFloat
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || kind == .loop(on: true)
        let (fill, ink): (Color, Color) = {
            if down { return (Workbench.black, Workbench.orange) }
            switch kind {
            case .play: return (hovering ? Workbench.orangeLit : Workbench.orange, Workbench.black)
            case .stop: return (hovering ? Workbench.grey : Workbench.white, Workbench.black)
            case .loop: return (hovering ? Workbench.blueDeep : Workbench.blue, Workbench.white)
            }
        }()
        return configuration.label
            .foregroundStyle(ink)
            .offset(x: down ? 2 : 0, y: down ? 2 : 0)
            .frame(width: width, height: 32)
            .background(fill)
            .overlay { Bevel(light: down ? Workbench.black : Workbench.white, dark: down ? Workbench.white : Workbench.black) }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

private struct Bevel: View {
    let light: Color
    let dark: Color

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 2)), with: .color(light))
            context.fill(Path(CGRect(x: 0, y: 0, width: 2, height: size.height)), with: .color(light))
            context.fill(Path(CGRect(x: 0, y: size.height - 2, width: size.width, height: 2)), with: .color(dark))
            context.fill(Path(CGRect(x: size.width - 2, y: 0, width: 2, height: size.height)), with: .color(dark))
        }
        .allowsHitTesting(false)
    }
}

/// Sixteen segments (two rows for stereo), lit by the loudest sample of the last
/// 1/30 s before the playhead, read from the samples in memory; it rises at once and
/// falls one segment a frame at most. Orange to 12, white above; all dark at rest.
private struct LevelMeter: View {
    let player: SoundPlayer
    /// What was lit at the last tick, so the fall is one segment a tick: kept out of
    /// SwiftUI's state, whose every write would evaluate the body again.
    private final class Decay {
        private var lit = [0, 0]
        /// Rises at once to `target`, falls one segment a tick at most; remembers it.
        func step(_ target: [Int], channels: Int) -> [Int] {
            let shown = (0 ..< channels).map { max(target[$0], lit[$0] - 1) }
            lit = shown + [0, 0]
            return shown
        }
    }
    @State private var decay = Decay()

    var body: some View {
        let channels = player.sound.channels.count
        let shown = decay.step(targets(), channels: channels)
        Canvas { context, _ in
            let height: CGFloat = channels == 2 ? 7 : 16
            for channel in 0 ..< channels {
                for segment in 0 ..< 16 {
                    let rect = CGRect(x: CGFloat(segment) * 8, y: CGFloat(channel) * (height + 2) + (channels == 2 ? 7 : 8),
                                      width: 6, height: height)
                    let on = segment < shown[channel]
                    context.fill(Path(rect), with: .color(!on ? Workbench.black : segment < 12 ? Workbench.orange : Workbench.white))
                }
            }
        }
        .frame(width: 126, height: 32)
        .accessibilityHidden(true)
    }

    private func targets() -> [Int] {
        guard let position = player.position else { return [0, 0] }
        let window = max(1, player.sound.rate / 30)
        return player.sound.channels.map { samples in
            var peak = 0
            for index in max(0, position - window) ..< max(max(0, position - window), min(samples.count, position + 1)) {
                peak = max(peak, abs(Int(samples[index])))
            }
            return Int((Double(peak) / 128 * 16).rounded(.up))
        } + [0, 0]
    }
}
