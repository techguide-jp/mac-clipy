import AppKit
import Carbon
import KeyboardShortcuts
@testable import MacClipy
import XCTest

@MainActor
final class HistoryToolsTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func makeHistory(_ retention: HistoryRetention = .unlimited) -> ClipboardHistoryModel {
        let directory = directory
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(historyURL: directory.appendingPathComponent("history.json"), retention: retention)
        return ClipboardHistoryModel(store: store)
    }

    private func makeFavorites() -> FavoritesModel {
        FavoritesModel(store: FavoriteStore(favoritesURL: directory.appendingPathComponent("favorites.json")))
    }

    func testRetentionChoicesExpireAtExactBoundary() {
        XCTAssertEqual(HistoryRetention.allCases.map(\.rawValue), [1, 7, 30, 90, 180, 0])
        let item = ClipboardItem(content: "old", sourceBundleID: nil, createdAt: start)
        for value in HistoryRetention.allCases where value != .unlimited {
            let expiry = start.addingTimeInterval(TimeInterval(value.rawValue * 86400))
            XCTAssertFalse(value.hasExpired(item, at: expiry.addingTimeInterval(-1)))
            XCTAssertTrue(value.hasExpired(item, at: expiry))
        }
        XCTAssertFalse(HistoryRetention.unlimited.hasExpired(item, at: .distantFuture))
    }

    func testReusingDoesNotExtendRetentionButCopyingAgainDoes() throws {
        let store = makeHistory(.oneDay).store
        let original = try XCTUnwrap(try store.add(content: "paste", sourceBundleID: nil, at: start))
        try store.add(content: "recopy", sourceBundleID: nil, at: start)
        try store.add(content: "recopy", sourceBundleID: nil, at: start.addingTimeInterval(60))
        try store.markUsed(id: original.id, at: start.addingTimeInterval(120))
        XCTAssertFalse(try store.purgeExpired(at: start.addingTimeInterval(86399)))
        XCTAssertTrue(try store.purgeExpired(at: start.addingTimeInterval(86400)))
        XCTAssertEqual(store.items.map(\.content), ["recopy"])
        let restored = ClipboardStore(historyURL: store.historyURL)
        try restored.load()
        XCTAssertEqual(restored.items.first?.createdAt, start)
        XCTAssertEqual(restored.items.first?.copiedAt, start.addingTimeInterval(60))
        XCTAssertTrue(try store.purgeExpired(at: start.addingTimeInterval(86460)))
        XCTAssertTrue(store.items.isEmpty)
    }

    func testLegacyTextPrunedAtLaunchAndFavoritesAreIndependent() throws {
        let history = makeHistory()
        let favorites = makeFavorites()
        let item = try XCTUnwrap(try history.store.add(content: "legacy", sourceBundleID: nil, at: start))
        try favorites.store.addFavorite(for: item)
        let json = try String(contentsOf: history.store.historyURL, encoding: .utf8)
        XCTAssertFalse(json.contains("lastCopiedAt"))
        XCTAssertFalse(json.contains("image"))
        try history.load()
        XCTAssertEqual(history.items.first?.copiedAt, start)
        XCTAssertEqual(history.countExpiring(with: .halfYear), 1)
        let limitedHistory = makeHistory(.halfYear)
        try limitedHistory.load()
        XCTAssertTrue(limitedHistory.items.isEmpty)
        try history.load()
        XCTAssertTrue(history.items.isEmpty)
        try favorites.store.load()
        XCTAssertEqual(favorites.store.items.first?.contentSnapshot, "legacy")
    }

    func testRetentionChangePrunesPendingAndDraftEvenWhenCapturePaused() throws {
        let history = makeHistory()
        let old = try XCTUnwrap(try history.store.add(content: "old", sourceBundleID: nil, at: start))
        let new = try XCTUnwrap(try history.store.add(content: "new", sourceBundleID: nil))
        history.refreshFromStore()
        history.sequence.begin()
        history.sequence.toggle(old.id)
        history.sequence.toggle(new.id)
        XCTAssertTrue(history.sequence.start(in: history.items))
        try history.store.setRetention(.week)
        history.refreshFromStore()
        XCTAssertEqual(history.sequence.pendingIDs, [new.id])
        history.sequence.cancel()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(
            store: history.store, excludedBundleIdentifiers: { [] }, pasteboard: board, onChange: history.refreshFromStore
        )
        monitor.setPaused(true)
        let past = try XCTUnwrap(try history.store.add(content: "expired", sourceBundleID: nil, at: start))
        history.refreshFromStore()
        history.sequence.begin()
        history.sequence.toggle(past.id)
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: nil))
        XCTAssertTrue(history.sequence.selectedIDs.isEmpty)
        XCTAssertEqual(history.items.map(\.id), [new.id])
    }

    func testUnreadableHistoryCannotBeReplacedWhenChangingRetention() throws {
        let history = makeHistory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let corrupt = Data("corrupt".utf8)
        try corrupt.write(to: history.store.historyURL)
        XCTAssertThrowsError(try history.load())
        XCTAssertThrowsError(try history.updateRetention(.week))
        XCTAssertEqual(history.retention, .unlimited)
        XCTAssertEqual(try Data(contentsOf: history.store.historyURL), corrupt)
    }

    func testTypesMatchWithinBodyAndIgnoreSimilarText() {
        let cases: [(String, [HistoryContentFilter])] = [
            ("Open https://example.org/path?q=2 now", [.url]),
            ("WWW.Example.org", [.url]),
            ("See example.co.jp/contact", [.url]),
            ("http://localhost:3000", [.url]),
            ("Email info+dev@example.co.jp", [.email]),
            ("info@www.example.org", [.email]),
            ("Tel 03-1234-5678 / Ext 12", [.phone]),
            ("（０６）１２３４－５６７８", [.phone]),
            ("09012345678", [.phone]),
            ("0120-123-456", [.phone]),
            ("+81 (0)90 1234 5678", [.phone]),
            ("To mail@example.jp\nTel ０３\u{30fc}１２３４\u{30fc}５６７８\nhttps://example.jp/", [.url, .email, .phone]),
            ("https://example.com/09012345678", [.url]),
            ("2026-12-29 12:00", []),
            ("090123456789", []),
            ("@example.com", []),
            ("Order 1234567890", [])
        ]
        for (text, expected) in cases {
            let item = ClipboardItem(content: text, sourceBundleID: nil)
            XCTAssertEqual(HistoryContentFilter.allCases.filter { $0.matches(item) }, [.all] + expected, text)
        }
    }

    func testPopupFilterCombinesWithSearchAndPreservesFullText() throws {
        let history = makeHistory()
        let favorites = makeFavorites()
        let fullText = "Camera\nsupport@example.com\n03-1234-5678"
        let camera = try XCTUnwrap(try history.store.add(content: fullText, sourceBundleID: nil))
        try favorites.store.addFavorite(for: camera, displayTitle: "Contact")
        try history.store.add(content: "camera https://example.net", sourceBundleID: nil)
        try history.store.add(content: "other@example.com", sourceBundleID: nil)
        let popup = HistoryPopupModel(historyModel: history, favoritesModel: favorites)
        popup.prepare(initialMode: .all)
        popup.query = "camera"
        popup.selectedRow = 1
        popup.selectContentFilter(.email)
        XCTAssertEqual(popup.selectedRow, 0)
        XCTAssertEqual(popup.results.map(\.id), [camera.id])
        var chosen: String?
        popup.onChoose = { chosen = $0.content }
        popup.chooseSelectedItem()
        XCTAssertEqual(chosen, fullText)
        popup.prepare(initialMode: .favorites)
        XCTAssertEqual(popup.contentFilter, .all)
        popup.selectContentFilter(.phone)
        XCTAssertEqual(popup.results.first?.item.content, fullText)
        popup.selectContentFilter(.url)
        XCTAssertTrue(popup.results.isEmpty)
        popup.selectMode(.all)
        popup.selectContentFilter(.image)
        popup.selectMode(.favorites)
        XCTAssertEqual(popup.contentFilter, .all)
    }

    func testSequenceKeepsCopyOrderAcrossManualReuseAndSearch() throws {
        let history = makeHistory()
        let first = try XCTUnwrap(try history.store.add(content: "first", sourceBundleID: nil, at: start))
        let second = try XCTUnwrap(try history.store.add(content: "second", sourceBundleID: nil, at: start.addingTimeInterval(2)))
        try history.store.markUsed(id: first.id)
        let popup = HistoryPopupModel(historyModel: history, favoritesModel: makeFavorites())
        popup.prepare(initialMode: .all)
        popup.sequence.begin()
        popup.onChoose = { _ in XCTFail("Selecting items should not paste") }
        popup.chooseItem(id: second.id)
        popup.query = "first"
        popup.refresh()
        popup.chooseSelectedItem()
        XCTAssertEqual(popup.sequenceIDs, [first.id, second.id])
        popup.sequence.order = .selected
        XCTAssertEqual(popup.sequenceIDs, [second.id, first.id])
        popup.chooseSelectedItem()
        XCTAssertEqual(popup.sequenceIDs, [second.id])
        popup.chooseSelectedItem()
        var events: [String] = []
        popup.onClose = { events.append("close") }
        popup.onSequenceStarted = { events.append("start") }
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0,
            windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: UInt16(kVK_Return)
        ))
        XCTAssertFalse(HistoryPopupKeyAction.handle(event: event, isTextEditing: true, hasMarkedText: true, model: popup))
        XCTAssertTrue(events.isEmpty)
        XCTAssertTrue(HistoryPopupKeyAction.handle(event: event, isTextEditing: true, model: popup))
        XCTAssertEqual(events, ["close", "start"])
        XCTAssertEqual(popup.sequence.pendingIDs, [second.id, first.id])
        XCTAssertFalse(popup.sequence.isSelecting)
        try history.clear()
        XCTAssertTrue(popup.sequence.pendingIDs.isEmpty)
    }

    func testSequenceShortcutDefersToExistingCommands() {
        let shortcut = KeyboardShortcuts.Shortcut(.v, modifiers: [.command, .control])
        let other = KeyboardShortcuts.Shortcut(.v, modifiers: [.command, .shift])
        XCTAssertNil(SequenceShortcut.resolve(shortcut, reserved: [other, shortcut, nil]))
        XCTAssertNil(SequenceShortcut.resolve(nil, reserved: [other]))
        XCTAssertEqual(SequenceShortcut.resolve(shortcut, reserved: [other, nil]), shortcut)
    }

    func testSequenceOnlyAdvancesOnSuccessAndIgnoresRapidRepeats() {
        let sequence = PasteSequence()
        let items = [ClipboardItem(content: "first", sourceBundleID: nil), ClipboardItem(content: "second", sourceBundleID: nil)]
        var changes: [Bool] = []
        sequence.onPendingChange = { changes.append($0) }
        sequence.begin()
        XCTAssertFalse(sequence.start(in: items))
        sequence.order = .selected
        items.forEach { sequence.toggle($0.id) }
        XCTAssertTrue(sequence.start(in: items))
        sequence.pasteNext(in: items, uptime: { 1 }, paste: { _ in false })
        XCTAssertEqual(sequence.pendingIDs, items.map(\.id))
        var pasted: [String] = []
        for time in [1.0, 1.03, 1.5, 2.0] {
            sequence.pasteNext(in: items, uptime: { time }, paste: { item in
                pasted.append(item.content)
                return true
            })
        }
        XCTAssertEqual(pasted, ["first", "second"])
        XCTAssertEqual(changes, [true, false, true])
        XCTAssertTrue(sequence.pendingIDs.isEmpty)
    }
}
