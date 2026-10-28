import AppKit
import SwiftUI

// Compare actual ink at the same native font size, without forcing a frame.
// A large fixed preview frame hid the old undersized symbol metrics.
@MainActor func verify() {
    let path = ProcessInfo.processInfo.environment["NARRASON_CONTROL_EXTENSION"]!
    let bundle = Bundle(path: path)!
    func ink(_ name: String, custom: Bool) -> NSSize {
        let image = custom ? Image(name, bundle: bundle) : Image(systemName: name)
        let renderer = ImageRenderer(content: image.font(.system(size: 24)).foregroundStyle(.black))
        let rendered = renderer.nsImage!
        let rep = NSBitmapImageRep(data: rendered.tiffRepresentation!)!
        var minX = rep.pixelsWide, minY = rep.pixelsHigh, maxX = -1, maxY = -1
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        return NSSize(width: maxX - minX + 1, height: maxY - minY + 1)
    }
    let reference = ink("timer", custom: false)
    let now = ink("NarrasonNarrate", custom: true)
    let later = ink("NarrasonListenLater", custom: true)
    precondition(now == later, "Paired symbols must have the same visible size")
    precondition(now.width >= reference.width * 1.08 && now.width <= reference.width * 1.2)
    precondition(now.height >= reference.height * 1.08 && now.height <= reference.height * 1.2)
    print("24-point symbols: now=\(now), later=\(later), system timer=\(reference)")
}
MainActor.assumeIsolated { verify() }
