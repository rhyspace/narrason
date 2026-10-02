import Foundation
import SwiftUI
import UIKit

/// The complete Lucide font is bundled offline. Names are validated against its
/// own codepoint map so an older server or an unknown icon remains readable.
enum LucideArtwork {
    private static let codepoints: [String: UInt32] = {
        guard let url = Bundle.main.url(forResource: "codepoints", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([String: UInt32].self, from: data)
        else { return [:] }
        return values
    }()

    static func glyph(for name: String?) -> String {
        let codepoint = codepoints[name ?? ""] ?? codepoints["book-open"] ?? 57439
        return UnicodeScalar(codepoint).map(String.init) ?? ""
    }

    @MainActor
    static func image(for name: String, id: UUID) -> UIImage? {
        let renderer = ImageRenderer(content: LucideArtworkView(name: name, id: id, size: 256))
        renderer.scale = 2
        return renderer.uiImage
    }
}

struct LucideArtworkView: View {
    let name: String?
    let id: UUID
    let size: CGFloat

    private var gradient: LinearGradient {
        let palettes: [[Color]] = [
            [Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255), Color(red: 0.30, green: 0.26, blue: 0.69)],
            [Color(red: 0.43, green: 0.33, blue: 0.80), Color(red: 0.63, green: 0.40, blue: 0.83)],
            [Color(red: 0.22, green: 0.39, blue: 0.74), Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255)]
        ]
        let index = id.uuidString.utf8.reduce(0) { $0 + Int($1) } % palettes.count
        return LinearGradient(colors: palettes[index], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        ZStack {
            gradient
            Text(LucideArtwork.glyph(for: name))
                .font(.custom("lucide", size: size * 0.43))
                .foregroundStyle(.white)
                .frame(width: size * 0.58, height: size * 0.58)
                .shadow(color: .black.opacity(0.16), radius: size * 0.06, y: size * 0.025)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        .accessibilityHidden(true)
    }
}
