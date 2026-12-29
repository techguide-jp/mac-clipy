import CryptoKit
import Foundation

public struct ClipboardItem: Codable, Equatable, Identifiable {
    public var id: UUID
    public var content: String
    public var sourceBundleID: String?
    public var createdAt: Date
    public var lastUsedAt: Date
    public var useCount: Int
    public var checksum: String
    // v0.1.19 以前の履歴には存在しない。再貼り付けで保存期間を延長しない。
    var lastCopiedAt: Date?
    var image: ClipboardImage?

    var copiedAt: Date {
        lastCopiedAt ?? createdAt
    }

    public init(
        id: UUID = UUID(),
        content: String,
        sourceBundleID: String?,
        createdAt: Date = Date(),
        lastUsedAt: Date = Date(),
        useCount: Int = AppConstants.Clipboard.initialUseCount,
        checksum: String? = nil
    ) {
        self.id = id
        self.content = content
        self.sourceBundleID = sourceBundleID
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.useCount = useCount
        self.checksum = checksum ?? Self.makeChecksum(for: content)
    }

    public static func makeChecksum(for content: String) -> String {
        let digest = SHA256.hash(data: Data(content.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public var menuTitle: String {
        if let image {
            return L10n.tr("history.image.title", image.width, image.height)
        }
        let collapsed = content
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        if collapsed.count <= AppConstants.Clipboard.menuTitleCharacterLimit {
            return collapsed.isEmpty ? L10n.tr("clipboard.emptyWhitespace") : collapsed
        }

        let index = collapsed.index(collapsed.startIndex, offsetBy: AppConstants.Clipboard.menuTitleCharacterLimit)
        return String(collapsed[..<index]) + "..."
    }
}
