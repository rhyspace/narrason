import Foundation
import CoreGraphics
import CoreText

@main enum ShareHandoffTests {
    static func expectFailure(_ body: () throws -> Void) {
        do { try body(); fatalError("Expected rejection") } catch { }
    }
    static func main() throws {
        let pdf = makePDF()
        for action in [SharedNarrationDocument.Action.narrate, .listenLater] {
            let original = try SharedNarrationDocument(action: action, content: .file(data: pdf, filename: "acceptance.pdf"))
            let encoded = try original.encoded()
            assert(encoded.starts(with: Data("bplist".utf8)))
            let decoded = try SharedNarrationDocument.decode(encoded)
            assert(decoded.action == action)
            guard case .file(let data, let filename) = decoded.content else { fatalError("File lost") }
            assert(data == pdf && filename == "acceptance.pdf")
        }
        let text = "# 分享测试\n\n正文与链接 https://example.com/原样保留"
        let textDocument = try SharedNarrationDocument(action: .listenLater, content: .text(text))
        guard case .text(let restored) = try SharedNarrationDocument.decode(textDocument.encoded()).content else { fatalError("Text lost") }
        assert(text == restored)
        expectFailure { _ = try SharedNarrationDocument.decode(Data("broken".utf8)) }
        expectFailure { _ = try SharedNarrationDocument(action: .narrate, content: .file(data: Data(), filename: "test.pdf")) }
        expectFailure { _ = try SharedNarrationDocument(action: .narrate, content: .file(data: Data([1]), filename: "../test.pdf")) }
        expectFailure { _ = try SharedNarrationDocument(action: .narrate, content: .text("  \n")) }
        expectFailure { _ = try SharedNarrationDocument(action: .narrate, content: .text(String(repeating: "字", count: 200_001))) }
        expectFailure { _ = try SharedNarrationDocument(action: .narrate, content: .file(data: Data(count: SharedNarrationDocument.maximumFileBytes + 1), filename: "large.pdf")) }
        var plist = try PropertyListSerialization.propertyList(from: textDocument.encoded(), format: nil) as! [String: Any]
        plist["version"] = 999
        expectFailure { _ = try SharedNarrationDocument.decode(PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).absoluteURL
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try pdf.write(to: root.appendingPathComponent("acceptance.pdf"))
        let raw = try SharedNarrationDocument.read(at: root.appendingPathComponent("acceptance.pdf"), allowSourceFile: true)
        assert(raw.action == .narrate)
        guard case .file(let rawData, _) = raw.content else { fatalError("Raw PDF lost") }
        assert(rawData == pdf)
        expectFailure { _ = try SharedNarrationDocument.read(at: root.appendingPathComponent("acceptance.pdf")) }
        for action in [SharedNarrationDocument.Action.narrate, .listenLater] {
            let document = try SharedNarrationDocument(action: action, content: .file(data: pdf, filename: "acceptance.pdf"))
            let url = root.appendingPathComponent(action.rawValue + ".narrasoninput")
            try document.encoded().write(to: url)
            _ = try SharedNarrationDocument.read(at: url)
        }
        let invalidPDF = try SharedNarrationDocument(action: .narrate, content: .file(data: Data([1, 2, 3]), filename: "invalid.pdf"))
        try invalidPDF.encoded().write(to: root.appendingPathComponent("invalid-pdf.narrasoninput"))
        print("PASS: binary file/text handoff, both actions, version, malformed input, file/text limits, path validation, coordinated read")
    }
    static func makePDF() -> Data {
        let bytes = NSMutableData()
        var bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = CGContext(consumer: CGDataConsumer(data: bytes)!, mediaBox: &bounds, nil)!
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 48, y: 760)
        let string = NSAttributedString(string: "Narrason PDF handoff acceptance", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 16, nil)
        ])
        CTLineDraw(CTLineCreateWithAttributedString(string), context)
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }
}
