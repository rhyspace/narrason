import Foundation
import NarrasonTerminalCore
import Vision
import PDFKit
import ImageIO
import UniformTypeIdentifiers

/// Apple-only file conversion. Text PDFs never need a model to read their text layer.
/// Process scanned pages sequentially so a long document does not retain every bitmap.
actor LocalDocumentReader {
    public init() {}

    public func text(data: Data, filename: String,
                     isCurrent: @Sendable () async -> Bool = { true }) async throws -> String {
        guard !data.isEmpty, data.count <= 10 * 1024 * 1024 else { throw failure("文件为空或超过 10 MB。") }
        let suffix = (filename as NSString).pathExtension.lowercased()
        if suffix == "txt" || suffix == "md" {
            guard let text = String(data: data, encoding: .utf8) else { throw failure("文字文件需要使用 UTF-8 编码。") }
            return try checked(text)
        }
        if suffix == "pdf" {
            guard let document = PDFDocument(data: data), !document.isLocked else { throw failure("PDF 无法读取或需要密码。") }
            guard (1...50).contains(document.pageCount) else { throw failure("PDF 需要包含 1 至 50 页。") }
            var parts: [String] = []
            var count = 0
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                guard await isCurrent() else { throw CancellationError() }
                guard let page = document.page(at: index) else { throw failure("无法读取 PDF 第 \(index + 1) 页。") }
                let existing = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let text: String
                if existing.contains(where: { $0.isLetter || $0.isNumber }) {
                    text = existing
                } else {
                    let image = try render(page)
                    text = try recognize(jpeg: image)
                }
                count += text.count + 2
                guard count <= 200_000 else { throw failure("文件正文超过 200,000 字，请拆分文件。") }
                if !text.isEmpty { parts.append(text) }
            }
            return try checked(parts.joined(separator: "\n\n"))
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), let contentType = UTType(type as String),
              contentType.conforms(to: .image), CGImageSourceGetCount(source) == 1,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048
              ] as CFDictionary) else { throw failure("暂支持 PDF、UTF-8 TXT / Markdown 和单张静态图片。") }
        return try checked(recognize(jpeg: jpeg(image)))
    }

    private func recognize(jpeg: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(data: jpeg).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    }

    private func render(_ page: PDFPage) throws -> Data {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { throw failure("PDF 页面尺寸无效。") }
        let scale = 2048 / max(bounds.width, bounds.height)
        let width = max(1, Int(bounds.width * scale)), height = max(1, Int(bounds.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw failure("PDF 页面转图片失败。") }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        page.draw(with: .mediaBox, to: context)
        guard let image = context.makeImage() else { throw failure("PDF 页面转图片失败。") }
        return try jpeg(image)
    }

    private func jpeg(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { throw failure("图片编码失败。") }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.9,
            kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1)
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw failure("图片编码失败。") }
        return bytes as Data
    }

    private func checked(_ value: String) throws -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw failure("没有提取到可朗读的文字。") }
        guard text.count <= 200_000 else { throw failure("文件正文超过 200,000 字，请拆分文件。") }
        return text
    }
    private func failure(_ message: String) -> NarrasonTerminalError { .service(message) }
}
