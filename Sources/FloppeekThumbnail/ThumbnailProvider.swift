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
        let maximum = request.maximumSize, scale = request.scale
        let square = CGSize(width: min(maximum.width, maximum.height), height: min(maximum.width, maximum.height))
        func reply(_ size: CGSize, _ draw: @escaping (CGRect) -> Void) {
            handler(QLThumbnailReply(contextSize: size, currentContextDrawing: { () -> Bool in
                draw(CGRect(origin: .zero, size: size))
                return true
            }), nil)
        }
        do {
            switch try AmigaFile.thumbnail(url: request.fileURL) {
            case .disk(let label):
                reply(maximum) { FloppyIcon.draw(in: $0, label: label) }
            case .picture(let picture):
                reply(IFFThumbnail.pictureContextSize(picture, maximum: maximum, scale: scale)) {
                    IFFThumbnail.drawPicture(picture, in: $0, scale: scale)
                }
            case .sound(let sound):
                reply(square) { IFFThumbnail.drawSound(sound, in: $0, scale: scale) }
            case .guru(let type):
                reply(square) { IFFThumbnail.drawGuru(type: type, in: $0, scale: scale) }
            case nil:
                // An IFF of another type: the Finder's own icon
                handler(nil, IFFError.notIFF)
            }
        } catch {
            // Neither a floppy image nor an IFF file: Quick Look draws its generic icon
            handler(nil, error)
        }
    }
}
