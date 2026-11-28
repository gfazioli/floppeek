import Foundation

/// An EA IFF 85 file: `FORM`, a big-endian length, a four-letter type (`ILBM`,
/// `PBM `, `8SVX`) and chunks, each an ID, a length and its bytes, padded to an
/// even length. Nothing in it is trusted: a chunk that runs past the end of the
/// file keeps the bytes that are there and marks the form truncated.
public struct IFFForm: Sendable {
    public struct Chunk: Sendable {
        public let id: String
        public let data: Data
        /// Where its header starts in the file.
        public let offset: Int
        /// The length its header gives; `data` is shorter when the file ends first.
        public let declaredLength: Int
        public var isTruncated: Bool { data.count < declaredLength }
    }

    public let type: String
    public let chunks: [Chunk]
    /// A chunk, or the FORM itself, said it was longer than the file.
    public let truncated: Bool
    /// The file's length in bytes.
    public let fileLength: Int

    /// The type of an IFF file from its first twelve bytes, or nil when they are not
    /// an IFF FORM: what tells a picture from a sound from a disk image, whatever
    /// the file is called.
    public static func type(of prefix: Data) -> String? {
        let bytes = [UInt8](prefix.prefix(12))
        guard bytes.count == 12, bytes[0 ..< 4] == [0x46, 0x4F, 0x52, 0x4D] else { return nil } // "FORM"
        return fourCC(bytes, 8)
    }

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard let type = Self.type(of: data) else { throw IFFError.notIFF }
        self.type = type
        let declared = Int(be32(bytes, 4))
        var end = 8 + declared
        var truncated = false
        if end > bytes.count { end = bytes.count; truncated = true }
        var chunks: [Chunk] = []
        var offset = 12
        while offset + 8 <= end {
            let id = Self.fourCC(bytes, offset)
            let length = Int(be32(bytes, offset + 4))
            let start = offset + 8
            var stop = start + length
            if stop > end { stop = end; truncated = true }
            chunks.append(Chunk(id: id, data: Data(bytes[start ..< stop]), offset: offset, declaredLength: length))
            offset = start + length + (length & 1)
        }
        self.chunks = chunks
        self.truncated = truncated
        fileLength = bytes.count
    }

    /// The first chunk with this ID.
    public func chunk(_ id: String) -> Data? { chunks.first { $0.id == id }?.data }

    /// Why a body gave nothing to show: a BODY cut by the end of the file, or one that
    /// ends before its first row or sample (`what`, `consequence`, `comment`).
    func emptyBodyFault(_ what: String, _ consequence: String, comment: String) -> IFFFault {
        if let body = chunks.first(where: { $0.id == "BODY" }), body.isTruncated {
            return IFFFault("A chunk runs past the end of the file.", "Nothing after it can be read.", chunk: "BODY",
                            comment: "\(body.declaredLength) bytes declared, \(body.data.count) in the file")
        }
        return IFFFault(what, consequence, chunk: "BODY", comment: comment)
    }

    /// Every chunk with this ID, in file order (`ANNO` may repeat).
    public func all(_ id: String) -> [Data] { chunks.filter { $0.id == id }.map(\.data) }

    /// A text chunk (`NAME`, `AUTH`, `ANNO`, `(c) `): Latin-1 up to the first NUL,
    /// made printable, trimmed; nil when empty.
    public func text(_ id: String) -> String? { all(id).compactMap(Self.text).first }

    public static func text(_ data: Data) -> String? {
        let bytes = data.prefix { $0 != 0 }
        // Latin-1: each byte is the code point of the same number
        let string = String(decoding: bytes.map { UInt16($0) }, as: UTF16.self)
            .trimmingCharacters(in: .whitespacesAndNewlines).printable
        return string.isEmpty ? nil : string
    }

    static func fourCC(_ bytes: [UInt8], _ offset: Int) -> String {
        String(decoding: bytes[offset ..< offset + 4].map { (0x20 ... 0x7E).contains($0) ? $0 : 0x3F }, as: UTF8.self)
    }
}

public enum IFFError: Error, Equatable, Sendable {
    /// Not an IFF FORM at all: the caller hands the file to someone else.
    case notIFF
    /// An IFF FORM of a type Floppeek does not read.
    case unsupportedType(String)
    /// A FORM of the right type that cannot be shown, and why.
    case unreadable(IFFFault)
}

/// Why a picture or a sound cannot be shown, in the words of the Guru alert that
/// says so: what went wrong, what that means, and the chunk at fault with the
/// comment the chunk listing puts under it.
public struct IFFFault: Equatable, Sendable {
    /// "Unknown compression (2)."
    public let what: String
    /// "This picture cannot be drawn."
    public let consequence: String
    /// The chunk at fault, or nil for the FORM itself (a chunk that is missing).
    public let chunk: String?
    /// The comment under the faulty row of the chunk listing, or nil for none.
    public let comment: String?

    public init(_ what: String, _ consequence: String, chunk: String? = nil, comment: String? = nil) {
        self.what = what
        self.consequence = consequence
        self.chunk = chunk
        self.comment = comment
    }
}

/// A big-endian 32-bit value at `offset`; 0 past the end.
func be32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
    guard offset >= 0, offset + 4 <= bytes.count else { return 0 }
    return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
        | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
}

/// A big-endian 16-bit value at `offset`; 0 past the end.
func be16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
    guard offset >= 0, offset + 2 <= bytes.count else { return 0 }
    return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
}
