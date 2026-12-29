import Foundation

public final class ClipboardStore {
    public private(set) var items: [ClipboardItem] = []
    public let historyURL: URL
    public let maxItems: Int
    public let maxItemSize: Int
    private(set) var retention: HistoryRetention

    private let file: JSONStoreFile<[ClipboardItem]>
    private let imageBudget: Int
    private var nextExpiration: Date?

    public init(
        historyURL: URL = AppPaths.historyURL,
        maxItems: Int = AppConstants.Clipboard.defaultMaxItems,
        maxItemSize: Int = AppConstants.Clipboard.defaultMaxItemSizeBytes,
        retention: HistoryRetention = .unlimited,
        imageBudget: Int = AppConstants.Clipboard.maxTotalImageBytes
    ) {
        self.historyURL = historyURL
        self.maxItems = maxItems
        self.maxItemSize = maxItemSize
        self.retention = retention
        self.imageBudget = imageBudget
        file = JSONStoreFile(url: historyURL)
    }

    var canWrite: Bool {
        file.canWrite
    }

    public func load() throws {
        items = try file.load(or: [])
        let kept = limited(items, at: Date(), retention: retention)
        if kept.count != items.count {
            try commit(kept)
        } else {
            updateNextExpiration()
        }
    }

    public func save() throws {
        try file.save(items)
    }

    func setRetention(_ newValue: HistoryRetention, at date: Date = Date()) throws {
        try file.requireWritable()
        let kept = limited(items, at: date, retention: newValue)
        if kept.count != items.count { try commit(kept) }
        retention = newValue
        updateNextExpiration()
    }

    @discardableResult
    func purgeExpired(at date: Date = Date()) throws -> Bool {
        guard let nextExpiration, nextExpiration <= date else { return false }
        try commit(items.filter { !retention.hasExpired($0, at: date) })
        return true
    }

    @discardableResult
    public func add(content: String, sourceBundleID: String?, at date: Date = Date()) throws -> ClipboardItem? {
        try file.requireWritable()
        guard !content.isEmpty, content.utf8.count <= maxItemSize else { return nil }
        let checksum = ClipboardItem.makeChecksum(for: content)
        let previous = items.first { $0.image == nil && $0.checksum == checksum && $0.content == content }
        let item = previous ?? ClipboardItem(
            content: content, sourceBundleID: sourceBundleID, createdAt: date, lastUsedAt: date, checksum: checksum
        )
        return try record(item, previous: previous != nil, sourceBundleID: sourceBundleID, at: date)
    }

    @discardableResult
    func addImage(_ data: Data, sourceBundleID: String?, at date: Date = Date()) throws -> ClipboardItem? {
        try file.requireWritable()
        guard data.count <= imageBudget, maxItems > 0, let image = ClipboardImage(data: data) else { return nil }
        let checksum = ClipboardImage.checksum(data)
        let previous = items.first { $0.image != nil && $0.checksum == checksum }
        var item = previous ?? ClipboardItem(
            content: "", sourceBundleID: sourceBundleID, createdAt: date, lastUsedAt: date, checksum: checksum
        )
        item.image = image
        guard let url = imageURL(for: item) else { return nil }
        try AppPaths.ensureParentDirectory(for: url)
        // 画像の保存が成功してからJSONを更新する。JSONの保存に失敗したら新しい画像だけを取り除く。
        try data.write(to: url, options: .atomic)
        do {
            return try record(item, previous: previous != nil, sourceBundleID: sourceBundleID, at: date)
        } catch {
            if previous == nil { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }

    func imageURL(for item: ClipboardItem) -> URL? {
        guard let image = item.image else { return nil }
        return historyURL.deletingPathExtension().appendingPathExtension("images")
            .appendingPathComponent(item.id.uuidString).appendingPathExtension(image.format.rawValue)
    }

    func imageData(for item: ClipboardItem) throws -> Data {
        guard let url = imageURL(for: item), let image = item.image,
              (1 ... AppConstants.Clipboard.maxImageBytes).contains(image.byteCount),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size == image.byteCount,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              ClipboardImage.checksum(data) == item.checksum else { throw ClipboardImageError.unreadable }
        return data
    }

    @discardableResult
    public func markUsed(id: UUID, at date: Date = Date()) throws -> ClipboardItem? {
        try file.requireWritable()
        guard var item = items.first(where: { $0.id == id }) else { return nil }
        item.lastUsedAt = date
        item.useCount += AppConstants.Clipboard.useCountIncrement
        try commit([item] + items.filter { $0.id != id })
        return item
    }

    public func search(_ query: String) -> [ClipboardItem] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedQuery.isEmpty else { return items }
        return items.filter { item in
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            let text = item.image == nil ? item.content : item.menuTitle
            return text.range(of: normalizedQuery, options: options) != nil
                || item.sourceBundleID?.range(of: normalizedQuery, options: options) != nil
        }
    }

    public func clear() throws {
        try commit([])
    }

    public func delete(id: UUID) throws {
        try commit(items.filter { $0.id != id })
    }

    private func record(_ original: ClipboardItem, previous: Bool, sourceBundleID: String?, at date: Date) throws -> ClipboardItem {
        var item = original
        if previous {
            item.lastCopiedAt = date
            item.lastUsedAt = date
            item.useCount += AppConstants.Clipboard.useCountIncrement
            item.sourceBundleID = sourceBundleID ?? item.sourceBundleID
        }
        let reordered = [item] + items.filter { $0.id != item.id }
        try commit(limited(reordered, at: date, retention: retention))
        return item
    }

    private func limited(_ candidates: [ClipboardItem], at date: Date, retention: HistoryRetention) -> [ClipboardItem] {
        var remaining = imageBudget
        var kept: [ClipboardItem] = []
        for item in candidates where !retention.hasExpired(item, at: date) {
            if kept.count >= maxItems { break }
            if let image = item.image {
                guard image.byteCount > 0, image.byteCount <= remaining else { continue }
                remaining -= image.byteCount
            }
            kept.append(item)
        }
        return kept
    }

    private func updateNextExpiration() {
        nextExpiration = items.compactMap { retention.expiry(of: $0) }.min()
    }

    private func commit(_ updated: [ClipboardItem]) throws {
        try file.save(updated)
        let kept = Set(updated.map(\.id))
        let removed = items.filter { $0.image != nil && !kept.contains($0.id) }
        items = updated
        updateNextExpiration()
        // JSON更新前に消すと保存失敗時に既存の履歴から画像が失われる。
        for item in removed {
            guard let url = imageURL(for: item) else { continue }
            do {
                try FileManager.default.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                NSLog("MacClipy failed to remove an image: \(error.localizedDescription)")
            }
        }
    }
}
