import Foundation

enum MonthlyMessageText {
    static func withLinks(_ message: String) -> AttributedString {
        var text = AttributedString(message)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return text
        }
        let fullRange = NSRange(message.startIndex ..< message.endIndex, in: message)
        for match in detector.matches(in: message, range: fullRange) {
            // 本文の見た目を保ち、Web以外のURLで外部アプリを起動しない。
            guard let url = match.url,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let stringRange = Range(match.range, in: message),
                  let lowerBound = AttributedString.Index(stringRange.lowerBound, within: text),
                  let upperBound = AttributedString.Index(stringRange.upperBound, within: text)
            else { continue }
            text[lowerBound ..< upperBound].link = url
        }
        return text
    }
}

extension MonthlyMessageText {
    enum Kind: Equatable {
        case body, heading(Int), quote, list(String), code, space
    }

    struct Block: Equatable {
        let kind: Kind
        let text: AttributedString
    }

    static func inlineMarkdown(_ message: String) -> AttributedString {
        var text = (try? AttributedString(markdown: message, options: .init(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        ))) ?? AttributedString(message)
        // Markdownに書かれた任意スキームのリンクは有効にしない。
        for run in text.runs {
            if let url = run.link, !["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                text[run.range].link = nil
            }
        }
        let plain = String(text.characters)
        let detected = withLinks(plain)
        for run in detected.runs {
            guard let url = run.link,
                  let start = String.Index(run.range.lowerBound, within: plain),
                  let end = String.Index(run.range.upperBound, within: plain),
                  let lower = AttributedString.Index(start, within: text),
                  let upper = AttributedString.Index(end, within: text),
                  text[lower ..< upper].runs.allSatisfy({
                      $0.link == nil && $0.inlinePresentationIntent?.contains(.code) != true
                  })
            else { continue }
            text[lower ..< upper].link = url
        }
        return text
    }

    static func markdownBlocks(_ message: String) -> [Block] {
        var blocks: [Block] = []
        var fence: String?
        var code: [String] = []
        for line in message.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let activeFence = fence {
                if trimmed.hasPrefix(activeFence) {
                    blocks.append(Block(kind: .code, text: AttributedString(code.joined(separator: "\n"))))
                    code = []
                    fence = nil
                } else {
                    code.append(line)
                }
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
            } else if trimmed.isEmpty {
                blocks.append(Block(kind: .space, text: AttributedString("")))
            } else if let range = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                let level = trimmed[range].prefix(while: { $0 == "#" }).count
                blocks.append(Block(kind: .heading(level), text: inlineMarkdown(String(trimmed[range.upperBound...]))))
            } else if trimmed.hasPrefix("> ") {
                blocks.append(Block(kind: .quote, text: inlineMarkdown(String(trimmed.dropFirst(2)))))
            } else if let range = trimmed.range(of: #"^[-*+]\s+"#, options: .regularExpression) {
                blocks.append(Block(kind: .list("•"), text: inlineMarkdown(String(trimmed[range.upperBound...]))))
            } else if let range = trimmed.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                blocks.append(Block(
                    kind: .list(String(trimmed[range]).trimmingCharacters(in: .whitespaces)),
                    text: inlineMarkdown(String(trimmed[range.upperBound...]))
                ))
            } else {
                blocks.append(Block(kind: .body, text: inlineMarkdown(line)))
            }
        }
        if fence != nil {
            blocks.append(Block(kind: .code, text: AttributedString(code.joined(separator: "\n"))))
        }
        return blocks
    }
}
