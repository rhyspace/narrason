import Foundation
import SwiftUI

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
}
