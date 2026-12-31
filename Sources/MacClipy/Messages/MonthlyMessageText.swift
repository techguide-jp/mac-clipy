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
