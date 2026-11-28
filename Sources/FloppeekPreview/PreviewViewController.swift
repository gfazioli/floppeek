import AppKit
import FloppeekCore
import FloppeekUI
import Quartz
import SwiftUI

/// The Quick Look preview of an `.adf`, an IFF picture or an 8SVX sound, told apart by
/// their bytes. Its Objective-C name is what the extension's Info.plist names as
/// NSExtensionPrincipalClass.
@objc(FloppeekPreviewController)
final class PreviewViewController: NSViewController, QLPreviewingController {
    static let size = NSSize(width: 760, height: 560)
    /// The sound being previewed, stopped when the preview goes away or shows another file.
    private var player: SoundPlayer?

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: Self.size))
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        player?.stop()
    }

    func preparePreviewOfFile(at url: URL) async throws {
        // Read and lay out the file off the main actor. Neither an Amiga floppy image
        // nor an IFF FORM: throwing hands the file back to Quick Look's own preview.
        let file = try await Task.detached { try AmigaFile(url: url) }.value
        player?.stop()
        player = nil
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let root: AnyView
        let size: NSSize
        switch file {
        case .disk(let preview):
            root = AnyView(DiskPreviewView(preview: preview))
            size = Self.size
        case .picture(let picture):
            root = AnyView(PicturePreviewView(picture: picture))
            size = PicturePreviewView.preferredSize(picture, scale: scale)
        case .sound(let sound):
            let player = SoundPlayer(sound: sound)
            self.player = player
            root = AnyView(SoundPreviewView(player: player, fileName: url.lastPathComponent))
            size = SoundPreviewView.preferredSize(sound)
        case .unreadable(let diagnosis):
            root = AnyView(GuruPreviewView(diagnosis: diagnosis))
            size = Self.size
        }
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        view.subviews.forEach { $0.removeFromSuperview() }
        view.frame.size = size
        view.addSubview(host)
        preferredContentSize = size
    }
}
