import AppKit
import Foundation

@MainActor
public final class ClipboardMonitor {
    public private(set) var isPaused = false

    private let pasteboard: NSPasteboard
    private let store: ClipboardStore
    private let excludedBundleIdentifiers: () -> [String]
    private let shouldCaptureImages: () -> Bool
    private let onChange: () -> Void

    private var timer: Timer?
    private var lastChangeCount: Int
    private var activeBundleID: String?

    public init(
        store: ClipboardStore,
        excludedBundleIdentifiers: @escaping () -> [String],
        pasteboard: NSPasteboard = .general,
        shouldCaptureImages: @escaping () -> Bool = { true },
        onChange: @escaping () -> Void
    ) {
        self.store = store
        self.excludedBundleIdentifiers = excludedBundleIdentifiers
        self.pasteboard = pasteboard
        self.shouldCaptureImages = shouldCaptureImages
        self.onChange = onChange
        lastChangeCount = pasteboard.changeCount
    }

    public func start() {
        stop()
        activeBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        lastChangeCount = pasteboard.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: AppConstants.ClipboardMonitor.pollingInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func setPaused(_ paused: Bool) {
        if isPaused, !paused {
            // 停止中にタイマーが一度も動かなくても、再開前のコピーは取り込まない。
            lastChangeCount = pasteboard.changeCount
        }
        isPaused = paused
    }

    func applicationDidActivate(bundleIdentifier: String?) {
        defer { activeBundleID = bundleIdentifier }
        // 次の監視より先に除外アプリを離れても、その間のコピーを移動先の履歴にしない。
        if activeBundleID != bundleIdentifier, isExcluded(activeBundleID, in: excludedBundleIdentifiers()) {
            lastChangeCount = pasteboard.changeCount
        }
    }

    @discardableResult
    public func copyToPasteboard(_ item: ClipboardItem) throws -> ClipboardItem {
        // 履歴ファイルを保護中でも、正常なお気に入りの貼り付けは使える。
        let stagedImage = try item.image.map { image in
            let data = try store.imageData(for: item)
            let value = NSPasteboardItem()
            guard value.setData(data, forType: image.format.pasteboardType) else { throw ClipboardImageError.cannotCopy }
            return value
        }
        let updatedItem = store.canWrite ? try store.markUsed(id: item.id) ?? item : item
        if let stagedImage {
            pasteboard.clearContents()
            guard pasteboard.writeObjects([stagedImage]) else { throw ClipboardImageError.cannotCopy }
            lastChangeCount = pasteboard.changeCount
        } else {
            writeToPasteboard(updatedItem.content)
        }
        onChange()
        return updatedItem
    }

    public func copyTextToPasteboard(_ content: String) {
        writeToPasteboard(content)
    }

    @discardableResult
    public func captureCurrentPasteboardIfNeeded(sourceBundleID: String?) -> Bool {
        poll(sourceBundleID: sourceBundleID)
    }

    @discardableResult
    private func poll() -> Bool {
        poll(sourceBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    @discardableResult
    private func poll(sourceBundleID: String?) -> Bool {
        purgeExpired()
        guard !isPaused, store.canWrite else {
            return false
        }

        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else {
            return false
        }

        lastChangeCount = changeCount

        let policy = ClipboardCapturePolicy(
            excludedBundleIdentifiers: excludedBundleIdentifiers(),
            maxItemSize: store.maxItemSize
        )
        // 切り替え通知よりショートカットが先に届く場合も、直前の除外アプリを考慮する。
        guard let sourceBundleID,
              !isExcluded(activeBundleID, in: policy.excludedBundleIdentifiers),
              !isExcluded(sourceBundleID, in: policy.excludedBundleIdentifiers),
              canReadItems(excluding: policy.excludedBundleIdentifiers) else {
            return false
        }

        do {
            if shouldCaptureImages(), sourceBundleID == "com.apple.finder",
               let items = pasteboard.pasteboardItems, items.count == 1,
               let item = items.first, let value = item.string(forType: .fileURL),
               let url = URL(string: value), let data = ClipboardImage.copiedFileData(at: url) {
                guard pasteboard.changeCount == changeCount,
                      try store.addImage(data, sourceBundleID: sourceBundleID) != nil else { return false }
            } else if shouldCaptureImages(), let items = pasteboard.pasteboardItems, items.count == 1,
                      let item = items.first, !item.types.contains(.fileURL),
                      let format = ClipboardImage.Format.allCases.first(where: { item.types.contains($0.pasteboardType) }) {
                guard let data = item.data(forType: format.pasteboardType),
                      pasteboard.changeCount == changeCount,
                      try store.addImage(data, sourceBundleID: sourceBundleID) != nil else { return false }
            } else {
                guard let content = pasteboard.string(forType: .string),
                      pasteboard.changeCount == changeCount,
                      policy.shouldCapture(content: content, sourceBundleID: sourceBundleID),
                      try store.add(content: content, sourceBundleID: sourceBundleID) != nil else { return false }
            }
            onChange()
            return true
        } catch {
            NSLog("MacClipy failed to store clipboard item: \(error.localizedDescription)")
            return false
        }
    }

    func purgeExpired() {
        do {
            if try store.purgeExpired() { onChange() }
        } catch {
            NSLog("MacClipy failed to remove expired items: \(error.localizedDescription)")
        }
    }

    private func isExcluded(_ identifier: String?, in excluded: [String]) -> Bool {
        if identifier == "jp.techguide.macclipy.development",
           SettingsDefaults.isExcluded(bundleIdentifier: SettingsDefaults.currentBundleIdentifier, in: excluded) {
            return true
        }
        return SettingsDefaults.isExcluded(bundleIdentifier: identifier, in: excluded)
    }

    private func canReadItems(excluding excluded: [String]) -> Bool {
        guard let items = pasteboard.pasteboardItems, !items.isEmpty else { return false }
        let source = NSPasteboard.PasteboardType("org.nspasteboard.source")
        // string(forType:) は複数項目を結合するため、どれか一つでも機密なら本文を読まない。
        return items.allSatisfy { item in
            let types = item.types
            guard !types.contains(.init("org.nspasteboard.ConcealedType")),
                  !types.contains(.init("org.nspasteboard.TransientType")) else { return false }
            guard types.contains(source) else { return true }
            guard let identifier = item.string(forType: source)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !identifier.isEmpty else { return false }
            return !isExcluded(identifier, in: excluded)
        }
    }

    private func writeToPasteboard(_ content: String) {
        pasteboard.clearContents()
        pasteboard.setString(content, forType: .string)
        lastChangeCount = pasteboard.changeCount
    }
}
