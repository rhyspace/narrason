import Foundation

enum SharedTextActionError: LocalizedError {
    case requiresApp
    case noText
    case linkNotSupported
    case multipleLinks
    case multipleFiles
    case fileTooLarge
    case fileNotSupported
    case tooLong

    var errorDescription: String? {
        switch self {
        case .requiresApp: "请打开 Narrason 后重试。"
        case .noText: "没有收到可处理的文字。请选中文字后再分享。"
        case .linkNotSupported: "只支持 HTTP / HTTPS 网页链接。"
        case .multipleLinks: "请一次分享一个网页链接。"
        case .multipleFiles: "请一次分享一个文件。"
        case .fileTooLarge: "文件为空或超过 10 MB。"
        case .fileNotSupported: "暂支持 PDF、UTF-8 TXT / Markdown 和单张静态图片。"
        case .tooLong: "文字超过 200,000 字，请分段分享。"
        }
    }
}
