import Foundation

/// An IFF picture, decoded to RGBA: `FORM ILBM` (bitplanes, the Amiga's own
/// layout) or `FORM PBM ` (Deluxe Paint's chunky pixels). It reads 1 to 8 planes
/// with a palette, Extra Half-Brite, HAM6 and HAM8, and 24- and 32-bit pictures,
/// uncompressed or ByteRun1, with a mask plane or a transparent colour. A body that
/// ends early decodes as far as it goes and says so in `problems`.
public struct ILBMPicture: Sendable {
    public enum Mode: Equatable, Sendable {
        /// 1 to 8 planes, each pixel an index into the palette.
        case indexed
        /// 6 planes: 32 palette colours and the same 32 at half brightness.
        case extraHalfBrite
        /// Hold-And-Modify: each pixel either takes a palette colour or changes one
        /// component of the pixel to its left. HAM6 has 6 planes, HAM8 8.
        case ham(planes: Int)
        /// 24 or 32 planes: red, green, blue (and alpha) bytes, one plane per bit.
        case trueColor
        /// `PBM `: one byte per pixel, an index into the palette.
        case chunky
    }

    public enum Compression: Equatable, Sendable { case none, byteRun1 }

    public struct Color: Equatable, Hashable, Sendable {
        public let r, g, b: UInt8
        public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    }

    /// A Deluxe Paint colour cycle (`CRNG`): the palette entries `low...high` rotate
    /// `rate / 16384 * 60` steps a second while the picture is shown.
    public struct ColorCycle: Equatable, Sendable {
        public let low, high: Int
        public let stepsPerSecond: Double
        public let reverse: Bool
    }

    public let width: Int
    public let height: Int
    public let planes: Int
    public let mode: Mode
    public let compression: Compression
    public let palette: [Color]
    /// From `CAMG`, the screen the picture was painted for.
    public let hires: Bool
    public let superHires: Bool
    public let interlaced: Bool
    /// One pixel's width over its height, rounded to the Amiga's 1:4 … 4:1 steps
    /// when it is near one: a hires picture without interlace has pixels half as wide
    /// as they are tall, and shown square it looks stretched sideways.
    public let pixelAspect: Double
    /// Some pixels are transparent (a mask plane, or a transparent colour).
    public let hasTransparency: Bool
    /// Active colour cycles over an indexed palette; empty otherwise.
    public let cycles: [ColorCycle]
    /// Width × height × 4 bytes, RGBA, row by row from the top.
    public let pixels: [UInt8]
    /// What was wrong with the file but did not stop it from being shown.
    public let problems: [String]

    /// Larger pictures than this are refused rather than decoded: no Amiga painted
    /// one, and an extension must not allocate what a lying header asks for.
    public static let maxPixels = 4096 * 4096

    public init(data: Data) throws {
        try self.init(form: IFFForm(data: data))
    }

