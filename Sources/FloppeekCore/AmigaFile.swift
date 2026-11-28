import Foundation

/// What a file Floppeek is asked about turns out to be, from its bytes rather than
/// its name: an `.iff` may hold a picture or a sound, and a renamed disk image is
/// still a disk image.
public enum AmigaFile: Sendable {
    case disk(DiskPreview)
    case picture(ILBMPicture)
    case sound(SVXSound)
    /// An IFF file that cannot be shown: an ILBM or 8SVX the readers refused, or a
    /// FORM of another type. Its preview says why; its thumbnail is the Finder's own,
    /// or a Guru tile for the two types Floppeek claims.
    case unreadable(IFFDiagnosis)

    /// No IFF file an Amiga made is this large; a larger one is refused before it
    /// is read into memory.
    public static let maxIFFBytes = 64 << 20

    /// Throws when the file is not an IFF FORM nor a floppy image, so Quick Look
    /// shows its own preview.
    public init(url: URL) throws {
        guard let type = try Self.iffType(of: url) else {
            self = .disk(try DiskPreview(url: url))
            return
        }
        let form = try IFFForm(data: Self.read(url))
        do {
            switch type {
            case "ILBM", "PBM ": self = .picture(try ILBMPicture(form: form))
            case "8SVX": self = .sound(try SVXSound(form: form))
            default:
                let name = type.trimmingCharacters(in: .whitespaces)
                throw IFFError.unreadable(IFFFault("IFF \(name).", "Floppeek shows ILBM pictures and 8SVX sounds."))
            }
        } catch IFFError.unreadable(let fault) {
            self = .unreadable(IFFDiagnosis(form: form, fault: fault, fileName: url.lastPathComponent))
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
        guard size <= maxIFFBytes else {
            throw IFFError.unreadable(IFFFault("\(size) bytes.", "No Amiga made a file this large."))
        }
        return try Data(contentsOf: url)
    }
}
