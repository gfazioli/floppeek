import AppKit
import FloppeekCore

/// The Finder thumbnails of IFF files, drawn into the current AppKit context,
/// unflipped, as `QLThumbnailReply(contextSize:currentContextDrawing:)` provides it.
/// Each paints its whole context: the Finder lays a thumbnail on a white card, and a
/// transparent pixel shows white. `S` below is the request's longer side in device
/// pixels; sizes follow it, so a 16 px icon is not a shrunken 512 px one.
public enum IFFThumbnail {
    // MARK: Pictures

    /// The picture at its true pixel aspect and, from 64 px, a black rule and a strip
    /// of its palette under it: what tells an Amiga picture from a PNG at a glance.
    /// The context has the drawing's shape, fitted into the request.
    public struct PictureLayout: Equatable {
        /// In device pixels.
        public let picture: CGSize
        public let rule: CGFloat
        public let strip: CGFloat
        public let factor: CGFloat
        public var total: CGSize { CGSize(width: picture.width, height: picture.height + rule + strip) }
    }

    /// Fitted within `bounds` (device pixels); the strip's thresholds and sizes follow
    /// the longer side, `S`.
    public static func pictureLayout(_ picture: ILBMPicture, bounds: CGSize) -> PictureLayout {
        let units = picture.unitSize
        let side = max(bounds.width, bounds.height)
        let striped = side >= 64 && !picture.swatches.isEmpty
        let rule = striped ? max(1, (side / 128).rounded()) : 0
        let strip = striped ? max(4, (side / 16).rounded()) : 0
        // no floor here: a 4096-pixel picture in a 16-point icon needs less than 1 %;
        // the one-pixel minimum is on the result
        let factor = max(0, min(bounds.width / units.width, (bounds.height - strip - rule) / units.height))
        let size = CGSize(width: max(1, (units.width * factor).rounded()), height: max(1, (units.height * factor).rounded()))
        return PictureLayout(picture: size, rule: rule, strip: strip, factor: factor)
    }

    /// The context size, in points, for `maximum` points at `scale`.
    public static func pictureContextSize(_ picture: ILBMPicture, maximum: CGSize, scale: CGFloat) -> CGSize {
        let total = pictureLayout(picture, bounds: CGSize(width: maximum.width * scale, height: maximum.height * scale)).total
        return CGSize(width: total.width / scale, height: total.height / scale)
    }

    public static func drawPicture(_ picture: ILBMPicture, in rect: CGRect, scale: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let layout = pictureLayout(picture, bounds: CGSize(width: rect.width * scale, height: rect.height * scale))
        let px = { (value: CGFloat) in value / scale }
        context.setFillColor(Workbench.nsBlack.cgColor)
        context.fill(rect)

        // The picture at the top: pixel-exact when the factor is whole; enlarged to the
        // next whole factor nearest-neighbour, then reduced smoothly, when it is not, so
        // pixels stay even; reduced smoothly when it is below one
        let target = CGRect(x: rect.minX, y: rect.maxY - px(layout.picture.height),
                            width: px(layout.picture.width), height: px(layout.picture.height))
        if let image = picture.cgImage {
            let whole = layout.factor >= 1 && layout.factor == layout.factor.rounded()
            if whole || layout.factor < 1 {
                context.interpolationQuality = whole ? .none : .high
                context.draw(image, in: target)
            } else if let enlarged = enlarge(image, picture: picture, by: layout.factor.rounded(.up)) {
                context.interpolationQuality = .high
                context.draw(enlarged, in: target)
            }
        }
        // The strip: column x takes palette entry x × n / width
        guard layout.strip > 0 else { return }
        let swatches = picture.swatches
        let columns = Int(layout.picture.width)
        var x = 0
        while x < columns {
            // one fill per run of columns that take the same entry
            let entry = min(swatches.count - 1, x * swatches.count / max(1, columns))
            var end = x + 1
            while end < columns && min(swatches.count - 1, end * swatches.count / columns) == entry { end += 1 }
            let colour = swatches[entry]
            context.setFillColor(CGColor(srgbRed: CGFloat(colour.r) / 255, green: CGFloat(colour.g) / 255,
                                         blue: CGFloat(colour.b) / 255, alpha: 1))
            context.fill(CGRect(x: rect.minX + px(CGFloat(x)), y: rect.minY, width: px(CGFloat(end - x)), height: px(layout.strip)))
            x = end
        }
    }

