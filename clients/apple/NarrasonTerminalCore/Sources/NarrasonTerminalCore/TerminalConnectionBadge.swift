import SwiftUI

/// Both Apple hosts map their service lifecycle to these same three states.
public enum TerminalConnectionStatus {
    case connected, checking, disconnected

    public var color: Color {
        switch self {
        case .connected: .green
        case .checking: .orange
        case .disconnected: .red
        }
    }
}

public struct TerminalConnectionBadge: View {
    private let status: TerminalConnectionStatus
    public init(status: TerminalConnectionStatus) { self.status = status }

    public var body: some View {
        Circle().fill(status.color)
            .frame(width: 9, height: 9)
            .overlay(Circle().strokeBorder(.background, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// A compact brand adapts by omitting its name before squeezing navigation labels.
public struct TerminalApplicationBrand: View {
    private let status: TerminalConnectionStatus
    private let description: String
    public init(status: TerminalConnectionStatus, description: String) {
        self.status = status; self.description = description
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            Label {
                Text("Narrason").font(.system(size: 17, weight: .bold)).fixedSize()
            } icon: {
                mark
            }
            mark
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Narrason")
        .accessibilityValue(description)
        .help(description)
    }

    private var mark: some View {
        TerminalPersonaAvatar(avatar: .appIcon, size: 30)
            .overlay(alignment: .bottomTrailing) { TerminalConnectionBadge(status: status).offset(x: 2, y: 2) }
    }
}
