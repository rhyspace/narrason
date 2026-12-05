import SwiftUI

/// One Apple application frame. Adapters supply platform pages, artwork, and lifecycle actions.
public struct TerminalApplicationShell<Brand: View, Actions: View, Library: View, Readers: View, Settings: View, Player: View>: View {
    @Binding private var section: TerminalApplicationSection
    @State private var readersOpened = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var navigationGlass
    #endif
    private let brand: Brand
    private let actions: Actions
    private let library: Library
    private let readers: Readers
    private let settings: Settings
    private let player: Player
    private let isPlayerVisible: Bool
    public static var accent: Color { Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255) }

    public init(section: Binding<TerminalApplicationSection>, isPlayerVisible: Bool, @ViewBuilder brand: () -> Brand,
                @ViewBuilder actions: () -> Actions, @ViewBuilder library: () -> Library,
                @ViewBuilder readers: () -> Readers, @ViewBuilder settings: () -> Settings,
                @ViewBuilder player: () -> Player) {
        _section = section
        self.isPlayerVisible = isPlayerVisible
        self.brand = brand(); self.actions = actions(); self.library = library()
        self.readers = readers(); self.settings = settings(); self.player = player()
    }

    public var body: some View {
        #if os(iOS)
        NavigationStack {
            iosContent
                .toolbar {
                    if #available(iOS 27.1, *), usesVerticalNavigation {
                        verticalNavigation
                    }
                }
                .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .tint(Self.accent)
        .onChange(of: section) { _, section in if section == .readers { readersOpened = true } }
        #else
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
            pages
                .overlay(alignment: .bottom) { miniPlayer }
        }
        .tint(Self.accent)
        .onChange(of: section) { _, section in if section == .readers { readersOpened = true } }
        #endif
    }

    #if os(iOS)
    private var usesVerticalNavigation: Bool {
        if #available(iOS 27.1, *) { return environment.toolbarVerticalEdge != nil }
        return false
    }

    private var iosContent: some View {
        GeometryReader { geometry in
            let sidebar = !usesVerticalNavigation && horizontalSizeClass == .regular && geometry.size.width >= 1_000
            HStack(spacing: 0) {
                if sidebar {
                    VStack(alignment: .leading, spacing: 24) {
                        brand.padding(.top, 16)
                        VStack(spacing: 8) {
                            ForEach(TerminalApplicationSection.allCases) { destination in
                                Button { section = destination } label: {
                                    Label(destination.title, systemImage: destination.systemImage)
                                        .font(.system(size: 16, weight: .medium))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12)
                                        .foregroundStyle(section == destination ? Self.accent : .secondary)
                                        .background(section == destination ? Self.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(section == destination ? .isSelected : [])
                                .accessibilityIdentifier("section-" + destination.rawValue)
                            }
                        }
                        Spacer()
                        actions.padding(.bottom, 16)
                    }
                    .padding(.horizontal, 16)
                    .frame(width: 192)
                    .background(Self.accent.opacity(0.035))
                    Divider()
                }
                VStack(spacing: 0) {
                    if !sidebar && !usesVerticalNavigation {
                        HStack(spacing: 10) { brand; Spacer(minLength: 0); navigation; actions }
                            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
                        Divider()
                    }
                    pages
                        .safeAreaInset(edge: .bottom, spacing: 0) { miniPlayer }
                }
            }
        }
    }

    @available(iOS 27.1, *)
    private var verticalNavigation: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            VStack(spacing: 4) {
                brand.labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                ForEach(TerminalApplicationSection.allCases) { destination in
                    let selected = section == destination
                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                            section = destination
                        }
                    } label: {
                        Label(destination.title, systemImage: destination.systemImage)
                            .labelStyle(.iconOnly)
                            .font(.system(size: 17, weight: .medium))
                            // HIG default iOS control target; do not let glass
                            // button padding enlarge the vertical rail's items.
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(selected ? Self.accent : .primary)
                    .background {
                        if selected {
                            Capsule()
                                .fill(Color(uiColor: .secondarySystemFill))
                                .matchedGeometryEffect(id: "selection", in: navigationGlass)
                        }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("section-" + destination.rawValue)
                }
                actions
            }
            .padding(4)
            // One optical surface for the entire rail. The selection moves
            // inside it, rather than giving each item its own glass bezel.
            .glassEffect(.clear.interactive(), in: Capsule())
        }
        .sharedBackgroundVisibility(.hidden)
        .axisBehavior(.verticalPreferred)
    }
    #endif

    private var pages: some View {
        ZStack {
            library.applicationPage(visible: section == .library)
            if readersOpened || section == .readers { readers.applicationPage(visible: section == .readers) }
            settings.applicationPage(visible: section == .settings)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var miniPlayer: some View {
        TerminalMiniPlayerHost(isPlayerVisible: isPlayerVisible) { player }
    }

    private var navigation: some View {
        HStack(spacing: 2) {
            ForEach(TerminalApplicationSection.allCases) { destination in
                Button { section = destination } label: {
                    HStack(spacing: 4) {
                        Image(systemName: destination.systemImage)
                        Text(destination.title)
                    }
                        #if os(iOS)
                        .font(.system(size: 15, weight: section == destination ? .semibold : .medium))
                        #else
                        .font(.system(size: 14, weight: section == destination ? .semibold : .medium))
                        #endif
                        .lineLimit(1)
                        #if os(iOS)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 26)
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