    /// The picture enlarged nearest-neighbour by a whole factor of screen units.
    static func enlarge(_ image: CGImage, picture: ILBMPicture, by factor: CGFloat) -> CGImage? {
        let width = Int((picture.unitSize.width * factor).rounded()), height = Int((picture.unitSize.height * factor).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        bitmap.interpolationQuality = .none
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bitmap.makeImage()
    }

    // MARK: Sounds

    /// A small Workbench window holding the wave, square: a tile with the title bar's
    /// colour and a few bars under 48 px; the window from 48, its gadgets from 64, a
    /// label with the sound's length from 128 (the floppy's label says the disk's name,
    /// this one how long the sound is). One-shot bars white, repeat bars orange.
    public static func drawSound(_ sound: SVXSound, in rect: CGRect, scale: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let side = min(rect.width, rect.height) * scale
        // Drawn in device pixels from the top left, flipped into the context
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1 / scale, y: -1 / scale)
        func fill(_ r: CGRect, _ colour: NSColor) {
            context.setFillColor(colour.cgColor)
            context.fill(r)
        }
        fill(CGRect(x: 0, y: 0, width: side, height: side), Workbench.nsBlack)

        if side < 48 {
            let band = max(2, (3 * side / 16).rounded())
            fill(CGRect(x: 0, y: 0, width: side, height: band), Workbench.nsOrange)
            let bar = max(1, (side / 16).rounded())
            let count = Int((side - bar) / (2 * bar))
            let top = band + 1, bottom = side - 1
            drawBars(sound, count: count, in: CGRect(x: bar, y: top, width: side - bar, height: bottom - top),
                     barWidth: bar, pitch: 2 * bar, ranges: false, fill: fill)
            context.restoreGState()
            return
        }

        let u = side / 32
        // Title bar: orange from the frame to 4u below it, a u black rule under it
        fill(CGRect(x: u, y: u, width: side - 2 * u, height: 4 * u), Workbench.nsOrange)
        if side >= 64 {
            let gadget = CGRect(x: u + u / 2, y: u + (4 * u - 3 * u) / 2, width: 3 * u, height: 3 * u)
            context.setStrokeColor(Workbench.nsBlack.cgColor)
            context.setLineWidth(u / 2)
            context.stroke(gadget.insetBy(dx: u / 4, dy: u / 4))
            fill(CGRect(x: gadget.midX - u / 2, y: gadget.midY - u / 2, width: u, height: u), Workbench.nsBlack)
            let stripesEnd = side - u - (side >= 128 ? 5 * u : u)
            var y = u + u / 2
            while y + u / 2 <= u + 4 * u - u / 2 {
                fill(CGRect(x: gadget.maxX + u, y: y, width: max(0, stripesEnd - gadget.maxX - u), height: u / 2),
                     Workbench.nsBlack.withAlphaComponent(0.55))
                y += u
            }
        }
        var wellBottom = side - u
        if side >= 128 {
            // Depth gadget: two outlined rectangles, the second in front
            context.setStrokeColor(Workbench.nsBlack.cgColor)
            context.setLineWidth(u / 2)
            let back = CGRect(x: side - u - 4.5 * u, y: u + 0.5 * u, width: 2.5 * u, height: 2 * u)
            context.stroke(back.insetBy(dx: u / 4, dy: u / 4))
            let front = back.offsetBy(dx: 1.5 * u, dy: u)
            fill(front, Workbench.nsOrange)
            context.stroke(front.insetBy(dx: u / 4, dy: u / 4))
            // The label: white, 7u high above the bottom frame, a u black rule over it
            let label = CGRect(x: u, y: side - u - 7 * u, width: side - 2 * u, height: 7 * u)
            fill(label, .white)
            wellBottom = label.minY - u
        }
        let wellTop = 6 * u
        drawBars(sound, count: 28, in: CGRect(x: 2 * u, y: wellTop + u, width: side - 4 * u, height: wellBottom - wellTop - 2 * u),
                 barWidth: u, pitch: u, ranges: side >= 128, fill: fill)
        context.restoreGState()

        // The label's text, in the context's own (unflipped) points: the length, black
        // Topaz 4u high, centred in the white strip 7u high above the bottom frame
        guard side >= 128 else { return }
        let text = NSAttributedString(string: sound.durationLabel, attributes: [
            .font: Topaz.nsFont(4 * u / scale), .foregroundColor: Workbench.nsBlack,
        ])
        let size = text.size()
        let label = CGRect(x: rect.minX + u / scale, y: rect.maxY - side / scale + u / scale,
                           width: (side - 2 * u) / scale, height: 7 * u / scale)
        text.draw(at: CGPoint(x: label.midX - size.width / 2, y: label.midY - size.height / 2))
    }

