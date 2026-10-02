import Foundation

/// The application destinations shared by Apple clients. Platform adapters own presentation.
public enum TerminalApplicationSection: String, CaseIterable, Identifiable, Sendable {
    case library
    case readers
    case settings

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .library: "播客库"
        case .readers: "朗读者"
        case .settings: "设置项"
        }
    }

    public var systemImage: String {
        switch self {
        case .library: "square.stack"
        case .readers: "person.2"
        case .settings: "gearshape"
        }
    }
}
