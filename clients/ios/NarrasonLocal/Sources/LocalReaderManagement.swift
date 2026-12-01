import SwiftUI
import NarrasonLibraryCore
import UniformTypeIdentifiers
import NarrasonTerminalCore
import NarrasonLocalSettings
import NarrasonEngineCore

@MainActor final class IOSReaderManagement: ObservableObject {
    let editor: TerminalReaderEditorModel
    init(manager: NarrationManager) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NarrasonLocal/ReaderSettings")
        let repository = LocalConfigurationRepository(directory: root, sharedReaders: true)
        let service = SharedVoiceService(repository: repository, credentials: {
            let store = LocalCredentialStore()
            return try ["payAsYouGo": store.read(.payAsYouGo, interactive: true) ?? "", "tokenPlan": store.read(.tokenPlan, interactive: true) ?? ""]
        }, audition: { payload in try await IOSReaderManagement.audition(payload) })
        editor = TerminalReaderEditorModel(serviceURL: LibrarySelection.editorURL,
            cacheRoot: root.appendingPathComponent("EditorCache"), serviceFactory: { _ in service },
            onSaved: { Task { await manager.refreshPersonas() } })
    }
    static func audition(_ payload: TerminalConfigurationValue) async throws -> Data {
        try await NativeNarrationEngine().preview(payload)
    }
}

struct LocalReaderCatalog: View {
    @ObservedObject var manager: NarrationManager
    @StateObject private var model: IOSReaderManagement
    @State private var importing = false
    @State private var soundID: String?
    init(manager: NarrationManager) {
        self.manager = manager
        _model = StateObject(wrappedValue: IOSReaderManagement(manager: manager))
    }
    var body: some View {
        TerminalReaderManagementView(store: model.editor,
            chooseAvatar: { soundID = nil; importing = true },
            chooseMaster: { soundID = $0; importing = true },
            beforeAudition: { if manager.player.isPlaying { manager.togglePlayback() } },
            cloudDeletionEnabled: true)
        .safeAreaPadding(.bottom, 170)
        .tint(ListeningTheme.accent)
        .task { await model.editor.connect(to: LibrarySelection.editorURL) }
        .onReceive(NotificationCenter.default.publisher(for: LibrarySelection.didChange)) { _ in
            Task { await model.editor.connect(to: LibrarySelection.editorURL) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: soundID == nil ? [.image] : [.wav, .mp3, .mpeg4Audio]) { result in
            do {
                let url = try result.get()
                if let soundID { Task { await model.editor.uploadMaster(url, soundID: soundID) } }
                else { try loadAvatar(url) }
            } catch { model.editor.error = error.localizedDescription }
        }
    }
    private func loadAvatar(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard data.count <= 20 * 1024 * 1024, let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { throw TerminalReaderError("请选择 20 MB 以内的有效头像。") }
        let size = CGFloat(min(NarrasonTerminalContract.avatarMaxDimension, Int(min(image.size.width, image.size.height))))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let cropped = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            let scale = max(size / image.size.width, size / image.size.height)
            let width = image.size.width * scale, height = image.size.height * scale
            image.draw(in: CGRect(x: (size-width)/2, y: (size-height)/2, width: width, height: height))
        }
        guard let jpeg = cropped.jpegData(compressionQuality: NarrasonTerminalContract.avatarJPEGQuality) else { throw TerminalReaderError("无法处理头像。") }
        try model.editor.setAvatarJPEG(jpeg)
    }
}
