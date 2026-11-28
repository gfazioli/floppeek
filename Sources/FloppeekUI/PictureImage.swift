import CoreGraphics
import Foundation
import FloppeekCore

extension ILBMPicture {
    /// The decoded pixels as an sRGB image, one image pixel per Amiga pixel (the
    /// pixel aspect is the drawing's business). Transparent pixels keep alpha 0.
    public var cgImage: CGImage? {
        let bytes = pixels
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
