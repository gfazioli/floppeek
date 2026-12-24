import Foundation
import Testing
@testable import FloppeekCore

/// The fixtures are written by amitools' xdftool (scripts/make-fixtures.sh), an
/// implementation independent of ours; each DOS disk sits beside xdftool's own
/// listing of it, which these tests hold the reader to, line by line.
struct ADFImageTests {
    static func fixture(_ name: String, _ ext: String = "adf") throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    static func image(_ name: String) throws -> ADFImage {
        try ADFImage(contentsOf: fixture(name))
    }

    /// Byte i of a pattern file is (i * 7 + seed) mod 256, as make-fixtures.sh writes it.
    static func pattern(_ count: Int, seed: Int) -> Data {
        Data((0..<count).map { UInt8(($0 * 7 + seed) % 256) })
    }

    // MARK: xdftool's listing

    struct ListedEntry: Equatable, CustomStringConvertible {
        let depth: Int
        let name: String
        let size: String // "DIR" or bytes
        let protection: String
        let date: String
        let comment: String
        var description: String { "\(String(repeating: "  ", count: depth))\(name) \(size) \(protection) \(date) \(comment)" }
    }

    /// Parses `xdftool <disk> list`: the volume line, one line per entry indented two
    /// spaces per level, then the `sum:`/`data:`/`fs:` totals.
    static func listing(_ name: String) throws -> (volume: String, volumeDate: String, entries: [ListedEntry]) {
        let text = try String(contentsOf: fixture(name, "list.txt"), encoding: .utf8)
        let line = #/^( *)(.*\S) +(DIR|VOLUME|\d+) +([-a-z]{8}) +(\d\d\.\d\d\.\d{4} \d\d:\d\d:\d\d\.\d\d)(?:  (.*?))? *$/#
        var volume = "", volumeDate = ""
        var entries: [ListedEntry] = []
        for raw in text.split(separator: "\n") {
            guard let m = String(raw).wholeMatch(of: line) else { continue }
            if m.3 == "VOLUME" {
                volume = String(m.2)
                volumeDate = String(m.5)
                continue
            }
            entries.append(ListedEntry(depth: m.1.count / 2 - 1, name: String(m.2), size: String(m.3),
                                       protection: String(m.4), date: String(m.5),
                                       comment: String(m.6 ?? "")))
        }
        return (volume, volumeDate, entries)
    }

    static func ours(_ volume: ADFVolume) -> [ListedEntry] {
        volume.flattened().map { depth, e in
            ListedEntry(depth: depth, name: e.name, size: e.isDirectory ? "DIR" : String(e.size),
                        protection: e.protection.listingString, date: e.date.listingString,
                        comment: e.comment)
        }
    }

    @Test(arguments: ["ofs", "ffs", "ffs-hd", "ffs-82cyl", "lnfs-ofs", "lnfs-ffs"])
    func matchesXdftoolListing(disk: String) throws {
        let volume = try Self.image(disk).volume()
        let expected = try Self.listing(disk)
        #expect(!expected.entries.isEmpty, "the listing parsed to nothing")
        #expect(volume.name == expected.volume)
        #expect(volume.modified.listingString == expected.volumeDate)
        #expect(Self.ours(volume) == expected.entries)
        #expect(volume.problems.isEmpty)
    }

    // MARK: Volumes

    @Test func ofsVolume() throws {
        let image = try Self.image("ofs")
        let volume = try image.volume()
        #expect(image.dosType == DOSType(flags: 0))
        #expect(volume.dosType.name == "OFS")
        #expect(volume.density == .doubleDensity)
        #expect(volume.totalBlocks == 1760)
        #expect(volume.usedBlocks == 125) // xdftool info: used 125, free 1635
        #expect(image.volumeName == "Floppeek OFS")
    }

    @Test func ffsVolumeHasHashChains() throws {
        let volume = try Self.image("ffs").volume()
        #expect(volume.dosType.name == "FFS")
        // 80 files and 2 directories in 72 hash slots: chains are certain.
        #expect(volume.entries.count == 82)
        #expect(volume.entries.filter(\.isDirectory).map(\.name) == ["Music", "Pictures"])
    }

