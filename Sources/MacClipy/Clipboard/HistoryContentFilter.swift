import Foundation

enum HistoryContentFilter: CaseIterable {
    case all, url, email, phone, image

    var title: String {
        switch self {
        case .all: L10n.tr("history.kind.all")
        case .url: L10n.tr("history.kind.url")
        case .email: L10n.tr("history.kind.email")
        case .phone: L10n.tr("history.kind.phone")
        case .image: L10n.tr("history.kind.image")
        }
    }

    func matches(_ item: ClipboardItem) -> Bool {
        if self == .all { return true }
        if self == .image { return item.image != nil }
        guard item.image == nil else { return false }
        let text = item.content
        switch self {
        case .url:
            guard text.contains(".") || text.contains("://"), let links = Self.links else { return false }
            return links.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains {
                guard let scheme = $0.url?.scheme?.lowercased() else { return false }
                return ["http", "https", "ftp"].contains(scheme)
            }
        case .email:
            return text.contains("@") && Self.emails.containsMatch(in: text)
        case .phone:
            guard text.rangeOfCharacter(from: .decimalDigits) != nil else { return false }
            let normalized = text.folding(options: .widthInsensitive, locale: nil)
            return Self.phones.containsMatch(in: normalized)
        default:
            return false
        }
    }

    /// 一致した部分だけを抜き出さず、検索にも貼り付けにも元の本文を使う。
    private static let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let emails = try? NSRegularExpression(
        pattern: #"(?i)(?<![a-z0-9._%+-])[a-z0-9._%+-]{1,64}@[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,63}(?![a-z0-9-])"#
    )
    /// 国内の固定・携帯・フリーダイヤルと国番号付き表記。日付やURLの一部を拾わない。
    private static let phones = try? NSRegularExpression(
        pattern: #"(?<![a-zA-Z0-9_/@=+?-])(?:\(?0[1-9](?:[ \t().‐‑−\u30fc–-]{0,3}[0-9]){8,9}"#
            + #"|\+[1-9](?:[ \t().‐‑−\u30fc–-]{0,3}[0-9]){7,14})(?![a-zA-Z0-9_@-])"#
    )
}

private extension NSRegularExpression? {
    func containsMatch(in text: String) -> Bool {
        self?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
