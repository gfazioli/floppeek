import Foundation

/// What a file Floppeek is asked about turns out to be, from its bytes rather than
/// its name: an `.iff` may hold a picture or a sound, and a renamed disk image is
/// still a disk image.
public enum AmigaFile: Sendable {
    case disk(DiskPreview)
    case picture(ILBMPicture)
    case sound(SVXSound)

    /// No IFF file an Amiga made is this large; a larger one is refused before it
    /// is read into memory.
    public static let maxIFFBytes = 64 << 20

    /// Throws when the file is none of these, so Quick Look shows its own preview.
    public init(url: URL) throws {
        guard let type = try Self.iffType(of: url) else {
            self = .disk(try DiskPreview(url: url))
            return
        }
        switch type {
        case "ILBM", "PBM ": self = .picture(try ILBMPicture(data: Self.read(url)))
        case "8SVX": self = .sound(try SVXSound(data: Self.read(url)))
        default: throw IFFError.unsupportedType(type)
        }
    }

    /// The FORM type of an IFF file, or nil when the file does not start like one.
    public static func iffType(of url: URL) throws -> String? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return IFFForm.type(of: try handle.read(upToCount: 12) ?? Data())
    }

    static func read(_ url: URL) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxIFFBytes else { throw IFFError.unreadable("The file is larger than any Amiga made.") }
        return try Data(contentsOf: url)
    }
}
