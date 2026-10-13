import NarrasonTerminalCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// iOS owns document-picker permissions and image decoding, while the editor is shared with Mac.
struct IOSReaderManagementView: View {
    @ObservedObject var store: TerminalReaderEditorModel
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var settings = NarrasonSettings.shared
    @State private var choosingAvatar = false
    @State private var choosingMaster = false
    @State private var importReaderID: String?
    @State private var importSoundID: String?

    var body: some View {
        TerminalReaderManagementView(store: store, chooseAvatar: {
            importReaderID = store.reader?.id
            choosingAvatar = true
        }, chooseMaster: { soundID in
            importReaderID = store.reader?.id
            importSoundID = soundID
            choosingMaster = true
        }, beforeAudition: { manager.player.pause() })
        .disabled(settings.serverURL == nil)
        .overlay {
            if settings.serverURL == nil {
                ContentUnavailableView("服务地址无效", systemImage: "network", description: Text("请在设置项中输入有效的 Narrason 服务地址。"))
                    .background(Color(uiColor: .systemBackground))
            }
        }
        .task(id: settings.serverURL) {
            if let url = settings.serverURL { await store.connect(to: url) }
        }
        .fileImporter(isPresented: $choosingAvatar, allowedContentTypes: [.png, .jpeg, .webP]) { result in
            Task {
                do {
                    let url = try result.get()
                    guard importReaderID == store.reader?.id else { throw TerminalReaderError("朗读者已改变，请重新选择图片。") }
                    try await importAvatar(url)
                } catch { store.error = error.localizedDescription }
            }
        }
        .fileImporter(isPresented: $choosingMaster, allowedContentTypes: [.wav, .mp3, .mpeg4Audio]) { result in
            Task {
                do {
                    let url = try result.get()
                    guard importReaderID == store.reader?.id, let id = importSoundID else { throw TerminalReaderError("朗读者已改变，请重新选择录音。") }
                    await store.uploadMaster(url, soundID: id)
                } catch { store.error = error.localizedDescription }
            }
        }
    }

    @MainActor private func importAvatar(_ url: URL) async throws {
        let readerID = importReaderID
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try await Task.detached { try Data(contentsOf: url) }.value
        guard readerID == store.reader?.id, let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else {
            throw TerminalReaderError("无法读取这张图片，或朗读者已改变。")
        }
        let side = min(CGFloat(NarrasonTerminalContract.avatarMaxDimension), min(image.size.width * image.scale, image.size.height * image.scale))
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let avatar = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let width = image.size.width * scale, height = image.size.height * scale
            image.draw(in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        }
        guard let jpeg = avatar.jpegData(compressionQuality: CGFloat(NarrasonTerminalContract.avatarJPEGQuality)) else { throw TerminalReaderError("无法编码头像。") }
        try store.setAvatarJPEG(jpeg)
    }
}
