import AppKit
import SwiftUI
import NarrasonTerminalCore

@main
struct AvatarRenderVerification {
    @MainActor static func main() throws {
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let directory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let data = try Data(contentsOf: source)
        let configJSON: [String: Any] = ["activePersonaId": "test", "personas": [[
            "id": "test", "name": "Test", "avatar": "data:image/jpeg;base64," + data.base64EncodedString(),
            "language": ["targetRatio": 0.6]]]]
        let config = try JSONDecoder().decode(TerminalConfiguration.self,
            from: JSONSerialization.data(withJSONObject: configJSON))
        let avatar = TerminalAvatar(persona: config.personas[0], fallbackName: "Test")
        precondition(avatar.imageData == data, "Avatar decoding must retain the original bytes")
        var improvedCases = 0
        for size: CGFloat in [36, 40, 52, 64, 104] {
            for scale: CGFloat in [1, 2] {
                let fixed = try render(TerminalPersonaAvatar(avatar: avatar, size: size), scale: scale)
                let expected = try render(Image(nsImage: NSImage(data: data)!).interpolation(.high).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size / 2)), scale: scale)
                let old = try render(Image(nsImage: NSImage(data: data)!).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size / 2)), scale: scale)
                precondition(fixed.width == Int(size * scale) && fixed.height == Int(size * scale))
                let actualError = difference(fixed, expected)
                let oldError = difference(old, expected)
                if oldError > actualError + 0.01 { improvedCases += 1 }
                precondition(actualError < 0.1, "Fixed avatar should retain high-quality scaling")
                print("\(Int(size))pt @\(Int(scale))x: fixed error \(actualError), old error \(oldError)")
                let png = NSBitmapImageRep(cgImage: fixed).representation(using: .png, properties: [:])!
                try png.write(to: directory.appendingPathComponent("verified-\(Int(size))pt-\(Int(scale))x.png"))
            }
        }
        precondition(improvedCases > 0, "Fixture must reproduce default interpolation degradation")
        print("Passed 10 render cases; improved \(improvedCases) downsampling cases")
    }

    @MainActor static func render<V: View>(_ view: V, scale: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { throw NSError(domain: "AvatarRender", code: 1) }
        return image
    }

    static func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    static func difference(_ a: CGImage, _ b: CGImage) -> Double {
        let left = pixels(a), right = pixels(b)
        return Double(zip(left, right).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(left.count)
    }
}
