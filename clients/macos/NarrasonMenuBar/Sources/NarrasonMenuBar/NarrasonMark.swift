import AppKit
import SwiftUI

struct NarrasonMark: View {
    static let image: NSImage? = {
        guard let url = Bundle.main.url(forResource: "narrason-mark", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.original)
                .interpolation(.high)
                .aspectRatio(1, contentMode: .fit)
        } else {
            Image(systemName: "waveform.path")
                .resizable()
                .scaledToFit()
        }
    }
}
