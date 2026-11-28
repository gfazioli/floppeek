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
        #expect(picture.problems.isEmpty, "\(name): \(picture.problems)")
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

    @Test func pixelAspectComesFromTheScreenMode() throws {
        func aspect(camg: UInt32?, bmhd aspect: (UInt8, UInt8) = (1, 1)) throws -> (Double, Int, Int) {
            var chunks: [(String, [UInt8])] = [("BMHD", Self.bmhd(width: 16, height: 8, planes: 1, aspect: aspect))]
            if let camg { chunks.append(("CAMG", Self.be32Bytes(camg))) }
            chunks += [("CMAP", [0, 0, 0, 255, 255, 255]), ("BODY", [UInt8](repeating: 0, count: 16))]
            let picture = try ILBMPicture(data: Self.form("ILBM", chunks))
            return (picture.pixelAspect, picture.displaySize.width, picture.displaySize.height)
        }
        #expect(try aspect(camg: 0) == (1, 16, 8))                    // lores
        #expect(try aspect(camg: 0x8000) == (0.5, 16, 16))            // hires: pixels twice as tall
        #expect(try aspect(camg: 0x8004) == (1, 16, 8))               // hires laced
        #expect(try aspect(camg: 0x0004) == (2, 32, 8))               // lores laced
        #expect(try aspect(camg: 0x8020) == (1, 16, 8))               // 1:8 is no Amiga screen: square
        #expect(try aspect(camg: nil, bmhd: (10, 11)) == (1, 16, 8))  // NTSC lores: square to the eye
        #expect(try aspect(camg: nil, bmhd: (20, 44)) == (0.5, 16, 16))
        #expect(try aspect(camg: nil, bmhd: (0, 0)) == (1, 16, 8))
    }

    @Test func fourBitPalettesAreWidened() {
        #expect(ILBMPicture.palette(Data([0xF0, 0x80, 0x00])) == [.init(0xFF, 0x88, 0x00)])
        #expect(ILBMPicture.palette(Data([0xF0, 0x81, 0x00])) == [.init(0xF0, 0x81, 0x00)])
        #expect(ILBMPicture.palette(Data([0, 0, 0])) == [.init(0, 0, 0)])
    }

    @Test func byteRun1() {
        // 0xFE (-2): the next byte three times; 0x01: two literals; 0x80: nothing; 0x00: one
        let (out, short) = ILBMPicture.unpackByteRun1([0xFE, 0xAA, 0x01, 0x01, 0x02, 0x80, 0x00, 0x09], count: 6)
        #expect(out == [0xAA, 0xAA, 0xAA, 0x01, 0x02, 0x09] && !short)
        let (cut, ranOut) = ILBMPicture.unpackByteRun1([0x03, 0x01], count: 4)
        #expect(cut == [0x01, 0, 0, 0] && ranOut)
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
        #expect(!picture.problems.isEmpty)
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
        #expect(sound.problems.isEmpty)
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

    @Test func aHeaderPromisingMoreThanTheBodyIsCutToTheBody() throws {
        let sound = try SVXSound(data: Self.form("8SVX", [
            ("VHDR", Self.vhdr(oneShot: 100, repeat: 100, rate: 8000)), ("BODY", [1, 2, 3]),
        ]))
        #expect(sound.channels == [[1, 2, 3]] && sound.oneShot == 3 && sound.repeatCount == 0)
        #expect(!sound.problems.isEmpty)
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

    @Test func otherIFFFormsAreNotOurs() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iff")
        try IFFTests.form("AIFF", [("COMM", [UInt8](repeating: 0, count: 18))]).write(to: url)
        #expect(throws: IFFError.unsupportedType("AIFF")) { try AmigaFile(url: url) }
    }
}
