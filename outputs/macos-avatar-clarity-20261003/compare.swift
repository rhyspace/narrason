import AppKit
import SwiftUI
import ImageIO

@MainActor
func render(_ image: Image, _ size: CGFloat, _ scale: CGFloat, _ name: String) throws {
    let view = image.resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let cg = renderer.cgImage,
          let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { fatalError("render") }
    try png.write(to: URL(fileURLWithPath: "/private/tmp/narrason-avatar-\(name)-\(Int(size))-\(Int(scale)).png"))
}
try MainActor.assumeIsolated {
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try Data(contentsOf: url)
let nsImage = NSImage(data: data)!
let source = CGImageSourceCreateWithData(data as CFData, nil)!
let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)!
print("native \(nsImage.size), source \(cg.width)x\(cg.height)")
for size: CGFloat in [40, 52, 88, 104] {
    for scale: CGFloat in [1, 2] {
        try render(Image(nsImage: nsImage), size, scale, "old")
        try render(Image(nsImage: nsImage).interpolation(.high), size, scale, "high")
        try render(Image(decorative: cg, scale: 1).interpolation(.high), size, scale, "cg")
    }
}

}
