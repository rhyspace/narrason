import SwiftUI

/// One Apple application frame. Adapters supply platform pages, artwork, and lifecycle actions.
public struct TerminalApplicationShell<Brand: View, Actions: View, Library: View, Readers: View, Settings: View, Player: View>: View {
    @Binding private var section: TerminalApplicationSection
    @State private var readersOpened = false
    private let brand: Brand
    private let actions: Actions
    private let library: Library
    private let readers: Readers
    private let settings: Settings
    private let player: Player
    public static var accent: Color { Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255) }

    public init(section: Binding<TerminalApplicationSection>, @ViewBuilder brand: () -> Brand,
                @ViewBuilder actions: () -> Actions, @ViewBuilder library: () -> Library,
                @ViewBuilder readers: () -> Readers, @ViewBuilder settings: () -> Settings,
                @ViewBuilder player: () -> Player) {
        _section = section
        self.brand = brand(); self.actions = actions(); self.library = library()
        self.readers = readers(); self.settings = settings(); self.player = player()
    }

    public var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            HStack(spacing: 24) { brand; navigation; Spacer(minLength: 8); actions }
                .padding(.horizontal, 24).padding(.vertical, 14)
            #else
            VStack(spacing: 12) {
                HStack { brand; Spacer(minLength: 8); actions }
                navigation
            }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
            #endif
            Divider()
            ZStack {
                library.applicationPage(visible: section == .library)
                if readersOpened || section == .readers { readers.applicationPage(visible: section == .readers) }
                settings.applicationPage(visible: section == .settings)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) { player }
        }
        .tint(Self.accent)
        .onChange(of: section) { _, section in if section == .readers { readersOpened = true } }
    }

    private var navigation: some View {
        HStack(spacing: 6) {
            ForEach(TerminalApplicationSection.allCases) { destination in
                Button { section = destination } label: {
                    Label(destination.title, systemImage: destination.systemImage)
                        #if os(iOS)
                        .font(.system(size: 15, weight: section == destination ? .semibold : .medium))
                        #else
                        .font(.system(size: 14, weight: section == destination ? .semibold : .medium))
                        #endif
                        .lineLimit(1)
                        #if os(iOS)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .padding(.horizontal, 8)
                        #else
                        .padding(.horizontal, 16)
                        #endif
                        .padding(.vertical, 9)
                        .foregroundStyle(section == destination ? Self.accent : .secondary)
                        .background(section == destination ? Self.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(section == destination ? .isSelected : [])
                .accessibilityIdentifier("section-" + destination.rawValue)
            }
        }
    }
}

private extension View {
    func applicationPage(visible: Bool) -> some View {
        opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible).zIndex(visible ? 1 : 0)
    }
}
