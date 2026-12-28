import Foundation

public final class ClipboardStore {
    public private(set) var items: [ClipboardItem]
    public let historyURL: URL
    public let maxItems: Int
    public let maxItemSize: Int

    private let file: JSONStoreFile<[ClipboardItem]>

    public init(
        historyURL: URL = AppPaths.historyURL,
        maxItems: Int = AppConstants.Clipboard.defaultMaxItems,
        maxItemSize: Int = AppConstants.Clipboard.defaultMaxItemSizeBytes
    ) {
        self.historyURL = historyURL
        self.maxItems = maxItems
        self.maxItemSize = maxItemSize
        items = []

        file = JSONStoreFile(url: historyURL)
    }

    var canWrite: Bool {
        file.canWrite
    }

    func requireWritable() throws {
        try file.requireWritable()
    }

    public func load() throws {
        items = try file.load(or: [])
        trimToLimit()
    }

    public func save() throws {
        try file.save(items)
    }

    @discardableResult
    public func add(content: String, sourceBundleID: String?, at date: Date = Date()) throws -> ClipboardItem? {
        try requireWritable()
        guard shouldStore(content: content) else {
            return nil
        }

        let checksum = ClipboardItem.makeChecksum(for: content)
        if let existingIndex = items.firstIndex(where: { $0.checksum == checksum && $0.content == content }) {
            var item = items.remove(at: existingIndex)
            item.sourceBundleID = sourceBundleID ?? item.sourceBundleID
            item.lastUsedAt = date
            item.useCount += AppConstants.Clipboard.useCountIncrement
            items.insert(item, at: AppConstants.Clipboard.mostRecentInsertIndex)
            try save()
            return item
        }

        let item = ClipboardItem(
            content: content,
            sourceBundleID: sourceBundleID,
            createdAt: date,
            lastUsedAt: date,
            useCount: AppConstants.Clipboard.initialUseCount,
            checksum: checksum
        )

        items.insert(item, at: AppConstants.Clipboard.mostRecentInsertIndex)
        trimToLimit()
        try save()
        return item
    }

    @discardableResult
    public func markUsed(id: UUID, at date: Date = Date()) throws -> ClipboardItem? {
        try requireWritable()
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return nil
        }

        var item = items.remove(at: index)
        item.lastUsedAt = date
        item.useCount += AppConstants.Clipboard.useCountIncrement
        items.insert(item, at: AppConstants.Clipboard.mostRecentInsertIndex)
        try save()
        return item
    }

    public func search(_ query: String) -> [ClipboardItem] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedQuery.isEmpty else {
            return items
        }

        return items.filter { item in
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            return item.content.range(of: normalizedQuery, options: options) != nil
                || item.sourceBundleID?.range(of: normalizedQuery, options: options) != nil
        }
    }

    public func clear() throws {
        try requireWritable()
        items.removeAll()
        try save()
    }

    public func delete(id: UUID) throws {
        try requireWritable()
        items.removeAll { $0.id == id }
        try save()
    }

    private func shouldStore(content: String) -> Bool {
        guard !content.isEmpty else {
            return false
        }

        return Data(content.utf8).count <= maxItemSize
    }

    private func trimToLimit() {
        guard items.count > maxItems else {
            return
        }

        items.removeSubrange(maxItems ..< items.count)
    }
}
