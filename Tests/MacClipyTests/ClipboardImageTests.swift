import AppKit
@testable import MacClipy
import XCTest

@MainActor
final class ClipboardImageTests: XCTestCase {
    private let source = "com.example.Editor"
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func makeStore(maxItems: Int = 200, imageBudget: Int = AppConstants.Clipboard.maxTotalImageBytes) -> ClipboardStore {
        let directory = directory
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return ClipboardStore(historyURL: directory.appendingPathComponent("history.json"), maxItems: maxItems, imageBudget: imageBudget)
    }

    private func imageData(_ type: NSBitmapImageRep.FileType = .png, width: Int = 12) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 8,
            bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let blue = NSColor(deviceRed: 0.1, green: 0.3, blue: 0.9, alpha: 1)
        for row in 0 ..< 8 {
            for column in 0 ..< width {
                rep.setColor(blue, atX: column, y: row)
            }
        }
        return try XCTUnwrap(rep.representation(using: type, properties: [:]))
    }

    func testImageFormatsPersistOutsideJSONAndCopyBackToPrivatePasteboard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = makeStore()
        let monitor = ClipboardMonitor(store: store, excludedBundleIdentifiers: { [] }, pasteboard: board, onChange: {})
        let types: [(NSBitmapImageRep.FileType, ClipboardImage.Format)] = [(.png, .png), (.jpeg, .jpeg), (.tiff, .tiff)]
        for (type, format) in types {
            let data = try imageData(type)
            board.clearContents()
            XCTAssertTrue(board.setData(data, forType: format.pasteboardType))
            XCTAssertTrue(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
            let item = try XCTUnwrap(store.items.first)
            XCTAssertEqual(item.image?.format, format)
            XCTAssertEqual(item.image?.width, 12)
            XCTAssertEqual(item.image?.height, 8)
            XCTAssertTrue(item.content.isEmpty)
            XCTAssertTrue(HistoryContentFilter.image.matches(item))
            XCTAssertFalse(HistoryContentFilter.url.matches(item))
            let url = try XCTUnwrap(store.imageURL(for: item))
            XCTAssertEqual(try Data(contentsOf: url), data)
            XCTAssertEqual(ClipboardImage.thumbnail(at: url, maxPixels: 6)?.width, 6)
            let json = try String(contentsOf: store.historyURL, encoding: .utf8)
            XCTAssertFalse(json.contains(data.base64EncodedString()))
            let restored = ClipboardStore(historyURL: store.historyURL)
            try restored.load()
            let loaded = try XCTUnwrap(restored.items.first)
            XCTAssertEqual(try restored.imageData(for: loaded), data)
            monitor.copyTextToPasteboard("other")
            try monitor.copyToPasteboard(loaded)
            XCTAssertEqual(board.data(forType: format.pasteboardType), data)
            XCTAssertNotNil(NSImage(pasteboard: board))
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
            XCTAssertEqual(store.items.first?.useCount, 2)
        }
        XCTAssertEqual(store.items.count, 3)
    }

    func testDuplicateImagesReuseFileAndDeletionRemovesOnlyAssociatedFile() throws {
        let store = makeStore()
        let data = try imageData()
        let first = try XCTUnwrap(try store.addImage(data, sourceBundleID: source))
        let url = try XCTUnwrap(store.imageURL(for: first))
        let second = try XCTUnwrap(try store.addImage(imageData(width: 9), sourceBundleID: source))
        let reused = try XCTUnwrap(try store.addImage(data, sourceBundleID: source))
        XCTAssertEqual(first.id, reused.id)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first?.useCount, 2)
        try store.delete(id: reused.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try store.imageData(for: second), try imageData(width: 9))
        let otherURL = try XCTUnwrap(store.imageURL(for: second))
        try store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherURL.path))
        XCTAssertTrue(store.items.isEmpty)
    }

    func testImageBudgetThenCountAndExpiryRemoveOldFiles() throws {
        let first = try imageData()
        let second = try imageData(width: 6)
        let store = makeStore(maxItems: 3, imageBudget: max(first.count, second.count))
        let date = Date(timeIntervalSince1970: 10)
        let oldest = try XCTUnwrap(try store.addImage(first, sourceBundleID: nil, at: date))
        let oldestURL = try XCTUnwrap(store.imageURL(for: oldest))
        try store.add(content: "keep", sourceBundleID: source, at: date)
        let newer = try XCTUnwrap(try store.addImage(second, sourceBundleID: nil, at: date))
        let newerURL = try XCTUnwrap(store.imageURL(for: newer))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldestURL.path))
        XCTAssertEqual(store.items.map(\.content), ["", "keep"])
        try store.add(content: "one", sourceBundleID: nil, at: date)
        try store.add(content: "two", sourceBundleID: nil, at: date)
        try store.add(content: "three", sourceBundleID: nil, at: date)
        XCTAssertFalse(FileManager.default.fileExists(atPath: newerURL.path))
        let item = try XCTUnwrap(try store.addImage(first, sourceBundleID: source, at: date))
        let url = try XCTUnwrap(store.imageURL(for: item))
        try store.setRetention(.oneDay, at: date)
        XCTAssertTrue(try store.purgeExpired(at: date.addingTimeInterval(86400)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testCaptureRespectsPrivateMarkersExcludedSourcePauseToggleAndFileCopies() throws {
        let store = makeStore()
        let data = try imageData()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var capture = true
        let monitor = ClipboardMonitor(
            store: store, excludedBundleIdentifiers: { ["com.example.Secret"] },
            pasteboard: board, shouldCaptureImages: { capture }, onChange: {}
        )
        func write(_ marker: NSPasteboard.PasteboardType? = nil) {
            let item = NSPasteboardItem()
            item.setData(data, forType: .png)
            if let marker { item.setString("com.example.Secret", forType: marker) }
            board.clearContents()
            XCTAssertTrue(board.writeObjects([item]))
        }
        for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.source"] {
            write(.init(marker))
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
        }
        write(.fileURL)
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
        write()
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: "com.example.Secret"))
        monitor.setPaused(true)
        write()
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
        monitor.setPaused(false)
        capture = false
        write()
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
        capture = true
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        write()
        XCTAssertTrue(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
    }

    func testMixedSequencePastesOncePerRequestWithoutReorderingRemainingItems() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = makeStore()
        let history = ClipboardHistoryModel(store: store)
        let monitor = ClipboardMonitor(
            store: store, excludedBundleIdentifiers: { [] }, pasteboard: board, onChange: history.refreshFromStore
        )
        let start = Date()
        let data = try imageData()
        try store.add(content: "before", sourceBundleID: nil, at: start)
        try store.addImage(data, sourceBundleID: nil, at: start.addingTimeInterval(1))
        try store.add(content: "after", sourceBundleID: nil, at: start.addingTimeInterval(2))
        history.refreshFromStore()
        let sequence = history.sequence
        sequence.begin()
        history.items.forEach { sequence.toggle($0.id) }
        XCTAssertTrue(sequence.start(in: history.items))
        for step in 0 ... 2 {
            sequence.pasteNext(in: history.items, uptime: { TimeInterval(step) }, paste: { item in
                (try? monitor.copyToPasteboard(item)) != nil
            })
            if step == 1 {
                XCTAssertEqual(board.data(forType: .png), data)
            } else {
                XCTAssertEqual(board.string(forType: .string), step == 0 ? "before" : "after")
            }
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: source))
            XCTAssertEqual(sequence.pendingIDs.count, 2 - step)
        }
        XCTAssertTrue(history.items.allSatisfy { $0.useCount == 2 })
    }

    func testFailedJSONSaveRollsBackOnlyNewImageAndRetainsPreviousHistory() throws {
        let store = makeStore(maxItems: 1)
        let data = try imageData()
        let original = try XCTUnwrap(try store.addImage(data, sourceBundleID: nil))
        let url = try XCTUnwrap(store.imageURL(for: original))
        // 一時履歴の書き込み先をディレクトリにしてJSONの更新だけを失敗させる。
        try FileManager.default.moveItem(at: store.historyURL, to: directory.appendingPathComponent("backup.json"))
        try FileManager.default.createDirectory(at: store.historyURL, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.addImage(imageData(width: 6), sourceBundleID: nil))
        XCTAssertThrowsError(try store.clear())
        XCTAssertEqual(store.items, [original])
        XCTAssertEqual(try store.imageData(for: original), data)
        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        XCTAssertEqual(files, [url.lastPathComponent])
    }

    func testCorruptOrMissingImageLeavesExistingClipboardAlone() throws {
        let store = makeStore()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(store: store, excludedBundleIdentifiers: { [] }, pasteboard: board, onChange: {})
        XCTAssertNil(try store.addImage(Data("invalid".utf8), sourceBundleID: nil))
        let data = try imageData()
        let item = try XCTUnwrap(try store.addImage(data, sourceBundleID: source))
        let url = try XCTUnwrap(store.imageURL(for: item))
        monitor.copyTextToPasteboard("untouched")
        try Data(repeating: 0, count: data.count).write(to: url)
        XCTAssertThrowsError(try monitor.copyToPasteboard(item))
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try monitor.copyToPasteboard(item))
        XCTAssertEqual(board.string(forType: .string), "untouched")
        XCTAssertEqual(store.items.first?.useCount, 1)
        let favorites = FavoriteStore(favoritesURL: directory.appendingPathComponent("favorites.json"))
        XCTAssertThrowsError(try favorites.addFavorite(for: item))
    }
}
