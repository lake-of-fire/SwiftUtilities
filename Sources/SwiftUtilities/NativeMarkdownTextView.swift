import SwiftUI

/// Lightweight native SwiftUI Markdown renderer backed by `AttributedString`
/// inline parsing and a small block parser for headings, lists, blockquotes,
/// horizontal rules, and paragraphs.
public struct NativeMarkdownTextView: View {
    internal enum Block: Identifiable, Equatable {
        case heading(id: Int, level: Int, text: String)
        case bullet(id: Int, prefix: String, text: String)
        case blockquote(id: Int, text: String)
        case divider(id: Int)
        case paragraph(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .bullet(let id, _, _),
                 .blockquote(let id, _),
                 .divider(let id),
                 .paragraph(let id, _):
                return id
            }
        }
    }

    private let blocks: [Block]

    public init(_ markdown: String) {
        self.blocks = Self.parseBlocks(markdown)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let text):
                    inlineText(text)
                        .font(headingFont(for: level))
                        .padding(.top, level == 1 ? 4 : 6)
                        .accessibilityAddTraits(.isHeader)
                case .bullet(_, let prefix, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(prefix)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(prefix == "•")
                        inlineText(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .blockquote(_, let text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.secondary.opacity(0.4))
                            .frame(width: 3)
                        inlineText(text)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 2)
                case .divider:
                    Divider()
                        .padding(.vertical, 4)
                case .paragraph(_, let text):
                    inlineText(text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Styling

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return .title2.bold()
        case 2: return .title3.bold()
        case 3: return .headline
        default: return .subheadline.bold()
        }
    }

    private func inlineText(_ raw: String) -> some View {
        let textView: Text
        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            textView = Text(attributed)
        } else {
            textView = Text(raw)
        }
        return textView.fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Block Parsing

    private static func parseHeading(_ line: String) -> (Int, String)? {
        var level = 0
        var idx = line.startIndex
        while idx < line.endIndex && line[idx] == "#" && level < 6 {
            level += 1
            idx = line.index(after: idx)
        }
        guard level > 0, idx < line.endIndex, line[idx] == " " else { return nil }
        return (level, String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces))
    }

    private static func parseOrderedListItem(_ line: String) -> (prefix: String, text: String)? {
        guard let dotIndex = line.firstIndex(of: "."),
              dotIndex > line.startIndex,
              line[..<dotIndex].allSatisfy({ $0.isASCII && $0.isNumber }),
              line.index(after: dotIndex) < line.endIndex,
              line[line.index(after: dotIndex)] == " " else {
            return nil
        }
        let prefix = String(line[...dotIndex])
        let text = String(line[line.index(dotIndex, offsetBy: 2)...])
        return (prefix, text)
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3, let first = stripped.first, first == "-" || first == "*" || first == "_" else {
            return false
        }
        return stripped.allSatisfy { $0 == first }
    }

    internal static func parseBlocks(_ markdown: String) -> [Block] {
        var result: [Block] = []
        var paragraphLines: [String] = []
        var quoteLines: [String] = []
        var nextID = 0

        func append(_ makeBlock: (Int) -> Block) {
            result.append(makeBlock(nextID))
            nextID += 1
        }

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            append { .paragraph(id: $0, text: paragraphLines.joined(separator: " ")) }
            paragraphLines.removeAll()
        }

        func flushQuote() {
            guard !quoteLines.isEmpty else { return }
            append { .blockquote(id: $0, text: quoteLines.joined(separator: " ")) }
            quoteLines.removeAll()
        }

        for rawLine in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flushParagraph()
                flushQuote()
                continue
            }
            if line.hasPrefix(">") {
                flushParagraph()
                var stripped = String(line.dropFirst())
                if stripped.hasPrefix(" ") { stripped.removeFirst() }
                if !stripped.isEmpty { quoteLines.append(stripped) }
                continue
            }
            flushQuote()
            if let (level, text) = parseHeading(line) {
                flushParagraph()
                append { .heading(id: $0, level: level, text: text) }
            } else if isHorizontalRule(line) {
                flushParagraph()
                append { .divider(id: $0) }
            } else if line.hasPrefix("* ") || line.hasPrefix("- ") || line.hasPrefix("+ ") {
                flushParagraph()
                append { .bullet(id: $0, prefix: "•", text: String(line.dropFirst(2))) }
            } else if let (prefix, text) = parseOrderedListItem(line) {
                flushParagraph()
                append { .bullet(id: $0, prefix: prefix, text: text) }
            } else {
                paragraphLines.append(line)
            }
        }
        flushParagraph()
        flushQuote()
        return result
    }
}
