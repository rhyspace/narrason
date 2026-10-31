import Foundation

/// SSE framing independent of network chunk boundaries, preserving blank lines.
struct NativeSSEParser {
    private var line = Data()
    private var fields: [String] = []
    private var eventBytes = 0
    private var afterCR = false
    private let limit = 4 * 1024 * 1024

    mutating func append(_ byte: UInt8) throws -> String? {
        if afterCR {
            afterCR = false
            if byte == 10 { return nil }
        }
        if byte == 13 || byte == 10 {
            afterCR = byte == 13
            return try consumeLine()
        }
        line.append(byte)
        guard line.count + eventBytes <= limit else { throw NativeProviderFailure(code: "TextStreamEventTooLarge") }
        return nil
    }

    mutating func finish() throws -> String? {
        if !line.isEmpty { _ = try consumeLine() }
        return dispatch()
    }

    private mutating func consumeLine() throws -> String? {
        defer { line.removeAll(keepingCapacity: true) }
        if line.isEmpty { return dispatch() }
        guard let text = String(data: line, encoding: .utf8) else { throw NativeProviderFailure(code: "InvalidTextStreamEncoding") }
        if text.hasPrefix("data:") {
            var data = text.dropFirst(5)
            if data.first == " " { data = data.dropFirst() }
            eventBytes += line.count
            fields.append(String(data))
        }
        return nil
    }

    private mutating func dispatch() -> String? {
        defer { fields.removeAll(keepingCapacity: true); eventBytes = 0 }
        return fields.isEmpty ? nil : fields.joined(separator: "\n")
    }
}
