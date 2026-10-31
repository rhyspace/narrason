import Foundation

enum NarrasonError: LocalizedError, Sendable {
    case emptyText
    case service(code: String, message: String)
    var errorDescription: String? {
        switch self {
        case .emptyText: "没有收到可讲述的文字。"
        case .service(_, let message): message
        }
    }
}
