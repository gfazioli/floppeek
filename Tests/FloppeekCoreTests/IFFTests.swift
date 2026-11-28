import Foundation
import Testing
@testable import FloppeekCore

/// The pictures are written by netpbm's ppmtoilbm and decoded by its ilbmtoppm into
/// the reference beside each (`<name>.ppm`); the sounds are written by SoX and
/// decoded by it into `<name>.raw` (scripts/make-iff-fixtures.sh). The readers are
/// held to those decodings pixel by pixel and sample by sample.
struct IFFTests {
    static func fixture(_ name: String, _ ext: String, _ folder: String = "iff") throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/\(folder)"))
    }

    static func picture(_ name: String) throws -> ILBMPicture {
        try ILBMPicture(data: Data(contentsOf: fixture(name, "iff")))
    }

    /// A binary PPM (`P6`) or PBM (`P4`): its size and its samples, RGB bytes scaled
    /// to 0…255, or one byte per pixel (1 = black) for a bitmap.
    static func netpbm(_ url: URL) throws -> (width: Int, height: Int, samples: [UInt8]) {
        let data = [UInt8](try Data(contentsOf: url))
        var fields: [String] = [], i = 0
        let wanted = data.starts(with: Array("P4".utf8)) ? 3 : 4
        while fields.count < wanted {
            while data[i] == 0x20 || data[i] == 0x0A || data[i] == 0x0D || data[i] == 0x09 { i += 1 }
            let start = i
            while !(data[i] == 0x20 || data[i] == 0x0A || data[i] == 0x0D || data[i] == 0x09) { i += 1 }
            fields.append(String(decoding: data[start ..< i], as: UTF8.self))
        }
        i += 1
        let width = Int(fields[1])!, height = Int(fields[2])!
        if fields[0] == "P4" {
            let rowBytes = (width + 7) / 8
            var bits: [UInt8] = []
            for y in 0 ..< height {
                for x in 0 ..< width { bits.append(data[i + y * rowBytes + x / 8] >> UInt8(7 - x % 8) & 1) }
            }
            return (width, height, bits)
        }
        let maxval = Int(fields[3])!
        #expect(maxval == 255, "every reference so far is 8-bit; scale here if one is not")
        return (width, height, Array(data[i ..< i + width * height * 3]))
    }

    /// The picture's RGB bytes, alpha dropped, for comparing with a PPM.
    static func rgb(_ picture: ILBMPicture) -> [UInt8] {
        stride(from: 0, to: picture.pixels.count, by: 4).flatMap { picture.pixels[$0 ..< $0 + 3] }
    }

    static func expectMatches(_ name: String, reference: String? = nil) throws {
        let picture = try picture(name)
        let ppm = try netpbm(fixture(reference ?? name, "ppm"))
        #expect(picture.width == ppm.width && picture.height == ppm.height)
        let ours = rgb(picture)
        let differing = zip(ours, ppm.samples).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        #expect(differing.isEmpty, "\(name): \(differing.count) bytes differ from ilbmtoppm, first at pixel \(differing.first.map { $0 / 3 } ?? 0)")
        #expect(picture.rowsRead == picture.height && picture.damage == nil, "\(name)")
    }

    // MARK: Pictures against ilbmtoppm

    @Test(arguments: ["ilbm-1plane", "ilbm-4plane-raw", "ilbm-4plane", "ilbm-5plane", "ilbm-8plane",
                      "ilbm-ham6", "ilbm-ham8", "ilbm-24bit", "ilbm-ehb", "ilbm-mask", "ilbm-transparent", "pbm-8bit"])
    func decodesAsIlbmtoppmDoes(_ name: String) throws {
        try Self.expectMatches(name)
    }

    @Test func sixPlanesOverThirtyTwoColoursWithoutFlagsAreExtraHalfBrite() throws {
        try Self.expectMatches("ilbm-ehb-nocamg", reference: "ilbm-ehb")
        #expect(try Self.picture("ilbm-ehb-nocamg").mode == .extraHalfBrite)
    }

    @Test func aPadByteInsidePBMRowRunsIsDropped() throws {
        try Self.expectMatches("pbm-8bit-padded", reference: "pbm-8bit")
    }

    @Test func modesAndColourCounts() throws {
        let expected: [(String, ILBMPicture.Mode, Int, ILBMPicture.Compression)] = [
            ("ilbm-1plane", .indexed, 2, .byteRun1),
            ("ilbm-4plane-raw", .indexed, 16, .none),
            ("ilbm-8plane", .indexed, 251, .byteRun1),
            ("ilbm-ehb", .extraHalfBrite, 64, .none),
            ("ilbm-ham6", .ham(planes: 6), 4096, .byteRun1),
            ("ilbm-ham8", .ham(planes: 8), 262_144, .byteRun1),
            ("ilbm-24bit", .trueColor, 16_777_216, .byteRun1),
            ("pbm-8bit", .chunky, 251, .byteRun1),
        ]
        for (name, mode, colours, compression) in expected {
            let picture = try Self.picture(name)
            #expect(picture.mode == mode, "\(name)")
            #expect(picture.colorCount == colours, "\(name): \(picture.colorCount)")
            #expect(picture.compression == compression, "\(name)")
            #expect(picture.width == 37 && picture.height == 23)
        }
    }

    @Test func aMaskPlaneMakesTransparentWhatIlbmtoppmsMaskLeavesOut() throws {
        let picture = try Self.picture("ilbm-mask")
        let mask = try Self.netpbm(Self.fixture("ilbm-mask.mask", "pbm"))
        // ilbmtoppm writes the mask black (1) where the picture is opaque
        let alpha = stride(from: 3, to: picture.pixels.count, by: 4).map { picture.pixels[$0] }
        #expect(alpha == mask.samples.map { $0 == 1 ? 255 : 0 })
        #expect(picture.hasTransparency)
        #expect(alpha.contains(255) && alpha.contains(0))
    }

    @Test func aTransparentColourIsTransparentEverywhereItIsUsed() throws {
        let picture = try Self.picture("ilbm-transparent")
        let black = (0 ..< picture.width * picture.height).filter {
            picture.pixels[$0 * 4] == 0 && picture.pixels[$0 * 4 + 1] == 0 && picture.pixels[$0 * 4 + 2] == 0
        }
        // ppmtoilbm added black as entry 16, used nowhere in the picture: the flag
        // is read, and nothing is transparent
        #expect(picture.palette.count == 17 && picture.palette[16] == .init(0, 0, 0))
        #expect(black.isEmpty == !picture.hasTransparency)
    }

    // MARK: Pictures built here: metadata and damage

    /// A FORM from chunks, as the IFF specification lays it out.
    static func form(_ type: String, _ chunks: [(String, [UInt8])]) -> Data {
        var body = Array(type.utf8)
        for (id, data) in chunks {
            body += Array(id.utf8) + be32Bytes(UInt32(data.count)) + data + (data.count & 1 == 1 ? [0] : [])
        }
        return Data(Array("FORM".utf8) + be32Bytes(UInt32(body.count)) + body)
    }

    static func be32Bytes(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }

    static func bmhd(width: Int, height: Int, planes: Int, masking: UInt8 = 0, compression: UInt8 = 0,
                     aspect: (UInt8, UInt8) = (1, 1)) -> [UInt8] {
        [UInt8(width >> 8), UInt8(width & 0xFF), UInt8(height >> 8), UInt8(height & 0xFF), 0, 0, 0, 0,
         UInt8(planes), masking, compression, 0, 0, 0, aspect.0, aspect.1, 0, 0, 0, 0]
    }

    @Test func screenUnitsComeFromTheScreenMode() throws {
        func units(camg: UInt32?, bmhd aspect: (UInt8, UInt8) = (1, 1)) throws -> ILBMPicture {
            var chunks: [(String, [UInt8])] = [("BMHD", Self.bmhd(width: 16, height: 8, planes: 1, aspect: aspect))]
            if let camg { chunks.append(("CAMG", Self.be32Bytes(camg))) }
            chunks += [("CMAP", [0, 0, 0, 255, 255, 255]), ("BODY", [UInt8](repeating: 0, count: 16))]
            return try ILBMPicture(data: Self.form("ILBM", chunks))
        }
        let cases: [(UInt32?, (UInt8, UInt8), Double, Double, String?, String?)] = [
            (0, (1, 1), 2, 2, "lores", nil),
            (0x0004, (1, 1), 2, 1, "lores laced", "2:1"),
            (0x8000, (1, 1), 1, 2, "hires", "1:2"),
            (0x8004, (1, 1), 1, 1, "hires laced", nil),
            (0x0020, (1, 1), 0.5, 2, "super-hires", "1:4"),
            (0x0024, (1, 1), 0.5, 1, "super-hires laced", "1:2"),
            (nil, (10, 11), 1, 1, nil, nil),
            (nil, (20, 44), 1, 2, nil, "1:2"),
            (nil, (44, 20), 2, 1, nil, "2:1"),
            (nil, (0, 0), 1, 1, nil, nil),
        ]
        for (camg, aspect, x, y, word, ratio) in cases {
            let picture = try units(camg: camg, bmhd: aspect)
            #expect(picture.units.x == x && picture.units.y == y, "\(String(describing: camg)) \(aspect)")
            #expect(picture.modeWord == word && picture.pixelRatio == ratio)
        }
        #expect(try units(camg: 0x8000).unitSize == (16, 16))
    }

    @Test func fourBitPalettesAreWidened() {
        #expect(ILBMPicture.palette(Data([0xF0, 0x80, 0x00])) == [.init(0xFF, 0x88, 0x00)])
        #expect(ILBMPicture.palette(Data([0xF0, 0x81, 0x00])) == [.init(0xF0, 0x81, 0x00)])
        #expect(ILBMPicture.palette(Data([0, 0, 0])) == [.init(0, 0, 0)])
    }

    @Test func byteRun1() {
        // 0xFE (-2): the next byte three times; 0x01: two literals; 0x80: nothing; 0x00: one
        let (out, decoded) = ILBMPicture.unpackByteRun1([0xFE, 0xAA, 0x01, 0x01, 0x02, 0x80, 0x00, 0x09], rowLength: 6, rows: 1)
        #expect(out == [0xAA, 0xAA, 0xAA, 0x01, 0x02, 0x09] && decoded == 6)
        let (cut, some) = ILBMPicture.unpackByteRun1([0x03, 0x01], rowLength: 4, rows: 1)
        #expect(cut == [0x01, 0, 0, 0] && some == 1)
        // rows: the second is cut short, so three bytes decoded and the rest is zeros
        let (rows, whole) = ILBMPicture.unpackByteRun1([0x01, 7, 8, 0x01, 9], rowLength: 2, rows: 3)
        #expect(rows == [7, 8, 9, 0, 0, 0] && whole == 3)
        // a run longer than its row: the overflow (a pad byte) is dropped, the next row unshifted
        let (padded, _) = ILBMPicture.unpackByteRun1([0x02, 1, 2, 0, 0x01, 3, 4], rowLength: 2, rows: 2)
        #expect(padded == [1, 2, 3, 4])
    }

    @Test func colourCyclesAreReadWhenActive() throws {
        let crng: (UInt16, UInt16, UInt8, UInt8) -> [UInt8] = { rate, flags, low, high in
            [0, 0, UInt8(rate >> 8), UInt8(rate & 0xFF), UInt8(flags >> 8), UInt8(flags & 0xFF), low, high]
        }
        let data = Self.form("ILBM", [
            ("BMHD", Self.bmhd(width: 16, height: 1, planes: 2)),
            ("CMAP", [UInt8](repeating: 0x80, count: 12)),
            ("CRNG", crng(16384, 1, 1, 3)), ("CRNG", crng(8192, 3, 0, 2)),
            ("CRNG", crng(16384, 0, 1, 3)), ("CRNG", crng(16384, 1, 2, 9)),
            ("BODY", [UInt8](repeating: 0, count: 4)),
        ])
        let picture = try ILBMPicture(data: data)
        #expect(picture.cycles == [.init(low: 1, high: 3, stepsPerSecond: 60, reverse: false),
                                   .init(low: 0, high: 2, stepsPerSecond: 30, reverse: true)])
    }

    @Test func aBodyThatEndsEarlyStillShowsWhatItHas() throws {
        var bytes = [UInt8](try Data(contentsOf: Self.fixture("ilbm-4plane-raw", "iff")))
        bytes.removeLast(300)
        let picture = try ILBMPicture(data: Data(bytes))
        #expect(picture.rowsRead == 10 && picture.damage == "Damaged: 10 of 23 rows could be read", "252 bytes left, 24 a row")
        let reference = try Self.netpbm(Self.fixture("ilbm-4plane-raw", "ppm"))
        #expect(Array(Self.rgb(picture).prefix(37 * 3 * 5)) == Array(reference.samples.prefix(37 * 3 * 5)), "the first rows are intact")
    }

    @Test func headersThatCannotBeShownSaySo() {
        func error(_ chunks: [(String, [UInt8])], type: String = "ILBM") -> IFFError? {
            do { _ = try ILBMPicture(data: Self.form(type, chunks)); return nil } catch { return error as? IFFError }
        }
        let body: (String, [UInt8]) = ("BODY", [0, 0])
        #expect(error([("BMHD", Self.bmhd(width: 0, height: 8, planes: 1)), body]) != nil)
        #expect(error([("BMHD", Self.bmhd(width: 65535, height: 65535, planes: 1)), body]) != nil)
        #expect(error([("BMHD", Self.bmhd(width: 8, height: 8, planes: 1, compression: 2)), body]) != nil)
        #expect(error([("BMHD", Self.bmhd(width: 8, height: 8, planes: 12)), body]) != nil)
        #expect(error([("BMHD", [0, 8])]) != nil)
        #expect(error([("BMHD", Self.bmhd(width: 8, height: 8, planes: 1))]) != nil)
        #expect(error([body], type: "8SVX") == .unsupportedType("8SVX"))
        #expect(throws: IFFError.notIFF) { try IFFForm(data: Data("not an iff file".utf8)) }
    }

    // MARK: Sounds against SoX

    static func sound(_ name: String) throws -> SVXSound {
        try SVXSound(data: Data(contentsOf: fixture(name, "8svx", "8svx")))
    }

    static func raw(_ name: String) throws -> [Int8] {
        try [UInt8](Data(contentsOf: fixture(name, "raw", "8svx"))).map { Int8(bitPattern: $0) }
    }

    @Test func monoSamplesAreSoxs() throws {
        let sound = try Self.sound("mono")
        #expect(sound.rate == 8363 && sound.channels.count == 1)
        #expect(sound.channels[0] == (try Self.raw("mono")))
        #expect(sound.oneShot == 418 && sound.repeatCount == 0 && !sound.loops)
        #expect(sound.volume == 1 && sound.compression == .none && sound.octaves == 1)
        #expect(abs(sound.duration - 0.05) < 0.001)
        #expect(sound.damage == nil)
    }

    @Test func stereoIsLeftThenRight() throws {
        let sound = try Self.sound("stereo")
        let interleaved = try Self.raw("stereo")
        #expect(sound.channels.count == 2)
        #expect(sound.channels[0] == stride(from: 0, to: interleaved.count, by: 2).map { interleaved[$0] })
        #expect(sound.channels[1] == stride(from: 1, to: interleaved.count, by: 2).map { interleaved[$0] })
        #expect(sound.sampleCount == 320)
    }

    static func vhdr(oneShot: UInt32, repeat: UInt32, rate: UInt16, octaves: UInt8 = 1, compression: UInt8 = 0,
                     volume: UInt32 = 0x10000) -> [UInt8] {
        be32Bytes(oneShot) + be32Bytes(`repeat`) + be32Bytes(0) + [UInt8(rate >> 8), UInt8(rate & 0xFF), octaves, compression]
            + be32Bytes(volume)
    }

    @Test func aRepeatPartLoopsAndOnlyTheFirstOctaveIsRead() throws {
        let body = (0 ..< 30).map { UInt8($0) }
        let sound = try SVXSound(data: Self.form("8SVX", [
            ("VHDR", Self.vhdr(oneShot: 4, repeat: 6, rate: 10000, octaves: 2, volume: 0x8000)),
            ("BODY", body),
        ]))
        #expect(sound.oneShot == 4 && sound.repeatCount == 6 && sound.loops)
        #expect(sound.channels == [(0 ..< 10).map { Int8($0) }], "octave two (20 samples) is left out")
        #expect(sound.octaves == 2 && sound.volume == 0.5)
    }

    @Test func aCutStereoBodyKeepsItsChannelsApart() throws {
        // BODY declares four samples a channel; the file ends two bytes early
        var data = [UInt8](IFFTests.form("8SVX", [
            ("VHDR", Self.vhdr(oneShot: 4, repeat: 0, rate: 8000)), ("CHAN", Self.be32Bytes(6)),
            ("BODY", [1, 2, 3, 4, 10, 20, 30, 40]),
        ]))
        data.removeLast(2)
        let sound = try SVXSound(data: Data(data))
        #expect(sound.channels == [[1, 2], [10, 20]], "two whole frames, left still left")
        #expect(sound.damage == "Damaged: 2 of 4 samples could be read")
    }

    @Test func thirtyTwoPlanesCarryAlpha() throws {
        // one pixel; planes 0-7 red 0x11, 8-15 green 0x22, 16-23 blue 0x33, 24-31 alpha 0x80
        let value: UInt32 = 0x8033_2211
        let body = (0 ..< 32).flatMap { plane -> [UInt8] in [(value >> UInt32(plane)) & 1 == 1 ? 0x80 : 0, 0] }
        let picture = try ILBMPicture(data: IFFTests.form("ILBM", [
            ("BMHD", IFFTests.bmhd(width: 1, height: 1, planes: 32)), ("BODY", body),
        ]))
        #expect(picture.pixels == [0x11, 0x22, 0x33, 0x80] && picture.mode == .trueColor)
    }

    @Test func aHeaderPromisingMoreThanTheBodyIsCutToTheBody() throws {
        let sound = try SVXSound(data: Self.form("8SVX", [
            ("VHDR", Self.vhdr(oneShot: 100, repeat: 100, rate: 8000)), ("BODY", [1, 2, 3]),
        ]))
        #expect(sound.channels == [[1, 2, 3]] && sound.oneShot == 3 && sound.repeatCount == 0)
        #expect(sound.damage != nil)
    }

    @Test func fibonacciDelta() throws {
        // pad, start 10; 0x8F: +0, +21; 0x07: -34, -1
        #expect(SVXSound.unpackFibonacci([0x00, 10, 0x8F, 0x07]) == [10, 31, -3, -4])
        let sound = try SVXSound(data: Self.form("8SVX", [
            ("VHDR", Self.vhdr(oneShot: 4, repeat: 0, rate: 8000, compression: 1)), ("BODY", [0x00, 10, 0x8F, 0x07]),
        ]))
        #expect(sound.channels == [[10, 31, -3, -4]] && sound.compression == .fibonacciDelta)
    }

    @Test func namesAuthorsAndNotes() throws {
        let sound = try SVXSound(data: Self.form("8SVX", [
            ("VHDR", Self.vhdr(oneShot: 2, repeat: 0, rate: 8000)),
            ("NAME", Array("Bass\u{0}junk".utf8)), ("AUTH", Array("  Someone \n".utf8)),
            ("(c) ", [0xA9, 0x20, 0x31, 0x39, 0x38, 0x37]), ("ANNO", Array("one".utf8)), ("ANNO", Array("two".utf8)),
            ("BODY", [1, 2]),
        ]))
        #expect(sound.name == "Bass")
        #expect(sound.author == "Someone")
        #expect(sound.copyright == "© 1987")
        #expect(sound.annotations == ["one", "two"])
        let mono = try Self.sound("mono")
        #expect(mono.annotations.first?.contains("Sound Exchange") == true, "\(mono.annotations)")
    }

    @Test func theTypeOfAnIFFFileComesFromItsFirstBytes() throws {
        #expect(IFFForm.type(of: try Data(contentsOf: Self.fixture("ilbm-4plane", "iff"))) == "ILBM")
        #expect(IFFForm.type(of: try Data(contentsOf: Self.fixture("pbm-8bit", "iff"))) == "PBM ")
        #expect(IFFForm.type(of: try Data(contentsOf: Self.fixture("mono", "8svx", "8svx"))) == "8SVX")
        #expect(IFFForm.type(of: Data("FORM".utf8)) == nil)
        #expect(IFFForm.type(of: Data(repeating: 0, count: 1024)) == nil)
    }

    // MARK: Damage

    /// Random bytes overwritten and files cut short, every fixture: the readers may
    /// throw, never crash. A trap fails the whole test run.
    @Test func mutatedFilesNeverCrash() throws {
        var generator = SystemRandomNumberGenerator()
        let names = ["ilbm-1plane", "ilbm-4plane", "ilbm-8plane", "ilbm-ham6", "ilbm-ham8", "ilbm-24bit",
                     "ilbm-ehb", "ilbm-mask", "pbm-8bit"]
        let files = try names.map { try Data(contentsOf: Self.fixture($0, "iff")) }
            + [try Data(contentsOf: Self.fixture("mono", "8svx", "8svx")), try Data(contentsOf: Self.fixture("stereo", "8svx", "8svx"))]
        for original in files {
            for _ in 0 ..< 400 {
                var bytes = [UInt8](original)
                for _ in 0 ..< Int.random(in: 1 ... 8, using: &generator) {
                    bytes[Int.random(in: 0 ..< bytes.count, using: &generator)] = UInt8.random(in: 0 ... 255, using: &generator)
                }
                if Bool.random(using: &generator) { bytes.removeLast(Int.random(in: 0 ..< bytes.count / 2, using: &generator)) }
                let data = Data(bytes)
                _ = try? ILBMPicture(data: data)
                _ = try? SVXSound(data: data)
            }
        }
    }
}

