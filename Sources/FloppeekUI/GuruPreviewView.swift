import FloppeekCore
import SwiftUI

/// The preview of an IFF file that cannot be shown: a Guru alert, red on black, whose
/// number is real (the FORM type, then the chunk where reading stopped), over a
/// Workbench window listing the file's chunks with the one at fault in orange.
/// "Guru Meditation" is used as words, in Topaz, as "Amiga" is.
public struct GuruPreviewView: View {
    private let diagnosis: IFFDiagnosis
    private let listing: AttributedString
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The frame's blinks still to go; red when even.
    @State private var blink = 12

    public init(diagnosis: IFFDiagnosis) {
        self.diagnosis = diagnosis
        var text = AttributedString()
        for (index, line) in diagnosis.lines.enumerated() {
            var run = AttributedString((index > 0 ? "\n" : "") + line.text)
            run.foregroundColor = line.highlighted ? Workbench.orange : Workbench.white
            text += run
        }
        listing = text
    }

    public var body: some View {
        VStack(spacing: 0) {
            alert
            AmigaWindow(title: diagnosis.fileName) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(diagnosis.summary).foregroundStyle(Workbench.orange)
                    if let header = diagnosis.header { Text(header).foregroundStyle(Workbench.white) }
                    GeometryReader { space in
                        ScrollView([.vertical, .horizontal]) {
                            Text(listing)
                                .lineSpacing(2)
                                .fixedSize()
                                .textSelection(.enabled)
                                .frame(minWidth: space.size.width, minHeight: space.size.height, alignment: .topLeading)
                        }
                    }
                }
                .font(Topaz.font(16))
                .padding(12)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Workbench.blue)
        }
        .task {
            guard !reduceMotion else { blink = 0; return }
            // Six blinks, 400 ms red and 400 ms black, ending red
            while blink > 0 {
                try? await Task.sleep(for: .milliseconds(400))
                blink -= 1
            }
        }
    }

    private var alert: some View {
        GeometryReader { space in
            let both = "\(diagnosis.fault.what)    \(diagnosis.fault.consequence)"
            // the two halves on one row, or the first alone when they do not fit
            let row = CGFloat(both.count) * 8 <= space.size.width - 2 * 22 ? both : diagnosis.fault.what
            ZStack {
                Workbench.guruBlack
                Rectangle()
                    .strokeBorder(blink % 2 == 0 ? Workbench.guruRed : Workbench.guruBlack, lineWidth: 4)
                    .padding(6)
                VStack(spacing: 4) {
                    Text(row)
                    Text(diagnosis.guru)
                }
                .font(Topaz.font(16))
                .foregroundStyle(Workbench.guruRed)
                .lineLimit(1)
            }
        }
        .frame(height: 72)
        .accessibilityElement(children: .combine)
    }
}