    public init(form: IFFForm) throws {
        let chunky: Bool
        switch form.type {
        case "ILBM": chunky = false
        case "PBM ": chunky = true
        default: throw IFFError.unsupportedType(form.type)
        }
        guard let header = form.chunk("BMHD").map({ [UInt8]($0) }), header.count >= 20 else {
            throw IFFError.unreadable("No picture header (BMHD).")
        }
        let width = Int(be16(header, 0)), height = Int(be16(header, 2))
        let planes = Int(header[8]), masking = header[9], compressionByte = header[10]
        let transparentIndex = Int(be16(header, 12))
        guard width > 0, height > 0 else { throw IFFError.unreadable("The picture is \(width) × \(height) pixels.") }
        guard width * height <= Self.maxPixels else {
            throw IFFError.unreadable("\(width) × \(height) pixels is larger than any Amiga picture.")
        }
        let compression: Compression
        switch compressionByte {
        case 0: compression = .none
        case 1: compression = .byteRun1
        default: throw IFFError.unreadable("Compression \(compressionByte) is not one Floppeek reads.")
        }

        let camg = form.chunk("CAMG").map { be32([UInt8]($0), 0) }
        let modes = camg ?? 0
        let palette = Self.palette(form.chunk("CMAP"))
        var problems: [String] = []

        let mode: Mode
        if chunky {
            guard planes == 8 else { throw IFFError.unreadable("A PBM picture with \(planes) bits a pixel.") }
            mode = .chunky
        } else if modes & 0x0800 != 0 && (5 ... 8).contains(planes) {
            mode = .ham(planes: planes)
        } else if planes == 6 && (modes & 0x0080 != 0 || (camg == nil && palette.count == 32)) {
            // Extra Half-Brite: the flag, or six planes over a 32-colour palette with no
            // viewport modes at all, as the oldest writers left it
            mode = .extraHalfBrite
        } else if (1 ... 8).contains(planes) {
            mode = .indexed
        } else if planes == 24 || planes == 32 {
            mode = .trueColor
        } else if form.chunk("DCOL") != nil {
            throw IFFError.unreadable("Direct-colour pictures (DCOL) are not read yet.")
        } else {
            throw IFFError.unreadable("A picture with \(planes) planes.")
        }
        if palette.isEmpty, mode != .trueColor {
            problems.append("No palette (CMAP): shown in greys.")
        }

        // The body: rows of planes, each plane a whole number of 16-bit words, then
        // the mask plane when there is one. A PBM row is one byte a pixel: compressed,
        // exactly as wide as the picture (netpbm and FFmpeg agree; a pad byte inside
        // the row's last run is dropped with the run's overflow), uncompressed, padded
        // to an even length (FFmpeg; netpbm reads no padding, and Deluxe Paint wrote
        // compressed pictures only).
        let hasMaskPlane = masking == 1 && !chunky
        let rowBytes = chunky ? (compression == .byteRun1 ? width : width + (width & 1)) : (width + 15) / 16 * 2
        let planesPerRow = chunky ? 1 : planes + (hasMaskPlane ? 1 : 0)
        let expected = rowBytes * planesPerRow * height
        guard let packed = form.chunk("BODY") else { throw IFFError.unreadable("No picture data (BODY).") }
        let body: [UInt8]
        let short: Bool
        switch compression {
        case .none:
            var raw = [UInt8](packed.prefix(expected))
            short = raw.count < expected
            if short { raw += repeatElement(0, count: expected - raw.count) }
            body = raw
        case .byteRun1 where chunky:
            (body, short) = Self.unpackByteRun1Rows([UInt8](packed), rowLength: rowBytes, rows: height)
        case .byteRun1:
            (body, short) = Self.unpackByteRun1([UInt8](packed), count: expected)
        }
        if short || form.truncated { problems.append("The picture data ends early: the rest is black.") }

        // Index or packed value of every pixel, then its colour.
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        var transparent = false
        var values = [UInt32](repeating: 0, count: width)
        var outOfPalette = false
        let grey = palette.isEmpty && mode != .trueColor
        let greyMax = UInt32((1 << min(planes, 8)) - 1)
        for y in 0 ..< height {
            let rowStart = y * rowBytes * planesPerRow
            if chunky {
                for x in 0 ..< width { values[x] = UInt32(body[rowStart + x]) }
            } else {
                for x in 0 ..< width { values[x] = 0 }
                for plane in 0 ..< planes {
                    let base = rowStart + plane * rowBytes
                    let bit = UInt32(1) << UInt32(plane)
                    for x in 0 ..< width where body[base + x >> 3] & (0x80 >> UInt8(x & 7)) != 0 {
                        values[x] |= bit
                    }
                }
            }
            var hold = palette.first ?? Color(0, 0, 0) // HAM starts each line from colour 0
            for x in 0 ..< width {
                let value = values[x]
                var color: Color
                var alpha: UInt8 = 255
                switch mode {
                case .indexed, .chunky, .extraHalfBrite:
                    if grey {
                        let level = UInt8(min(value, greyMax) * 255 / max(greyMax, 1))
                        color = Color(level, level, level)
                    } else if mode == .extraHalfBrite && value >= 32 {
                        let base = Self.entry(palette, Int(value) - 32, &outOfPalette)
                        color = Color(base.r >> 1, base.g >> 1, base.b >> 1)
                    } else {
                        color = Self.entry(palette, Int(value), &outOfPalette)
                    }
                    if masking == 2 && Int(value) == transparentIndex { alpha = 0 }
                case .ham(let hamPlanes):
                    let dataBits = UInt32(hamPlanes - 2)
                    let data = value & ((1 << dataBits) - 1)
                    // The new component takes the data bits as its top bits and keeps
                    // the held colour's bits below them, as AGA does (and netpbm)
                    let shift = 8 - dataBits
                    let low = UInt8((1 << shift) - 1)
                    func modify(_ old: UInt8) -> UInt8 { UInt8(data << shift) | (old & low) }
                    switch value >> dataBits {
                    case 0:
                        if grey {
                            let level = UInt8(data * 255 / ((1 << dataBits) - 1))
                            hold = Color(level, level, level)
                        } else {
                            hold = Self.entry(palette, Int(data), &outOfPalette)
                        }
                    case 1: hold = Color(hold.r, hold.g, modify(hold.b))
                    case 2: hold = Color(modify(hold.r), hold.g, hold.b)
                    default: hold = Color(hold.r, modify(hold.g), hold.b)
                    }
                    color = hold
                case .trueColor:
                    color = Color(UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value >> 16 & 0xFF))
                }
                if hasMaskPlane {
                    let maskBase = rowStart + planes * rowBytes
                    if body[maskBase + x >> 3] & (0x80 >> UInt8(x & 7)) == 0 { alpha = 0 }
                }
                let o = (y * width + x) * 4
                rgba[o] = color.r
                rgba[o + 1] = color.g
                rgba[o + 2] = color.b
                rgba[o + 3] = alpha
                if alpha == 0 { transparent = true }
            }
        }
        if planes == 32 && mode == .trueColor {
            // the alpha byte lives in planes 24 to 31, past what `values` holds
            problems.append("The alpha planes of a 32-bit picture are ignored.")
        }
        if outOfPalette { problems.append("Some pixels use colours past the palette: they are black.") }