/// Quick Look hands over a file by its type, which comes from its name; what it is
/// comes from its bytes.
struct AmigaFileTests {
    static func copy(_ name: String, _ ext: String, folder: String, as newName: String) throws -> URL {
        let source = try IFFTests.fixture(name, ext, folder)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(newName)
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }

    @Test func theBytesDecideNotTheName() throws {
        guard case .sound(let sound) = try AmigaFile(url: Self.copy("mono", "8svx", folder: "8svx", as: "bass.iff")) else {
            Issue.record("an 8SVX named .iff is a sound"); return
        }
        #expect(sound.rate == 8363)
        guard case .picture(let picture) = try AmigaFile(url: Self.copy("pbm-8bit", "iff", folder: "iff", as: "TITLE.LBM")) else {
            Issue.record("a PBM is a picture"); return
        }
        #expect(picture.mode == .chunky)
        guard case .disk = try AmigaFile(url: Self.copy("ffs", "adf", folder: ".", as: "game.iff")) else {
            Issue.record("a disk image is a disk, whatever it is called"); return
        }
    }

    @Test func thumbnailsAreChosenByTheBytesAndOnlyForOurTypes() throws {
        guard case .picture = try AmigaFile.thumbnail(url: Self.copy("ilbm-ham6", "iff", folder: "iff", as: "a.lbm")),
              case .sound = try AmigaFile.thumbnail(url: Self.copy("stereo", "8svx", folder: "8svx", as: "b.iff")),
              case .disk(let label) = try AmigaFile.thumbnail(url: Self.copy("ffs", "adf", folder: ".", as: "c.adf"))
        else { Issue.record("picture, sound, disk"); return }
        #expect(!label.isEmpty)
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iff")
        try IFFTests.form("ILBM", [("BMHD", IFFTests.bmhd(width: 8, height: 8, planes: 1, compression: 9)), ("BODY", [0])]).write(to: broken)
        guard case .guru(let type) = try AmigaFile.thumbnail(url: broken) else { Issue.record("a Guru tile"); return }
        #expect(type == "ILBM")
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iff")
        try IFFTests.form("ANIM", [("FORM", [0, 0, 0, 0])]).write(to: other)
        #expect(try AmigaFile.thumbnail(url: other) == nil, "another IFF type: the Finder's own icon")
    }