    /// `count` bars across `area`, one per equal share of the sound, normalised to the
    /// loudest share so a quiet sound is still a shape: each the share's peak mirrored
    /// about the centre, or (`ranges`) its lowest to its highest sample; at least one
    /// pixel each way.
    static func drawBars(_ sound: SVXSound, count: Int, in area: CGRect, barWidth: CGFloat, pitch: CGFloat, ranges: Bool,
                         fill: (CGRect, NSColor) -> Void) {
        guard count > 0, sound.sampleCount > 0 else { return }
        let bins: [(low: Int, high: Int, start: Int)] = (0 ..< count).map { index in
            let start = index * sound.sampleCount / count
            let end = max(start + 1, (index + 1) * sound.sampleCount / count)
            var low = 0, high = 0
            for samples in sound.channels where start < samples.count {
                let slice = samples[start ..< min(end, samples.count)]
                low = min(low, Int(slice.min() ?? 0))
                high = max(high, Int(slice.max() ?? 0))
            }
            return (low, high, start)
        }
        let loudest = max(1, bins.map { max(-$0.low, $0.high) }.max() ?? 1)
        let centre = area.midY.rounded(.down), half = area.height / 2
        for (index, bin) in bins.enumerated() {
            let up = max(1, (CGFloat(ranges ? bin.high : max(-bin.low, bin.high)) / CGFloat(loudest) * half).rounded())
            let down = max(1, (CGFloat(ranges ? -bin.low : max(-bin.low, bin.high)) / CGFloat(loudest) * half).rounded())
            let x = area.minX + CGFloat(index) * pitch
            fill(CGRect(x: x, y: centre - up, width: barWidth, height: up + down),
                 bin.start < sound.oneShot ? .white : Workbench.nsOrange)
        }
    }

    // MARK: Files that cannot be shown

    /// A picture or a sound that cannot be shown: red on black, a frame, and from
    /// 64 px the FORM's type. Only for ILBM and 8SVX: an IFF of another type gets the
    /// Finder's own icon, or a folder of animations would turn into a wall of red.
    public static func drawGuru(type: String, in rect: CGRect, scale: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let side = min(rect.width, rect.height) * scale
        let t = max(1, (side / 16).rounded()) / scale
        context.setFillColor(NSColor.black.cgColor)
        context.fill(rect)
        context.setFillColor(Workbench.nsGuruRed.cgColor)
        let outer = rect.insetBy(dx: t, dy: t), inner = outer.insetBy(dx: t, dy: t)
        context.fill(CGRect(x: outer.minX, y: outer.minY, width: outer.width, height: t))
        context.fill(CGRect(x: outer.minX, y: inner.maxY, width: outer.width, height: t))
        context.fill(CGRect(x: outer.minX, y: outer.minY, width: t, height: outer.height))
        context.fill(CGRect(x: inner.maxX, y: outer.minY, width: t, height: outer.height))
        guard side >= 64 else { return }
        let font = Topaz.nsFont((side / 32).rounded() * 8 / scale)
        let text = NSAttributedString(string: type.trimmingCharacters(in: .whitespaces),
                                      attributes: [.font: font, .foregroundColor: Workbench.nsGuruRed])
        let size = text.size()
        text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }
}
