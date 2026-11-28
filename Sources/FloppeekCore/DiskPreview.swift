import Foundation

/// One line of a preview's text; highlighted lines are drawn in the accent colour.
public struct ListingLine: Identifiable, Equatable, Sendable {
    public let id: Int
    public let text: String
    public let highlighted: Bool
}

/// What a preview of one `.adf` shows, worked out once: the volume's listing in
/// the manner of AmigaDOS `List`, or the boot block of a disk with no readable
/// file system. Foundation only, so the tests read exactly what the view draws.
public struct DiskPreview: Sendable {
    public enum Content: Sendable {
        case dos(ADFVolume)
        /// No AmigaDOS file system, only what the boot block says. Most game and
        /// demo disks are this with a DOS boot block (Kickstart boots nothing else)
        /// and a loader of their own; a disk whose root block is lost looks the same.
        case noFileSystem(dosBootBlock: Bool, bootable: Bool)
        /// A file system variant Floppeek does not read yet.
        case unsupported(String)
    }

    public let fileName: String
    public let density: Density
    public let content: Content
    /// The root block's name, when there is a root block (long-name disks too).
    private let volumeName: String?
    /// One line in the manner of AmigaDOS `Info`: "880K · OFS · DD · 125 of 1760 blocks used (7%)".
    public let summary: String
    /// A sentence under the summary when the listing needs explaining.
    public let note: String?
    public let lines: [ListingLine]

    /// Throws only when the file is not an Amiga floppy image at all.
    public init(url: URL) throws {
        let image = try ADFImage(contentsOf: url)
        fileName = url.lastPathComponent
        density = image.density
        volumeName = image.volumeName
        do {
            content = .dos(try image.volume())
        } catch ADFError.unsupported(let what) {
            content = .unsupported(what)
        } catch {
            // `.notDOS`, or `.badBlock` for the root block: either way no file system.
            // Kickstart boots only a DOS boot block, whatever the checksum of another.
            let dos = image.dosType != nil
            content = .noFileSystem(dosBootBlock: dos, bootable: dos && image.isBootable)
        }

        let size = density == .highDensity ? "1.76M" : "880K"
        switch content {
        case .dos(let volume):
            var parts = [size, volume.dosType.name, density.rawValue]
            if let used = volume.usedBlocks {
                let percent = Int((Double(used) / Double(volume.totalBlocks) * 100).rounded())
                parts.append("\(used) of \(volume.totalBlocks) blocks used (\(percent)%)")
            }
            summary = parts.joined(separator: " · ")
            note = nil
            lines = Listing.lines(for: volume)
        case .noFileSystem(let dosBootBlock, let bootable):
            summary = [size, density.rawValue, "no file system", bootable ? "bootable" : "not bootable"]
                .joined(separator: " · ")
            note = dosBootBlock
                ? "No AmigaDOS file system: a game or demo with its own loader, or a disk whose root block is lost. Boot block:"
                : "Not an AmigaDOS disk: its boot block does not say DOS. Boot block:"
            lines = Listing.hexDump(image.bootBlock)
        case .unsupported(let what):
            summary = [size, image.dosType?.name ?? "DOS", density.rawValue].joined(separator: " · ")
            note = "Floppeek does not read disks with \(what) yet."
            lines = []
        }
    }

    /// The name on the floppy's label: the volume name, or the file name without its extension.
    public var label: String {
        if let volumeName, !volumeName.isEmpty { return volumeName.printable }
        return (fileName as NSString).deletingPathExtension.printable
    }

    /// The same label without reading the directories: the root block's name only.
    /// What the thumbnail asks for, once per file in a Finder window.
    public static func label(for url: URL) throws -> String {
        let name = try ADFImage(contentsOf: url).volumeName ?? ""
        // a file name is shown too, and a POSIX one may hold a line feed
        return (name.isEmpty ? (url.lastPathComponent as NSString).deletingPathExtension : name).printable
    }
}

extension String {
    /// Control characters (C0, DEL, C1) shown as `?`: a name on a disk is any
    /// Latin-1 bytes, and a line feed in one would fake a line of the listing.
    var printable: String {
        String(unicodeScalars.map { $0.value < 0x20 || (0x7F...0x9F).contains($0.value) ? "?" : Character($0) })
    }
}

public enum Listing {
    /// The volume as AmigaDOS `List` would print it, directories expanded in place:
    /// `Startup-Sequence      47 ----rwed 29-Feb-92 12:00:00`, a comment on the
    /// line below after `: `, and the totals at the end.
    public static func lines(for volume: ADFVolume) -> [ListingLine] {
        let rows = volume.flattened()
        let nameWidth = min(32, max(16, rows.map { $0.depth * 2 + $0.entry.name.count }.max() ?? 0) + 1)
        var out: [ListingLine] = []
        func add(_ text: String, highlighted: Bool = false) {
            out.append(ListingLine(id: out.count, text: text, highlighted: highlighted))
        }
        var files = 0, directories = 0
        for (depth, entry) in rows {
            let indent = String(repeating: " ", count: depth * 2)
            let name = indent + entry.name.printable
            let size: String
            switch entry.kind {
            case .directory: size = "Dir"; directories += 1
            case .softLink, .hardLink: size = "Link"; files += 1
            case .file: size = String(entry.size); files += 1
            }
            add(name.padding(toLength: max(nameWidth, name.count + 1), withPad: " ", startingAt: 0)
                + String(repeating: " ", count: max(0, 7 - size.count)) + size
                + " " + entry.protection.listingString + " " + entry.date.dosString,
                highlighted: entry.isDirectory)
            if case .softLink(let target) = entry.kind { add(indent + "  -> " + target.printable) }
            if !entry.comment.isEmpty { add(indent + ": " + entry.comment.printable) }
        }
        if rows.isEmpty { add("(empty disk)") }
        var total = "\(files) file\(files == 1 ? "" : "s") - \(directories) director\(directories == 1 ? "y" : "ies")"
        if let used = volume.usedBlocks { total += " - \(used) blocks used" }
        add("")
        add(total, highlighted: true)
        for problem in volume.problems { add("! " + problem, highlighted: true) }
        return out
    }

    /// The first 256 bytes of a boot block, 16 to a line, with their printable characters.
    public static func hexDump(_ bytes: [UInt8], count: Int = 256) -> [ListingLine] {
        stride(from: 0, to: min(count, bytes.count), by: 16).enumerated().map { index, offset in
            let row = bytes[offset..<min(offset + 16, bytes.count)]
            let hex = row.map { String(format: "%02X", $0) }.joined(separator: " ")
            let ascii = String(row.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." })
            return ListingLine(id: index, text: String(format: "%04X  ", offset) + hex + "  " + ascii, highlighted: false)
        }
    }
}
