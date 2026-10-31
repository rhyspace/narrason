import SwiftUI

struct MarkdownDocumentView: View {
    let markdown: String

    private var blocks: [MarkdownBlock] {
        MarkdownDocumentParser.blocks(from: markdown)
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(blocks) { block in
                MarkdownBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        Group {
            switch block.kind {
            case let .heading(level, text):
                MarkdownInlineText(text)
                    .font(headingFont(for: level))
                    .padding(.top, level <= 2 ? 8 : 0)
            case let .paragraph(text):
                MarkdownInlineText(text)
                    .font(.body)
                    .lineSpacing(7)
            case let .list(items):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text(item.marker)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(LibraryTheme.accent)
                                .frame(minWidth: item.isOrdered ? 22 : 12, alignment: .trailing)
                            MarkdownInlineText(item.text)
                                .font(.body)
                                .lineSpacing(5)
                        }
                        .padding(.leading, CGFloat(item.indentation) * 14)
                    }
                }
            case let .quote(text):
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LibraryTheme.accent)
                        .frame(width: 3)
                    MarkdownInlineText(text)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineSpacing(6)
                }
                .padding(.vertical, 4)
                .padding(.leading, 2)
            case let .code(source, language):
                VStack(alignment: .leading, spacing: 8) {
                    if let language, !language.isEmpty {
                        Text(language.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(source)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding(14)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            case .divider:
                Rectangle()
                    .fill(LibraryTheme.accent.opacity(0.18))
                    .frame(height: 1)
                    .padding(.vertical, 7)
            case let .table(headers, rows):
                MarkdownTable(headers: headers, rows: rows)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .subheadline.weight(.semibold)
        }
    }
}

private struct MarkdownTable: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                tableRow(headers, header: true)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider()
                    tableRow(row, header: false)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(LibraryTheme.accent.opacity(0.12), lineWidth: 1)
            }
        }
    }

    private func tableRow(_ cells: [String], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                MarkdownInlineText(cell)
                    .font(header ? .subheadline.weight(.semibold) : .subheadline)
                    .frame(minWidth: 116, maxWidth: 180, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(header ? LibraryTheme.accent.opacity(0.08) : .clear)
                if index < cells.count - 1 {
                    Divider().frame(minHeight: 40)
                }
            }
        }
    }
}

private struct MarkdownInlineText: View {
    let source: String

    init(_ source: String) {
        self.source = source
    }

    private var attributed: AttributedString {
        (try? AttributedString(markdown: source)) ?? AttributedString(source)
    }

    var body: some View {
        Text(attributed)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownBlock: Identifiable {
    enum Kind {
        case heading(level: Int, text: String)
        case paragraph(String)
        case list([MarkdownListItem])
        case quote(String)
        case code(source: String, language: String?)
        case divider
        case table(headers: [String], rows: [[String]])
    }

    let id: Int
    let kind: Kind
}

private struct MarkdownListItem: Identifiable {
    let id: Int
    let marker: String
    let text: String
    let indentation: Int
    let isOrdered: Bool
}

private enum MarkdownDocumentParser {
    static func blocks(from markdown: String) -> [MarkdownBlock] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var result: [MarkdownBlock] = []
        var index = 0

        func append(_ kind: MarkdownBlock.Kind) {
            result.append(MarkdownBlock(id: result.count, kind: kind))
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }

            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                index += 1
                var code: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                append(.code(source: code.joined(separator: "\n"), language: language.isEmpty ? nil : language))
                continue
            }

            if let heading = heading(in: trimmed) {
                append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isDivider(trimmed) {
                append(.divider)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    quote.append(String(candidate.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                append(.quote(quote.joined(separator: "\n")))
                continue
            }

            if isTableStart(lines, at: index) {
                let headers = tableCells(in: lines[index])
                index += 2 // Skip the separator row.
                var rows: [[String]] = []
                while index < lines.count, lines[index].contains("|"), !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(tableCells(in: lines[index]))
                    index += 1
                }
                append(.table(headers: headers, rows: rows))
                continue
            }

            if listItem(in: line, id: 0) != nil {
                var items: [MarkdownListItem] = []
                while index < lines.count, let item = listItem(in: lines[index], id: items.count) {
                    items.append(item)
                    index += 1
                }
                append(.list(items))
                continue
            }

            var paragraph: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                if candidateTrimmed.isEmpty || (!paragraph.isEmpty && startsNewBlock(lines, at: index)) {
                    break
                }
                paragraph.append(candidate)
                index += 1
            }
            append(.paragraph(paragraph.joined(separator: "\n")))
        }
        return result.isEmpty ? [MarkdownBlock(id: 0, kind: .paragraph(markdown))] : result
    }

    private static func startsNewBlock(_ lines: [String], at index: Int) -> Bool {
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("```")
            || heading(in: trimmed) != nil
            || isDivider(trimmed)
            || trimmed.hasPrefix(">")
            || isTableStart(lines, at: index)
            || listItem(in: lines[index], id: 0) != nil
    }

    private static func heading(in line: String) -> (level: Int, text: String)? {
        let count = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(count) else { return nil }
        let afterHashes = line.dropFirst(count)
        guard afterHashes.first == " " else { return nil }
        return (count, afterHashes.dropFirst().trimmingCharacters(in: .whitespaces))
    }

    private static func isDivider(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        return stripped.count >= 3 && Set(stripped).count == 1 && ["-", "*", "_"].contains(stripped.first)
    }

    private static func isTableStart(_ lines: [String], at index: Int) -> Bool {
        guard index + 1 < lines.count, lines[index].contains("|") else { return false }
        let separator = lines[index + 1]
            .replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
        return !separator.isEmpty && Set(separator) == ["-"]
    }

    private static func tableCells(in line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|") { row.removeLast() }
        return row.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func listItem(in line: String, id: Int) -> MarkdownListItem? {
        let indentation = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let content = line.trimmingCharacters(in: .whitespaces)
        if let marker = content.first, ["-", "*", "+"].contains(marker), content.dropFirst().first == " " {
            return MarkdownListItem(
                id: id,
                marker: "•",
                text: String(content.dropFirst(2)),
                indentation: indentation / 2,
                isOrdered: false
            )
        }
        guard let dot = content.firstIndex(of: "."), dot > content.startIndex else { return nil }
        let number = content[..<dot]
        guard number.allSatisfy(\.isNumber) else { return nil }
        let afterDot = content.index(after: dot)
        guard afterDot < content.endIndex, content[afterDot] == " " else { return nil }
        return MarkdownListItem(
            id: id,
            marker: "\(number).",
            text: String(content[content.index(after: afterDot)...]),
            indentation: indentation / 2,
            isOrdered: true
        )
    }
}
