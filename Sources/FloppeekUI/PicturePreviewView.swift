import FloppeekCore
import SwiftUI

/// The Quick Look preview of an IFF picture: the picture is its own screen, as it was
/// on the machine, centred on its border colour (colour 0), drawn at a whole number of
/// device pixels per screen unit, nearest-neighbour; a Workbench panel under it says
/// what it is and shows its palette. No window chrome: the panel's blue around the
/// picture would falsify its colours.
public struct PicturePreviewView: View {
    private let picture: ILBMPicture
    private let image: CGImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The fade-in's steps still to go: the black over the stage is `fade / 8`.
    @State private var fade = 8

    public init(picture: ILBMPicture) {
        self.picture = picture
        image = picture.cgImage
    }

    static let border: CGFloat = 16
    static func panelHeight(_ picture: ILBMPicture) -> CGFloat { picture.damage == nil ? 62 : 82 }

    /// Where the picture goes in a stage: its size in points, and whether it had to be
    /// reduced (the only case in which it is not pixel-exact).
    struct Fit: Equatable {
        var size: CGSize
        var reduced: Bool
    }

    /// The largest whole number of device pixels per screen unit at which the picture
    /// and its border fit `stage`, at most 8 pt a unit (a small brush must not fill
    /// the screen), even for super-hires so half units stay whole; reduced to fit,
    /// aspect kept, when even one device pixel a unit is too much.
    static func fit(_ picture: ILBMPicture, in stage: CGSize, scale: CGFloat) -> Fit {
        let units = picture.unitSize
        let maxSteps = Int(8 * scale)
        let step = picture.units.x < 1 ? 2 : 1
        for s in stride(from: maxSteps - maxSteps % step, through: step, by: -step) {
            let size = CGSize(width: units.width * CGFloat(s) / scale, height: units.height * CGFloat(s) / scale)
            if size.width + 2 * border <= stage.width && size.height + 2 * border <= stage.height {
                return Fit(size: size, reduced: false)
            }
        }
        let factor = max(0.01, min((stage.width - 2 * border) / units.width, (stage.height - 2 * border) / units.height))
        return Fit(size: CGSize(width: units.width * factor, height: units.height * factor), reduced: true)
    }

    /// The panel's size for this picture: wide enough for the picture at its largest
    /// scale within 960 × 640 pt, and never narrower than the disk preview.
    public static func preferredSize(_ picture: ILBMPicture, scale: CGFloat) -> CGSize {
        let fit = fit(picture, in: CGSize(width: 960 + 2 * border, height: 640 + 2 * border), scale: scale)
        return CGSize(width: max(760, fit.size.width + 2 * border),
                      height: fit.size.height + 2 * border + panelHeight(picture))
    }

    public var body: some View {
        GeometryReader { space in
            let panel = Self.panelHeight(picture)
            let stage = CGSize(width: space.size.width, height: max(0, space.size.height - panel))
            let fit = Self.fit(picture, in: stage, scale: displayScale)
            VStack(spacing: 0) {
                stageView(stage, fit)
                PicturePanel(picture: picture, reduced: fit.reduced, width: space.size.width)
                    .frame(height: panel)
            }
        }
        .task {
            guard !reduceMotion else { fade = 0; return }
            // The palette fade every slideshow did: eight equal steps, 40 ms each
            for step in (0 ..< 8).reversed() {
                try? await Task.sleep(for: .milliseconds(40))
                fade = step
            }
        }
    }

    private func stageView(_ stage: CGSize, _ fit: Fit) -> some View {
        // The origin on a device pixel, so every Amiga pixel covers whole device pixels
        let snap = { (value: CGFloat) in (value * displayScale).rounded(.down) / displayScale }
        let origin = CGPoint(x: snap((stage.width - fit.size.width) / 2), y: snap((stage.height - fit.size.height) / 2))
        let unitHeight = fit.size.height / CGFloat(picture.height)
        let unread = CGFloat(picture.height - picture.rowsRead) * unitHeight
        return ZStack(alignment: .topLeading) {
            (picture.borderColor.map { Color(red: Double($0.r) / 255, green: Double($0.g) / 255, blue: Double($0.b) / 255) }
                ?? Workbench.black)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(fit.reduced ? .high : .none)
                    .frame(width: fit.size.width, height: fit.size.height)
                    .offset(x: origin.x, y: origin.y)
                    .accessibilityLabel("Picture, \(picture.summary)")
            }
            if unread > 0 {
                GhostDither()
                    .frame(width: fit.size.width, height: unread)
                    .offset(x: origin.x, y: origin.y + fit.size.height - unread)
            }
            Color.black.opacity(Double(fade) / 8)
        }
        .frame(width: stage.width, height: stage.height)
        .clipped()
    }
}

