import Defaults
import Foundation

public enum HistoryRetention: Int, CaseIterable {
    case oneDay = 1
    case week = 7
    case thirtyDays = 30
    case ninetyDays = 90
    case halfYear = 180
    case unlimited = 0

    var title: String {
        switch self {
        case .unlimited: L10n.tr("history.retention.unlimited")
        case .oneDay: L10n.tr("history.retention.oneDay")
        default: L10n.tr("history.retention.days", rawValue)
        }
    }

    func expiry(of item: ClipboardItem) -> Date? {
        guard self != .unlimited else { return nil }
        return item.copiedAt.addingTimeInterval(TimeInterval(rawValue) * 86400)
    }

    func hasExpired(_ item: ClipboardItem, at date: Date) -> Bool {
        guard let expiry = expiry(of: item) else { return false }
        return expiry <= date
    }

    static var saved: Self {
        Self(rawValue: Defaults[.historyRetentionDays]) ?? .unlimited
    }
}

extension Defaults.Keys {
    static let historyRetentionDays = Key<Int>("historyRetentionDays", default: 0)
    static let captureImages = Key<Bool>("captureImages", default: true)
}