    @Test func highDensity() throws {
        let image = try Self.image("ffs-hd")
        #expect(image.density == .highDensity)
        #expect(image.blockCount == 3520)
        let volume = try image.volume()
        #expect(volume.name == "Floppeek HD")
        #expect(volume.entries.map(\.name) == ["ReadMe"])
    }

    // MARK: Contents

    @Test func ofsContentsCrossExtensionBlocks() throws {
        let image = try Self.image("ofs")
        let entries = try image.volume().flattened().map(\.entry)
        func file(_ name: String) throws -> ADFEntry { try #require(entries.first { $0.name == name }) }
        // 50 000 bytes in 488-byte OFS blocks: 103 blocks, 31 of them through an extension block.
        #expect(try image.contents(of: file("Big.bin")) == Self.pattern(50_000, seed: 3))
        #expect(try image.contents(of: file("Dir")) == Self.pattern(1_200, seed: 1))
        #expect(try image.contents(of: file("Empty")).isEmpty)
        let startup = try String(decoding: image.contents(of: file("Startup-Sequence")), as: UTF8.self)
        #expect(startup.hasPrefix("Echo \"Hello from Floppeek\""))
    }

    @Test func ffsContentsCrossExtensionBlocks() throws {
        let image = try Self.image("ffs")
        let entries = try image.volume().flattened().map(\.entry)
        let long = try #require(entries.first { $0.name == "Long.mod" })
        // 100 000 bytes in 512-byte blocks: 196 blocks, two extension blocks.
        #expect(try image.contents(of: long) == Self.pattern(100_000, seed: 4))
        #expect(long.comment == "Not really a module")
        let file42 = try #require(entries.first { $0.name == "file42" })
        #expect(try image.contents(of: file42) == Self.pattern(500, seed: 2))
    }

    // MARK: Long file names (DOS\6, DOS\7)

    static let longestName =
        "A name of one hundred and seven characters, the longest that long file name disks of AmigaDOS can hold.text"
    static let longestComment = "Seventy-nine characters, the longest comment that AmigaDOS keeps for one entry."

    /// The entry of a long-name fixture, and where its header block starts in the image.
    static func longNameEntry(_ name: String, in data: Data) throws -> (entry: ADFEntry, base: Int) {
        let volume = try ADFImage(data: data).volume()
        let entry = try #require(volume.entries.first { $0.name == name })
        return (entry, Int(entry.id) * 512)
    }

    @Test(arguments: [("lnfs-ofs", "OFS", 128), ("lnfs-ffs", "FFS", 122)])
    func longNameVolume(disk: String, type: String, used: Int) throws {
        let image = try Self.image(disk)
        let volume = try image.volume()
        #expect(volume.dosType.name == type + " LNFS")
        #expect(volume.usedBlocks == used) // as xdftool info counts them
        #expect(image.volumeName == "Floppeek Long \(type)")
        #expect(Self.longestName.count == 107)
        let entries = volume.flattened().map(\.entry)
        let files = entries.filter { $0.name == Self.longestName }
        #expect(files.map(\.size).sorted() == [69, 50_000])
        let big = try #require(files.first { $0.size == 50_000 })
        // Read through an extension block, whose layout does not change.
        #expect(try image.contents(of: big) == Self.pattern(50_000, seed: 3))
        #expect(big.comment == Self.longestComment)
    }

    /// Name and comment fit together up to 110 characters: 31 and 79 share the
    /// header, 32 and 79 do not. The fixture has both, or it would test one path.
    @Test func aCommentThatDoesNotFitHasItsOwnBlock() throws {
        let data = try Data(contentsOf: Self.fixture("lnfs-ffs"))
        let together = try Self.longNameEntry("Thirty-one characters of a name", in: data)
        let apart = try Self.longNameEntry("Thirty-one characters of a name+", in: data)
        let image = try ADFImage(data: data)
        #expect(image.long(at: together.base + 0x1B8) == 0)
        #expect(image.long(at: apart.base + 0x1B8) != 0)
        #expect(together.entry.comment == Self.longestComment)
        #expect(apart.entry.comment == Self.longestComment)
    }

    /// A pointer to anything that is not this entry's comment block is reported, and
    /// the entry is still listed: past the disk, the root block, another entry's comment.
    @Test func aLostCommentBlockIsAProblemNotAnError() throws {
        let data = try Data(contentsOf: Self.fixture("lnfs-ffs"))
        let name = "Thirty-one characters of a name+"
        let (_, base) = try Self.longNameEntry(name, in: data)
        let (_, empty) = try Self.longNameEntry("Empty", in: data)
        let comment = try ADFImage(data: data).long(at: base + 0x1B8)
        for (target, header, listed) in [(UInt32(0xFFFF_FFFF), base, name), (880, base, name), (comment, empty, "Empty")] {
            var broken = data
            broken.replaceSubrange(header + 0x1B8..<header + 0x1BC, with: withUnsafeBytes(of: target.bigEndian, Array.init))
            let volume = try ADFImage(data: broken).volume()
            let entry = try #require(volume.entries.first { $0.name == listed })
            #expect(entry.comment.isEmpty)
            #expect(volume.entries.count == 7)
            #expect(volume.problems.contains("Block \(header / 512): its comment is not in block \(target)"))
        }
        // Its own block, but not of the comment type.
        var otherType = data
        otherType[Int(comment) * 512 + 3] = 16
        let retyped = try ADFImage(data: otherType).volume()
        #expect(retyped.entries.first { $0.name == name }?.comment == "")
        #expect(retyped.problems == ["Block \(base / 512): its comment is not in block \(comment)"])
        // A comment block that does not add up is shown, and said to be wrong.
        var altered = data
        altered[Int(comment) * 512 + 0x19] = UInt8(ascii: "X")
        let volume = try ADFImage(data: altered).volume()
        #expect(volume.entries.first { $0.name == name }?.comment.hasPrefix("Xeventy") == true)
        #expect(volume.problems == ["Comment block \(comment): bad checksum"])
    }

    /// Lengths past the field they are in stop at its end: the date after it, and the
    /// next block, are never read as text.
    @Test func longNameLengthsStayInTheirField() throws {
        let data = try Data(contentsOf: Self.fixture("lnfs-ffs"))
        let (entry, base) = try Self.longNameEntry("ReadMe", in: data)
        var longName = data
        longName[base + 0x148] = 255
        let named = try #require(try ADFImage(data: longName).volume().entries.first { $0.id == entry.id })
        #expect(named.name.count == 110)
        #expect(named.comment.isEmpty)
        #expect(named.date == entry.date)
        var longComment = data
        longComment[base + 0x148 + 1 + "ReadMe".count] = 255
        let commented = try #require(try ADFImage(data: longComment).volume().entries.first { $0.id == entry.id })
        #expect(commented.name == "ReadMe")
        #expect(commented.comment.count == 110 - "ReadMe".count)
        // In a block of its own a comment has no more room than AmigaDOS gives it.
        let (apart, apartBase) = try Self.longNameEntry("Thirty-one characters of a name+", in: data)
        var ownBlock = data
        ownBlock[Int(try ADFImage(data: data).long(at: apartBase + 0x1B8)) * 512 + 0x18] = 255
        let own = try #require(try ADFImage(data: ownBlock).volume().entries.first { $0.id == apart.id })
        #expect(own.comment.hasPrefix(Self.longestComment))
        #expect(own.comment.count == 79)
    }

    /// Links have the long-name header too. xdftool writes none, so two files of the
    /// fixture are turned into links: the fields a link uses are where they always were.
    @Test func linksOnLongNameDisks() throws {
        var data = try Data(contentsOf: Self.fixture("lnfs-ffs"))
        let (hard, hardBase) = try Self.longNameEntry("Thirty-one characters of a name", in: data)
        let (_, softBase) = try Self.longNameEntry("Empty", in: data)
        let (readMe, _) = try Self.longNameEntry("ReadMe", in: data)
        func write(_ value: UInt32, at offset: Int) {
            data.replaceSubrange(offset..<offset + 4, with: withUnsafeBytes(of: value.bigEndian, Array.init))
        }
        write(UInt32(bitPattern: -4), at: hardBase + 0x1FC)
        write(readMe.id, at: hardBase + 0x1D4)
        write(3, at: softBase + 0x1FC)
        data.replaceSubrange(softBase + 0x18..<softBase + 0x1F, with: Array("Work:c\0".utf8))
        let entries = try ADFImage(data: data).volume().entries
        let hardLink = try #require(entries.first { $0.id == hard.id })
        #expect(hardLink.name == hard.name)
        #expect(hardLink.kind == .hardLink(to: readMe.id))
        #expect(hardLink.size == readMe.size)
        #expect(hardLink.comment == Self.longestComment)
        #expect(hardLink.date == hard.date)
        #expect(entries.first { $0.name == "Empty" }?.kind == .softLink(target: "Work:c"))
    }

    /// SplitMix64: the same damage on every run, so a failure can be run again.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// A long name is shown whole: it pushes the columns of its own row only.
    @Test func longNamesAreListedWhole() throws {
        let preview = try DiskPreview(url: Self.fixture("lnfs-ffs"))
        #expect(preview.summary == "880K · FFS LNFS · DD · 122 of 1760 blocks used (7%)")
        #expect(preview.note == nil)
        let text = preview.lines.map(\.text)
        #expect(text.contains(Self.longestName + "      69 ----rwed 31-Dec-99 23:59:59"))
        #expect(text.contains("  " + Self.longestName + "   50000 ----rwed 29-Feb-92 12:00:00"))
        #expect(text.contains("  : " + Self.longestComment))
        #expect(text.contains("ReadMe" + String(repeating: " ", count: 31) + "69 ----rw-- 02-Jan-90 03:04:05"))
    }

    /// Random bytes in the blocks the listing reads (the root and every header and
    /// comment block): whatever they say, the disk is listed, never crashed on.
    @Test(arguments: ["ofs", "lnfs-ofs", "lnfs-ffs"])
    func mutatedDisksNeverCrash(disk: String) throws {
        let original = try Data(contentsOf: Self.fixture(disk))
        let sound = try ADFImage(data: original)
        let headers = try sound.volume().flattened().map { Int($0.entry.id) }
        let comments = headers.map { Int(sound.long(at: $0 * 512 + 0x1B8)) }.filter { 2..<1760 ~= $0 }
        let blocks = [880] + headers + comments
        var generator = SeededGenerator(state: 9)
        var listed = 0
        for _ in 0..<400 {
            var data = original
            for _ in 0..<Int.random(in: 1...12, using: &generator) {
                let block = blocks.randomElement(using: &generator)!
                data[block * 512 + Int.random(in: 0..<512, using: &generator)] = UInt8.random(in: 0...255, using: &generator)
            }
            let image = try ADFImage(data: data)
            guard let volume = try? image.volume() else { continue } // the root block's type was hit
            listed += 1
            #expect(!Listing.lines(for: volume).isEmpty)
            for (_, entry) in volume.flattened() { _ = try? image.contents(of: entry) }
        }
        #expect(listed > 300, "only \(listed) of 400 were listed")
    }

    // MARK: Not a DOS disk, not an ADF

    @Test func nonDOSDisk() throws {
        let image = try Self.image("ndos")
        #expect(image.dosType == nil)
        #expect(throws: ADFError.notDOS) { try image.volume() }
    }

    @Test(arguments: [0, 512, 901_120 - 512, 901_120 + 1, 3_000_000])
    func rejectsOtherSizes(size: Int) {
        #expect(throws: ADFError.unexpectedSize(size)) { try ADFImage(data: Data(count: size)) }
    }

    // MARK: Formats

    @Test func protectionString() {
        #expect(Protection(rawValue: 0).listingString == "----rwed")
        #expect(Protection(rawValue: 0b0011).listingString == "----rw--")
        #expect(Protection(rawValue: 0xF0).listingString == "hsparwed")
        #expect(Protection(rawValue: 0x0F).listingString == "--------")
    }

    // MARK: Previews

    @Test func listingInTheMannerOfList() throws {
        let preview = try DiskPreview(url: Self.fixture("ofs"))
        #expect(preview.summary == "880K · OFS · DD · 125 of 1760 blocks used (7%)")
        #expect(preview.note == nil)
        let text = preview.lines.map(\.text)
        // The name column is 19 wide (the longest indented name, 18, plus one) and
        // the size is right-aligned in 7, as List lays them out.
        func row(_ name: String, _ size: String, _ rest: String) -> String {
            name + String(repeating: " ", count: 19 - name.count)
                + String(repeating: " ", count: 7 - size.count) + size + " " + rest
        }
        #expect(text.contains(row("ReadMe", "69", "----rw-- 02-Jan-90 03:04:05")))
        #expect(text.contains(": Read me first"))
        #expect(text.contains(row("  Startup-Sequence", "47", "----rwed 29-Feb-92 12:00:00")))
        #expect(text.contains(row("  Keymaps", "Dir", "----rwed") + " " + (try Self.image("ofs").volume()
            .flattened().first { $0.entry.name == "Keymaps" }!.entry.date.dosString)))
        #expect(text.last == "6 files - 4 directories - 125 blocks used")
        #expect(preview.lines.filter(\.highlighted).count == 5) // 4 directories and the totals
    }

    @Test func nonDOSPreviewShowsTheBootBlock() throws {
        let preview = try DiskPreview(url: Self.fixture("ndos"))
        guard case .noFileSystem(dosBootBlock: false, bootable: false) = preview.content else {
            Issue.record("\(preview.content)"); return
        }
        #expect(preview.lines.count == 16)
        #expect(preview.lines[0].text.contains("............Not"))
        #expect(preview.label == "ndos")
    }

    // MARK: Disks as they come

    /// Writes `data` to a temporary .adf, previews it, removes it.
    static func preview(of data: Data, name: String = "case") throws -> DiskPreview {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("floppeek-\(name)-\(UUID()).adf")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try DiskPreview(url: url)
    }

    /// Writes a valid boot block checksum: ones'-complement of the sum with carry.
    static func signBootBlock(_ data: inout Data) {
        data.replaceSubrange(4..<8, with: [0, 0, 0, 0])
        var sum: UInt32 = 0
        for offset in stride(from: 0, to: 1024, by: 4) {
            let word = data[offset..<offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let (s, overflow) = sum.addingReportingOverflow(word)
            sum = overflow ? s &+ 1 : s
        }
        let checksum = ~sum
        data.replaceSubrange(4..<8, with: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: checksum >> $0) })
    }

    /// The common game disk: a bootable DOS boot block and no file system. It is
    /// not a broken DOS disk; the review of 2026-11-25 caught the preview saying so.
    @Test func bootableTrackloaderHasNoFileSystem() throws {
        var data = try Data(contentsOf: Self.fixture("ndos"))
        data.replaceSubrange(0..<4, with: Array("DOS\0".utf8))
        Self.signBootBlock(&data)
        #expect(try ADFImage(data: data).isBootable)
        let preview = try Self.preview(of: data)
        guard case .noFileSystem(dosBootBlock: true, bootable: true) = preview.content else {
            Issue.record("\(preview.content)"); return
        }
        #expect(preview.summary == "880K · DD · no file system · bootable")
    }

    /// A lost root block reads the same way: no file system, the boot block shown.
    @Test func lostRootBlockHasNoFileSystem() throws {
        var data = try Data(contentsOf: Self.fixture("ofs"))
        data.replaceSubrange(880 * 512..<881 * 512, with: Data(count: 512))
        let preview = try Self.preview(of: data, name: "lost-root")
        guard case .noFileSystem(dosBootBlock: true, _) = preview.content else { Issue.record("\(preview.content)"); return }
        #expect(preview.label.hasPrefix("floppeek-lost-root-"))
    }

    /// Dumped with 84 cylinders: the file system is still on the first 80.
    @Test func extraCylindersKeepTheRootAt880() throws {
        var data = try Data(contentsOf: Self.fixture("ffs"))
        data.append(Data(count: 4 * 22 * 512))
        let preview = try Self.preview(of: data, name: "84cyl")
        guard case .dos(let volume) = preview.content else { Issue.record("\(preview.content)"); return }
        #expect(volume.entries.count == 82)
        #expect(volume.totalBlocks == 1760)
        #expect(volume.usedBlocks == 367)
        #expect(volume.problems.isEmpty)
    }

    /// A long-name boot block with no root block is still a game disk.
    @Test func longNameBootBlockWithoutRootHasNoFileSystem() throws {
        var data = try Data(contentsOf: Self.fixture("ndos"))
        data.replaceSubrange(0..<4, with: Array("DOS\u{7}".utf8))
        Self.signBootBlock(&data)
        let preview = try Self.preview(of: data)
        guard case .noFileSystem(dosBootBlock: true, bootable: true) = preview.content else {
            Issue.record("\(preview.content)"); return
        }
    }

    /// Kickstart boots only a DOS boot block, whatever another's checksum says.
    @Test func onlyADOSBootBlockIsBootable() throws {
        let data = Data(repeating: 0xFF, count: 901_120)
        #expect(try ADFImage(data: data).isBootable) // the checksum alone passes
        let preview = try Self.preview(of: data)
        guard case .noFileSystem(dosBootBlock: false, bootable: false) = preview.content else {
            Issue.record("\(preview.content)"); return
        }
    }

    /// Formatted over 82 cylinders: the root in the middle of the image, the bitmap over all of it.
    @Test func fullyFormattedExtraCylinders() throws {
        let volume = try Self.image("ffs-82cyl").volume()
        #expect(volume.totalBlocks == 1804)
        #expect(volume.problems.isEmpty)
    }

    /// A line feed in a name must not fake a line of the listing.
    @Test func controlCharactersInNamesAreShownAsQuestionMarks() throws {
        var data = try Data(contentsOf: Self.fixture("ofs"))
        let readMe = try #require(try ADFImage(data: data).volume().entries.first { $0.name == "ReadMe" })
        data[Int(readMe.id) * 512 + 0x1B1 + 2] = 0x0A // "Re\nDMe"
        let preview = try Self.preview(of: data)
        #expect(preview.lines.allSatisfy { !$0.text.contains("\n") })
        #expect(preview.lines.contains { $0.text.hasPrefix("Re?dMe ") })
    }

    @Test func aFileNameStandingInForTheLabelIsPrintable() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("two\nlines.adf")
        try FileManager.default.copyItem(at: Self.fixture("ndos"), to: url)
        #expect(try DiskPreview.label(for: url) == "two?lines")
        #expect(try DiskPreview(url: url).label == "two?lines")
    }

    @Test func thumbnailLabelReadsTheRootBlockOnly() throws {
        #expect(try DiskPreview.label(for: Self.fixture("ffs")) == "Floppeek FFS")
        #expect(try DiskPreview.label(for: Self.fixture("ndos")) == "ndos")
    }

    // MARK: Dates

    @Test func dateString() {
        #expect(AmigaDate(days: 0, minutes: 0, ticks: 0).listingString == "01.01.1978 00:00:00.00")
        // 29 February 1992 at noon, plus 75 ticks: one second and 25 ticks.
        let leap = AmigaDate(days: 5172, minutes: 720, ticks: 75)
        #expect(leap.listingString == "29.02.1992 12:00:01.25")
        #expect(leap.dosString == "29-Feb-92 12:00:01")
        // Past 2000 and past the 32-bit seconds of 2038: arithmetic, not time_t.
        #expect(AmigaDate(days: 8035, minutes: 0, ticks: 0).dosString == "01-Jan-00 00:00:00")
        #expect(AmigaDate(days: 22_280, minutes: 1, ticks: 0).listingString == "01.01.2039 00:01:00.00")
    }
}

extension AmigaDate {
    /// `dd.MM.yyyy HH:mm:ss.tt`, the ticks left over the second after the dot:
    /// the form amitools' xdftool lists, which these tests compare against.
    var listingString: String {
        let c = civil
        return String(format: "%02d.%02d.%04d %02d:%02d:%02d.%02d",
                      c.day, c.month, c.year, c.hour, c.minute, c.second, Int(ticks % 50))
    }
}
