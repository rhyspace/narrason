import NarrasonTerminalCore
import SwiftUI

/// The Mac adapter supplies native file panels and the existing narration player.
struct ReaderManagementView: View {
    @ObservedObject var model: MenuBarModel
    @ObservedObject var store: ReaderManagementModel
    var body: some View {
        TerminalReaderManagementView(store: store, chooseAvatar: store.chooseAvatar,
            chooseMaster: store.chooseMaster, beforeAudition: { model.player.pause() })
            .task(id: model.serviceURL) { await store.connect(to: model.serviceURL) }
    }
}