    @Test func otherIFFFormsSayWhatFloppeekShows() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iff")
        try IFFTests.form("AIFF", [("COMM", [UInt8](repeating: 0, count: 18))]).write(to: url)
        guard case .unreadable(let diagnosis) = try AmigaFile(url: url) else { Issue.record("a diagnosis"); return }
        #expect(diagnosis.fault.what == "IFF AIFF." && diagnosis.guru == "Guru Meditation #41494646.00000000")
    }
}

/// The words the previews show, as the design spells them.
struct IFFPresentationTests {
    @Test func pictureFacts() throws {
        let expected: [(String, String, String)] = [
            ("ilbm-1plane", "37 × 23 · 2 colours", "ByteRun1 · 1 bitplane"),
            ("ilbm-4plane-raw", "37 × 23 · 16 colours", "uncompressed · 4 bitplanes"),
            ("ilbm-ehb", "37 × 23 · EHB · 64 colours · lores", "uncompressed · 6 bitplanes"),
            ("ilbm-ham6", "37 × 23 · HAM6 · 4,096 colours · lores", "ByteRun1 · 6 bitplanes"),
            ("ilbm-ham8", "37 × 23 · HAM8 · 262,144 colours · lores", "ByteRun1 · 8 bitplanes"),
            ("ilbm-24bit", "37 × 23 · 24-bit · 16,777,216 colours", "ByteRun1 · 24 bitplanes"),
            ("pbm-8bit", "37 × 23 · 251 colours", "ByteRun1 · 8-bit chunky (PBM)"),
        ]
        for (name, summary, details) in expected {
            let picture = try IFFTests.picture(name)
            #expect(picture.summary == summary, "\(name)")
            #expect(picture.details == details, "\(name)")
            #expect(picture.damage == nil)
        }
        let ehb = try IFFTests.picture("ilbm-ehb")
        #expect(ehb.swatches.count == 64 && ehb.swatches[40] == .init(ehb.palette[8].r >> 1, ehb.palette[8].g >> 1, ehb.palette[8].b >> 1))
        #expect(try IFFTests.picture("ilbm-ham6").swatches.count == 16)
        #expect(try IFFTests.picture("ilbm-24bit").swatches.isEmpty && IFFTests.picture("ilbm-24bit").borderColor == nil)
        #expect(ILBMPicture.Color(0xFF, 0xEE, 0xAA).hexLabel == "$FEA · #FFEEAA")
        #expect(ILBMPicture.Color(0x1A, 0x2B, 0x3C).hexLabel == "#1A2B3C")
    }

