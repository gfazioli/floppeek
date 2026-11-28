import AppKit
import FloppeekCore
import FloppeekUI
import QuickLookThumbnailing

/// The Finder icon of an `.adf` (a floppy whose label carries the volume name), of an
/// IFF picture (the picture and its palette) and of an 8SVX sound (a small window
/// with its wave). Its Objective-C name is the extension's NSExtensionPrincipalClass.
@objc(FloppeekThumbnailProvider)
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest,
                                   _ handler: @escaping (QLThumbnailReply?, (any Error)?) -> Void) {
        let url = request.fileURL
        let maximum = request.maximumSize
        let type: String?
        do {
            type = try AmigaFile.iffType(of: url)
        } catch {
            handler(nil, error)
            return
        }
        guard let type else {
            // The root block's name only: the Finder asks once per file in a window,
            // and the directories are not needed for a label.
            let label: String
            do {
                label = try DiskPreview.label(for: url)
            } catch {
                // Not a floppy image: let Quick Look draw its generic icon.
                handler(nil, error)
                return
            }
            handler(QLThumbnailReply(contextSize: maximum, currentContextDrawing: { () -> Bool in
                FloppyIcon.draw(in: CGRect(origin: .zero, size: maximum), label: label)
                return true
            }), nil)
            return
        }
        let scale = request.scale
        let square = CGSize(width: min(maximum.width, maximum.height), height: min(maximum.width, maximum.height))
        switch try? AmigaFile(url: url) {
        case .picture(let picture):
            let size = IFFThumbnail.pictureContextSize(picture, maximum: maximum, scale: scale)
            handler(QLThumbnailReply(contextSize: size, currentContextDrawing: { () -> Bool in
                IFFThumbnail.drawPicture(picture, in: CGRect(origin: .zero, size: size), scale: scale)
                return true
            }), nil)
        case .sound(let sound):
            handler(QLThumbnailReply(contextSize: square, currentContextDrawing: { () -> Bool in
                IFFThumbnail.drawSound(sound, in: CGRect(origin: .zero, size: square), scale: scale)
                return true
            }), nil)
        case .unreadable where ["ILBM", "PBM ", "8SVX"].contains(type):
            handler(QLThumbnailReply(contextSize: square, currentContextDrawing: { () -> Bool in
                IFFThumbnail.drawGuru(type: type, in: CGRect(origin: .zero, size: square), scale: scale)
                return true
            }), nil)
        default:
            // An IFF of another type, or one too large to read: the Finder's own icon
            handler(nil, IFFError.unsupportedType(type))
        }
    }
}
