import AppKit
import NarrasonTerminalCore
import UniformTypeIdentifiers

typealias ReaderManagementModel = TerminalReaderEditorModel

extension TerminalReaderEditorModel {
    func chooseAvatar() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .webP]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "使用头像"
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url else { return }
            self?.loadAvatar(url)
        }
    }
    private func loadAvatar(_ url: URL) {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let source = try Data(contentsOf: url)
            guard let bitmap = NSBitmapImageRep(data: source), bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0,
                  let cgImage = bitmap.cgImage else { throw TerminalReaderError("无法读取这张图片。") }
            let size = min(NarrasonTerminalContract.avatarMaxDimension, min(cgImage.width, cgImage.height))
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw TerminalReaderError("无法处理头像。") }
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            context.interpolationQuality = .high
            let scale = max(Double(size) / Double(cgImage.width), Double(size) / Double(cgImage.height))
            let width = Double(cgImage.width) * scale, height = Double(cgImage.height) * scale
            context.draw(cgImage, in: CGRect(x: (Double(size) - width) / 2, y: (Double(size) - height) / 2, width: width, height: height))
            guard let image = context.makeImage(), let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: NarrasonTerminalContract.avatarJPEGQuality]) else { throw TerminalReaderError("无法编码头像。") }
            try setAvatarJPEG(jpeg)
        } catch { self.error = error.localizedDescription }
    }
    func chooseMaster(_ soundID: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav, .mp3, .mpeg4Audio]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "上传模板录音"
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in await self?.uploadMaster(url, soundID: soundID) }
        }
    }
}
