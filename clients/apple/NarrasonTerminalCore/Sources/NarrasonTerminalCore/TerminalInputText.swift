import Foundation

/// Recovers UTF-8 clipboard bytes mistakenly decoded as Windows-1252. Only
/// reversible runs containing multiple East Asian characters are changed.
public enum TerminalInputText {
    private static let windows1252Extras: [UInt32] = [
        0x20ac, 0x81, 0x201a, 0x192, 0x201e, 0x2026, 0x2020, 0x2021,
        0x2c6, 0x2030, 0x160, 0x2039, 0x152, 0x8d, 0x17d, 0x8f,
        0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014,
        0x2dc, 0x2122, 0x161, 0x203a, 0x153, 0x9d, 0x17e, 0x178,
    ]

    public static func recoverClipboardText(_ input: String) -> String {
        var output = ""
        var run = ""
        var bytes: [UInt8] = []
        func flush() {
            if let candidate = String(data: Data(bytes), encoding: .utf8), candidate != run,
               !candidate.contains("\u{fffd}"), candidate.unicodeScalars.filter({ scalar in
                   (0x2e80...0x9fff).contains(scalar.value)
                       || (0xf900...0xfaff).contains(scalar.value)
                       || (0xff00...0xffef).contains(scalar.value)
                       || (0x20000...0x3134f).contains(scalar.value)
               }).count >= 2 {
                output += candidate
            } else {
                output += run
            }
            run = ""
            bytes = []
        }
        for scalar in input.unicodeScalars {
            let byte = windows1252Extras.firstIndex(of: scalar.value).map { UInt8($0 + 0x80) }
                ?? (scalar.value <= 0xff ? UInt8(scalar.value) : nil)
            if let byte {
                run.unicodeScalars.append(scalar)
                bytes.append(byte)
            } else {
                flush()
                output.unicodeScalars.append(scalar)
            }
        }
        flush()
        return output
    }
}
