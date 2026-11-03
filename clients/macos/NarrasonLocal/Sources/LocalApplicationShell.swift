import SwiftUI
import NarrasonTerminalCore

enum LocalApplicationSection: String, CaseIterable, Identifiable {
    case library, readers, settings, developer
    var id: String { rawValue }
    var title: String { switch self { case .library: "播客"; case .readers: "朗读"; case .settings: "设置"; case .developer: "开发者" } }
    var systemImage: String { switch self { case .library: "square.stack"; case .readers: "person.2"; case .settings: "gearshape"; case .developer: "curlybraces" } }
}

struct LocalApplicationShell<Brand: View, Actions: View, Library: View, Readers: View, Settings: View, Developer: View, Player: View>: View {
    @Binding var section: LocalApplicationSection
    let isPlayerVisible: Bool
    let brand: Brand, actions: Actions, library: Library, readers: Readers, settings: Settings, developer: Developer, player: Player
    init(section: Binding<LocalApplicationSection>, isPlayerVisible: Bool, @ViewBuilder brand: () -> Brand,
         @ViewBuilder actions: () -> Actions, @ViewBuilder library: () -> Library, @ViewBuilder readers: () -> Readers,
         @ViewBuilder settings: () -> Settings, @ViewBuilder developer: () -> Developer, @ViewBuilder player: () -> Player) {
        _section = section; self.isPlayerVisible = isPlayerVisible; self.brand = brand(); self.actions = actions(); self.library = library()
        self.readers = readers(); self.settings = settings(); self.developer = developer(); self.player = player()
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                brand
                HStack(spacing: 2) {
                    ForEach(LocalApplicationSection.allCases) { destination in
                        Button { section = destination } label: {
                            Label(destination.title, systemImage: destination.systemImage)
                                .font(.system(size: 14, weight: section == destination ? .semibold : .medium))
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .foregroundStyle(section == destination ? LibraryTheme.accent : .secondary)
                                .background(section == destination ? LibraryTheme.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain).accessibilityIdentifier("section-" + destination.rawValue)
                    }
                }
                Spacer(minLength: 8); actions
            }.padding(.horizontal, 24).padding(.vertical, 14)
            Divider()
            ZStack {
                library.pageVisible(section == .library)
                readers.pageVisible(section == .readers)
                settings.pageVisible(section == .settings)
                developer.pageVisible(section == .developer)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { TerminalMiniPlayerHost(isPlayerVisible: isPlayerVisible) { player } }
        }.tint(LibraryTheme.accent)
    }
}
private extension View {
    func pageVisible(_ visible: Bool) -> some View { opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible).zIndex(visible ? 1 : 0) }
}
