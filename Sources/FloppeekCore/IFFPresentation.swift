import Foundation

/// What the picture and sound previews say, worked out here so the tests read exactly
/// what the views draw. Numbers group thousands with a comma whatever the Mac's
/// locale, and colour is spelled so: the previews speak the machine's English.
func grouped(_ number: Int) -> String {
    let digits = String(number.magnitude)
    var out = ""
    for (index, digit) in digits.enumerated() {
        if index > 0, (digits.count - index) % 3 == 0 { out += "," }
        out.append(digit)
    }
    return number < 0 ? "-" + out : out
}

// MARK: Pictures

extension ILBMPicture {
    /// The screen mode in a word, from `CAMG`: nil without one, and for 24-bit.
    public var modeWord: String? {
        guard hasScreenMode, mode != .trueColor else { return nil }
        let base = superHires ? "super-hires" : hires ? "hires" : "lores"
        return interlaced ? base + " laced" : base
    }

    /// The panel's first row: `320 × 256 · HAM6 · 4,096 colours · lores`.
    public var summary: String {
        let colours: String
        switch mode {
        case .indexed, .chunky: colours = "\(grouped(colorCount)) colours"
        case .extraHalfBrite: colours = "EHB · 64 colours"
        case .ham(let planes): colours = "HAM\(planes) · \(grouped(colorCount)) colours"
        case .trueColor: colours = "\(planes)-bit · \(grouped(colorCount)) colours"
        }
        return ["\(width) × \(height)", colours, modeWord].compactMap { $0 }.joined(separator: " · ")
    }

    /// The panel's second row: `ByteRun1 · 4 bitplanes · pixels 1:2`. The view adds
    /// ` · reduced to fit` when it has to.
    public var details: String {
        var parts = [compression == .byteRun1 ? "ByteRun1" : "uncompressed"]
        parts.append(mode == .chunky ? "8-bit chunky (PBM)" : planes == 1 ? "1 bitplane" : "\(planes) bitplanes")
        if let ratio = pixelRatio { parts.append("pixels \(ratio)") }
        return parts.joined(separator: " · ")
    }

    /// A stored pixel's width to its height when it is not square: `1:2` for hires.
    public var pixelRatio: String? {
        let ratio = units.x / units.y
        if ratio == 1 { return nil }
        return ratio < 1 ? "1:\(Int((1 / ratio).rounded()))" : "\(Int(ratio.rounded())):1"
    }

    /// A third row when the body ended early.
    public var damage: String? {
        rowsRead < height ? "Damaged: \(grouped(rowsRead)) of \(grouped(height)) rows could be read" : nil
    }

    /// The colours the palette block and the thumbnail's strip show: the palette as
    /// stored; EHB with its 32 half-bright twins; HAM its base colours only; 24-bit none.
    public var swatches: [Color] {
        switch mode {
        case .indexed, .chunky: return Array(palette.prefix(256))
        case .extraHalfBrite:
            let base = Array(palette.prefix(32))
            return base + base.map { Color($0.r >> 1, $0.g >> 1, $0.b >> 1) }
        case .ham(let planes): return Array(palette.prefix(1 << (planes - 2)))
        case .trueColor: return []
        }
    }

    /// The display's border, as the machine showed it: colour 0, or nil (24-bit, or no
    /// palette) for Workbench black.
    public var borderColor: Color? { mode == .trueColor ? nil : palette.first }
}

extension ILBMPicture.Color {
    /// `#1A2B3C`, and `$FEA` when the colour is an exact 12-bit one, for the swatch
    /// under the pointer.
    public var hexLabel: String {
        let full = String(format: "#%02X%02X%02X", r, g, b)
        let twelveBit = [r, g, b].allSatisfy { $0 >> 4 == $0 & 0x0F }
        return twelveBit ? String(format: "$%X%X%X · ", r >> 4, g >> 4, b >> 4) + full : full
    }
}

// MARK: Sounds

extension SVXSound {
    /// `22,050 Hz · mono · 1.83 s · loops`
    public var summary: String {
        [
            "\(grouped(rate)) Hz", channels.count == 2 ? "stereo" : "mono",
            String(format: "%.2f s", duration), loops ? "loops" : "no loop",
        ].joined(separator: " · ")
    }

    /// `40,400 samples · one-shot 12,000 · repeat 28,400 · uncompressed · 3 octaves`;
    /// a stereo sound's counts are per channel.
    public var details: String {
        var parts = ["\(grouped(sampleCount)) samples"]
        if loops { parts += ["one-shot \(grouped(oneShot))", "repeat \(grouped(repeatCount))"] }
        parts.append(compression == .fibonacciDelta ? "Fibonacci delta" : "uncompressed")
        if octaves > 1 { parts.append("\(octaves) octaves") }
        return parts.joined(separator: " · ")
    }

    public var damage: String? {
        promisedSamples > sampleCount
            ? "Damaged: \(grouped(sampleCount)) of \(grouped(promisedSamples)) samples could be read" : nil
    }