        self.width = width
        self.height = height
        self.planes = planes
        self.mode = mode
        self.compression = compression
        self.palette = palette
        self.hires = modes & 0x8000 != 0
        self.superHires = modes & 0x0020 != 0
        self.interlaced = modes & 0x0004 != 0
        self.pixelAspect = Self.aspect(header: header, camg: camg)
        self.hasTransparency = transparent
        self.cycles = mode == .indexed || mode == .chunky || mode == .extraHalfBrite
            ? form.all("CRNG").compactMap { Self.cycle($0, paletteCount: palette.count) } : []
        self.pixels = rgba
        self.problems = problems
    }

    /// The size the picture is shown at, in pixels, with its pixel aspect applied:
    /// a 640 × 256 hires picture is shown 640 × 512.
    public var displaySize: (width: Int, height: Int) {
        pixelAspect < 1
            ? (width, Int((Double(height) / pixelAspect).rounded()))
            : (Int((Double(width) * pixelAspect).rounded()), height)
    }

    /// How many colours the picture can show: what its mode allows, not how many
    /// it uses.
    public var colorCount: Int {
        switch mode {
        case .indexed: palette.isEmpty ? 1 << planes : min(palette.count, 1 << planes)
        case .chunky: palette.isEmpty ? 256 : min(palette.count, 256)
        case .extraHalfBrite: 64
        case .ham(let planes): planes == 6 ? 4096 : 1 << 18
        case .trueColor: 1 << 24
        }
    }

    // MARK: Pieces

    /// `CMAP`: RGB triples. Writers of the OCS era stored 4-bit components in the
    /// high nibble (0xF0 for full red); when every component has an empty low
    /// nibble the high one is repeated, so white is 0xFF and not 0xF0.
    static func palette(_ chunk: Data?) -> [Color] {
        guard let chunk else { return [] }
        let bytes = [UInt8](chunk.prefix(256 * 3))
        let count = bytes.count / 3
        let fourBit = count > 0 && bytes.prefix(count * 3).allSatisfy { $0 & 0x0F == 0 }
            && bytes.prefix(count * 3).contains { $0 != 0 }
        let widen: (UInt8) -> UInt8 = fourBit ? { $0 | $0 >> 4 } : { $0 }
        return (0 ..< count).map { Color(widen(bytes[$0 * 3]), widen(bytes[$0 * 3 + 1]), widen(bytes[$0 * 3 + 2])) }
    }

    static func entry(_ palette: [Color], _ index: Int, _ outOfPalette: inout Bool) -> Color {
        if index < palette.count { return palette[index] }
        outOfPalette = true
        return Color(0, 0, 0)
    }

    /// ByteRun1, the IFF run-length code: a signed count byte n, then n + 1 bytes to
    /// copy (n ≥ 0) or one byte to repeat 1 - n times (n < 0; -128 is nothing). Runs
    /// may cross rows, as many writers let them. Returns `count` bytes, padded with
    /// zeros when the input ends first, and whether it did.
    static func unpackByteRun1(_ source: [UInt8], count: Int) -> ([UInt8], Bool) {
        var out = [UInt8]()
        out.reserveCapacity(count)
        var i = 0
        while out.count < count && i < source.count {
            let n = Int(Int8(bitPattern: source[i]))
            i += 1
            if n >= 0 {
                let take = min(n + 1, source.count - i, count - out.count)
                out += source[i ..< i + take]
                i += n + 1
            } else if n != -128, i < source.count {
                out += repeatElement(source[i], count: min(1 - n, count - out.count))
                i += 1
            }
        }
        let short = out.count < count
        if short { out += repeatElement(0, count: count - out.count) }
        return (out, short)
    }

    /// ByteRun1 one row at a time, each row compressed on its own: a run longer than
    /// what is left of the row fills it and its overflow is skipped, so a pad byte
    /// compressed into the row's last run does not shift the next row.
    static func unpackByteRun1Rows(_ source: [UInt8], rowLength: Int, rows: Int) -> ([UInt8], Bool) {
        var out = [UInt8]()
        out.reserveCapacity(rowLength * rows)
        var i = 0
        var ranOut = false
        for _ in 0 ..< rows {
            var filled = 0
            while filled < rowLength && i < source.count {
                let n = Int(Int8(bitPattern: source[i]))
                i += 1
                if n >= 0 {
                    let take = min(n + 1, source.count - i, rowLength - filled)
                    out += source[i ..< i + take]
                    filled += take
                    i += n + 1
                } else if n != -128, i < source.count {
                    let take = min(1 - n, rowLength - filled)
                    out += repeatElement(source[i], count: take)
                    filled += take
                    i += 1
                }
            }
            if filled < rowLength {
                ranOut = true
                out += repeatElement(0, count: rowLength - filled)
            }
        }
        return (out, ranOut)
    }

    /// The pixel aspect: from `CAMG` when there is one (the screen mode is what the
    /// painter saw), else from the header's `xAspect:yAspect`, snapped to 1:4 … 4:1
    /// within 20 %: 10:11 is a square pixel to anyone looking.
    static func aspect(header: [UInt8], camg: UInt32?) -> Double {
        var ratio = 1.0
        if let camg {
            if camg & 0x8000 != 0 { ratio /= 2 }
            if camg & 0x0020 != 0 { ratio /= 4 }
            if camg & 0x0004 != 0 { ratio *= 2 }
        } else if header[14] > 0, header[15] > 0 {
            ratio = Double(header[14]) / Double(header[15])
        }
        guard (0.2 ... 5).contains(ratio) else { return 1 }
        for step in [0.25, 0.5, 1, 2, 4] where abs(ratio / step - 1) <= 0.2 { return step }
        return ratio
    }

    /// One `CRNG`: rate (16384 = 60 steps a second), flags (bit 0 active, bit 1
    /// reverse), the first and last palette entries. Inactive or empty ranges are none.
    static func cycle(_ chunk: Data, paletteCount: Int) -> ColorCycle? {
        let bytes = [UInt8](chunk)
        guard bytes.count >= 8 else { return nil }
        let rate = Int(be16(bytes, 2)), flags = be16(bytes, 4)
        let low = Int(bytes[6]), high = Int(bytes[7])
        guard flags & 1 != 0, rate > 0, low < high, high < paletteCount else { return nil }
        return ColorCycle(low: low, high: high, stepsPerSecond: Double(rate) / 16384 * 60, reverse: flags & 2 != 0)
    }
}