/// The Workbench panel under a picture: the facts on the left, the palette on the
/// right; a 2 pt black rule keeps it apart whatever the border colour.
private struct PicturePanel: View {
    let picture: ILBMPicture
    let reduced: Bool
    let width: CGFloat
    /// The swatch under the pointer: here, so a hover redraws the panel, not the picture
    @State private var hovered: Int?

    var body: some View {
        let swatches = picture.swatches
        let details = hovered.flatMap { index in
            index < swatches.count ? "colour \(index) · \(swatches[index].hexLabel)" : nil
        } ?? picture.details + (reduced ? " · reduced to fit" : "")
        let rows = [picture.summary, details] + (picture.damage.map { [$0] } ?? [])
        let longest = rows.map(\.count).max() ?? 0
        let layout = PaletteLayout(count: swatches.count, room: width - 32 - 24 - 8 * CGFloat(longest))
        VStack(spacing: 0) {
            Rectangle().fill(Workbench.black).frame(height: 2)
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        Text(row)
                            .foregroundStyle(index == 0 ? Workbench.orange : Workbench.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(height: 16)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let layout {
                    PaletteBlock(swatches: swatches, layout: layout, hovered: $hovered)
                }
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
            .background(Workbench.blue)
        }
        .font(Topaz.font(16))
    }
}

/// How the palette block lays its swatches out: columns × rows of a fixed height, and
/// the largest of 16, 8 or 4 pt wide at which it fits beside the facts; nil when it
/// does not fit at 4.
struct PaletteLayout: Equatable {
    let columns: Int
    let rows: Int
    let swatch: CGSize

    init?(count: Int, room: CGFloat) {
        guard count > 0 else { return nil }
        let (columns, rows, height): (Int, Int, CGFloat) = switch count {
        case ...32: (count, 1, 32)
        case ...64: (32, 2, 16)
        case ...128: (64, 2, 16)
        default: (64, 4, 8)
        }
        guard let width = [16, 8, 4].map(CGFloat.init).first(where: { CGFloat(columns) * $0 + 4 <= room }) else { return nil }
        self.columns = columns
        self.rows = rows
        swatch = CGSize(width: width, height: height)
    }

    var size: CGSize { CGSize(width: CGFloat(columns) * swatch.width + 4, height: CGFloat(rows) * swatch.height + 4) }

    /// The swatch under a point in the block, if any.
    func index(at point: CGPoint, count: Int) -> Int? {
        let column = Int((point.x - 2) / swatch.width), row = Int((point.y - 2) / swatch.height)
        guard point.x >= 2, point.y >= 2, column < columns, row < rows else { return nil }
        let index = row * columns + column
        return index < count ? index : nil
    }
}

private struct PaletteBlock: View {
    let swatches: [ILBMPicture.Color]
    let layout: PaletteLayout
    @Binding var hovered: Int?

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Workbench.black))
            context.fill(Path(CGRect(x: 2, y: 2, width: size.width - 4, height: size.height - 4)), with: .color(Workbench.blue))
            for (index, colour) in swatches.enumerated() {
                context.fill(Path(rect(index)), with: .color(Color(red: Double(colour.r) / 255,
                                                                   green: Double(colour.g) / 255,
                                                                   blue: Double(colour.b) / 255)))
            }
            if let hovered, hovered < swatches.count {
                context.stroke(Path(rect(hovered).insetBy(dx: 1, dy: 1)), with: .color(.white), lineWidth: 2)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hovered = layout.index(at: point, count: swatches.count)
            case .ended: hovered = nil
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Palette, \(swatches.count) colours")
    }

    private func rect(_ index: Int) -> CGRect {
        CGRect(x: 2 + CGFloat(index % layout.columns) * layout.swatch.width,
               y: 2 + CGFloat(index / layout.columns) * layout.swatch.height,
               width: layout.swatch.width, height: layout.swatch.height)
    }
}