    @Test func soundFacts() throws {
        let mono = try IFFTests.sound("mono")
        #expect(mono.summary == "8,363 Hz · mono · 0.05 s · no loop")
        #expect(mono.details == "418 samples · uncompressed")
        #expect(mono.durationLabel == "0.05 s" && mono.damage == nil)
        #expect(try IFFTests.sound("stereo").summary == "16,000 Hz · stereo · 0.02 s · no loop")
        let looped = try SVXSound(data: IFFTests.form("8SVX", [
            ("VHDR", IFFTests.vhdr(oneShot: 12000, repeat: 28400, rate: 22050, octaves: 3)),
            ("AUTH", Array("Someone".utf8)), ("ANNO", Array("A long note about this bass, in several words, to wrap".utf8)),
            ("BODY", [UInt8](repeating: 1, count: 40400)),
        ]))
        #expect(looped.summary == "22,050 Hz · mono · 1.83 s · loops")
        #expect(looped.details == "40,400 samples · one-shot 12,000 · repeat 28,400 · uncompressed · 3 octaves")
        #expect(looped.waveformDescription == "Waveform, 1.83 seconds, repeat part from 0.54 seconds")
        let rows = looped.stringRows(columns: 30)
        #expect(rows.map(\.label) == ["Author     ", "Note       ", "           ", "           "])
        #expect(rows.map(\.value) == ["Someone", "A long note about", "this bass, in", "several words, to"], "19 columns, three rows")
        let cut = try SVXSound(data: IFFTests.form("8SVX", [
            ("VHDR", IFFTests.vhdr(oneShot: 100, repeat: 0, rate: 8000)), ("BODY", [1, 2, 3]),
        ]))
        #expect(cut.damage == "Damaged: 3 of 100 samples could be read" && cut.promisedSamples == 100)
    }

