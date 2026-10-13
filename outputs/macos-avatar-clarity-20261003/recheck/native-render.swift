import AppKit
import SwiftUI
import ImageIO

@MainActor func render<V: View>(_ view: V, size: CGFloat, label: String) throws {
 let host = NSHostingView(rootView: view.frame(width: size, height: size))
 host.frame = CGRect(x: 0, y: 0, width: size, height: size)
 host.layoutSubtreeIfNeeded()
 guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("rep") }
 host.cacheDisplay(in: host.bounds, to: rep)
 let png = rep.representation(using: .png, properties: [:])!
 try png.write(to: URL(fileURLWithPath: "/private/tmp/narrason-native-\(label)-\(Int(size)).png"))
 print(label,size,rep.pixelsWide,rep.pixelsHigh)
}
try MainActor.assumeIsolated {
 let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
 let ns=NSImage(data:data)!
 let source=CGImageSourceCreateWithData(data as CFData,nil)!
 let cg=CGImageSourceCreateImageAtIndex(source,0,nil)!
 print("ns:",ns.size,ns.representations.map { [$0.pixelsWide,$0.pixelsHigh] })
 for size:CGFloat in [36,54,104] {
  try render(Image(nsImage:NSImage(data:data)!).resizable().interpolation(.high).scaledToFill().clipShape(Circle()),size:size,label:"ns")
  try render(Image(decorative:cg,scale:1).resizable().interpolation(.high).scaledToFill().clipShape(Circle()),size:size,label:"cg")
  let thumb=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:Int(size*2)] as CFDictionary)!
  try render(Image(decorative:thumb,scale:2).resizable().interpolation(.high).scaledToFill().clipShape(Circle()),size:size,label:"sized")
 }
}
