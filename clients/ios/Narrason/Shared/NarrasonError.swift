import Foundation

enum NarrasonError: LocalizedError, Sendable {
    case invalidServerAddress
    case emptyText
    case connectionFailed
    case disconnected
    case service(code: String, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidServerAddress: "Server Address 必须是有效的 ws:// 或 wss:// 地址。"
        case .emptyText: "没有收到可讲述的文字。"
        case .connectionFailed: "无法连接 Narrason Server。"
        case .disconnected: "Narrason Server 连接已断开。"
        case .service(_, let message): message
        }
    }
}