    @Test func numbersGroupWithCommas() {
        #expect([0, 999, 1000, 16_777_216, -4096].map(grouped) == ["0", "999", "1,000", "16,777,216", "-4,096"])
    }

    static func diagnosis(_ type: String, _ chunks: [(String, [UInt8])]) throws -> IFFDiagnosis? {
        let data = IFFTests.form(type, chunks)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iff")
        try data.write(to: url)
        guard case .unreadable(let diagnosis) = try AmigaFile(url: url) else { return nil }
        return diagnosis
    }

    @Test func aGuruAlertNamesTheChunkAtFault() throws {
        let unknown = try #require(try Self.diagnosis("ILBM", [
            ("BMHD", IFFTests.bmhd(width: 320, height: 256, planes: 5, compression: 7)), ("BODY", [0, 0]),
        ]))
        #expect(unknown.fault.what == "Unknown compression (7)." && unknown.fault.consequence == "This picture cannot be drawn.")
        // FORM(12) + BMHD(8 + 20): BODY's header is at 40, 0x28
        #expect(unknown.guru == "Guru Meditation #494C424D.00000028")
        #expect(unknown.summary == "IFF ILBM · 50 bytes")
        #expect(unknown.header == "320 × 256 · 5 bitplanes · compression 7")
        #expect(unknown.lines.map(\.text) == [
            "FORM ILBM", "  BMHD              20", "  BODY               2", "  : unknown compression (7)", "",
            "2 chunks - 50 bytes",
        ])
        #expect(unknown.lines.map(\.highlighted) == [false, false, true, true, false, true])

        let missing = try #require(try Self.diagnosis("8SVX", [("VHDR", IFFTests.vhdr(oneShot: 2, repeat: 0, rate: 8000))]))
        #expect(missing.fault.what == "No BODY chunk." && missing.fault.consequence == "The sound has no samples.")
        #expect(missing.guru == "Guru Meditation #38535658.00000028", "a missing chunk: the file's length")
        #expect(missing.lines.prefix(2).map(\.text) == ["FORM 8SVX", ": no BODY chunk"])
        #expect(missing.header == "8,000 Hz · 2 samples · compression 0")
    }
}