    /// The thumbnail's label: `1.83 s`, whole seconds from 100.
    public var durationLabel: String {
        duration < 100 ? String(format: "%.2f s", duration) : "\(Int(duration.rounded())) s"
    }

    /// What VoiceOver says the waveform is.
    public var waveformDescription: String {
        var text = String(format: "Waveform, %.2f seconds", duration)
        if loops { text += String(format: ", repeat part from %.2f seconds", Double(oneShot) / Double(rate)) }
        return text
    }

    /// The strings under the controls, a row each, wrapped to `columns` characters:
    /// the label (orange) padded to 11, then the value (white), continued under the
    /// value column; a note takes three rows at most, the others one.
    public func stringRows(columns: Int) -> [(label: String, value: String)] {
        let entries: [(String, String?, Int)] = [
            ("Author", author, 1), ("Copyright", copyright, 1),
            ("Note", annotations.isEmpty ? nil : annotations.joined(separator: " "), 3),
        ]
        let labelWidth = 11
        let width = max(8, columns - labelWidth)
        var rows: [(String, String)] = []
        for (label, value, maxRows) in entries {
            guard let value else { continue }
            let lines = Self.wrap(value, width: width).prefix(maxRows)
            for (index, line) in lines.enumerated() {
                let tag = index == 0 ? label.padding(toLength: labelWidth, withPad: " ", startingAt: 0)
                    : String(repeating: " ", count: labelWidth)
                rows.append((tag, line))
            }
        }
        return rows
    }

    /// Words to lines of at most `width` characters; a word longer than a line is cut.
    static func wrap(_ text: String, width: Int) -> [String] {
        var lines: [String] = []
        var line = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: true) {
            var word = Substring(word)
            while word.count > width {
                if !line.isEmpty { lines.append(line); line = "" }
                lines.append(String(word.prefix(width)))
                word = word.dropFirst(width)
            }
            if line.isEmpty {
                line = String(word)
            } else if line.count + 1 + word.count <= width {
                line += " " + word
            } else {
                lines.append(line)
                line = String(word)
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }
}

// MARK: Files that cannot be shown

/// A picture or a sound that cannot be shown, described for the Guru alert over its
/// chunk listing: the number in the alert is real (the FORM type's four bytes, then
/// the offset of the chunk where reading stopped, or the file's length when a chunk
/// is missing), and worth asking for in a bug report.
public struct IFFDiagnosis: Sendable {
    public let fileName: String
    public let formType: String
    public let fault: IFFFault
    /// `Guru Meditation #494C424D.0000002C`
    public let guru: String
    /// `IFF ILBM · 41,242 bytes`
    public let summary: String
    /// What the header says, when it could be read.
    public let header: String?
    /// The chunk listing, the faulty row and its comment highlighted.
    public let lines: [ListingLine]

    public init(form: IFFForm, fault: IFFFault, fileName: String) {
        self.fileName = fileName
        formType = form.type
        self.fault = fault
        let faulty = fault.chunk.flatMap { id in form.chunks.firstIndex { $0.id == id } }
        let offset = faulty.map { form.chunks[$0].offset } ?? (fault.comment == nil ? 0 : form.fileLength)
        let typeHex = form.type.utf8.map { String(format: "%02X", $0) }.joined()
        guru = String(format: "Guru Meditation #%@.%08X", typeHex, offset)
        summary = "IFF \(form.type.trimmingCharacters(in: .whitespaces)) · \(grouped(form.fileLength)) bytes"
        header = Self.header(form)

        var lines: [ListingLine] = []
        func add(_ text: String, _ highlighted: Bool = false) {
            lines.append(ListingLine(id: lines.count, text: text, highlighted: highlighted))
        }
        add("FORM \(form.type)", fault.chunk == nil && fault.comment != nil)
        if fault.chunk == nil, let comment = fault.comment { add(": \(comment)", true) }
        for (index, chunk) in form.chunks.enumerated() {
            let length = String(chunk.declaredLength)
            let pad = String(repeating: " ", count: max(0, 8 - length.count))
            add("  " + chunk.id.padding(toLength: 12, withPad: " ", startingAt: 0) + pad + length, index == faulty)
            if index == faulty, let comment = fault.comment { add("  : \(comment)", true) }
        }
        add("")
        add("\(form.chunks.count) chunks - \(grouped(form.fileLength)) bytes", true)
        self.lines = lines
    }

    /// `320 × 256 · 5 bitplanes · compression 1`, `8,363 Hz · 418 samples · compression 0`.
    static func header(_ form: IFFForm) -> String? {
        if form.type == "ILBM" || form.type == "PBM ", let data = form.chunk("BMHD"), data.count >= 20 {
            let b = [UInt8](data)
            return "\(be16(b, 0)) × \(be16(b, 2)) · \(b[8]) bitplanes · compression \(b[10])"
        }
        if form.type == "8SVX", let data = form.chunk("VHDR"), data.count >= 20 {
            let b = [UInt8](data)
            let samples = Int(be32(b, 0)) + Int(be32(b, 4))
            return "\(grouped(Int(be16(b, 12)))) Hz · \(grouped(samples)) samples · compression \(b[15])"
        }
        return nil
    }
}
