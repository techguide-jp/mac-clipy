import AppKit
@testable import MacClipy
import XCTest

@MainActor
final class LocalDataProtectionTests: XCTestCase {
    func testBrokenHistoryPreservesFavoritesAndRejectsAllHistoryWritesUntilReload() throws {
        try withStores { history, favorites in
            let original = try favorites.store.addManualFavorite(content: "existing")
            let broken = Data("{".utf8)
            try broken.write(to: history.store.historyURL)
            let result = LocalDataLoader.load(history: history, favorites: favorites, migrateSettings: {})
            XCTAssertEqual(result.warnings.count, 1)
            XCTAssertTrue(result.warnings[0].contains("history.json"))
            XCTAssertFalse(result.settingsFailed)
            XCTAssertEqual(favorites.items.map(\.id), [original.id])
            try favorites.store.addManualFavorite(content: "new")
            let restored = FavoriteStore(favoritesURL: favorites.store.favoritesURL)
            try restored.load()
            XCTAssertEqual(restored.items.map(\.contentSnapshot), ["existing", "new"])

            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let monitor = ClipboardMonitor(store: history.store, excludedBundleIdentifiers: { [] }, pasteboard: board, onChange: {})
            board.clearContents()
            board.setString("changed", forType: .string)
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: "editor"))
            try monitor.copyToPasteboard(ClipboardItem(content: original.contentSnapshot, sourceBundleID: nil))
            XCTAssertEqual(board.string(forType: .string), "existing")
            XCTAssertThrowsError(try history.store.add(content: "later", sourceBundleID: nil))
            XCTAssertThrowsError(try history.store.delete(id: UUID()))
            XCTAssertThrowsError(try history.store.save())
            XCTAssertThrowsError(try history.clear())
            XCTAssertTrue(history.store.items.isEmpty)
            XCTAssertEqual(try Data(contentsOf: history.store.historyURL), broken)
            try Data("[]".utf8).write(to: history.store.historyURL)
            try history.load()
            try history.store.add(content: "after-repair", sourceBundleID: nil)
            try history.load()
            XCTAssertEqual(history.items.map(\.content), ["after-repair"])
        }
    }

    func testUnreadableFavoritesStayIntactWhileHistoryCanBeSaved() throws {
        try withStores { history, favorites in
            try history.store.add(content: "existing", sourceBundleID: nil)
            let broken = Data("invalid".utf8)
            try broken.write(to: favorites.store.favoritesURL)
            let result = LocalDataLoader.load(history: history, favorites: favorites, migrateSettings: {})
            XCTAssertEqual(result.warnings.count, 1)
            XCTAssertEqual(history.items.map(\.content), ["existing"])
            let item = try XCTUnwrap(try history.store.add(content: "new", sourceBundleID: nil))
            XCTAssertThrowsError(try favorites.store.toggleFavorite(for: item))
            XCTAssertThrowsError(try favorites.store.addManualFavorite(content: "new"))
            XCTAssertThrowsError(try favorites.store.createFolder(named: "folder"))
            XCTAssertThrowsError(try favorites.store.clear())
            XCTAssertThrowsError(try favorites.store.save())
            XCTAssertTrue(favorites.store.items.isEmpty)
            XCTAssertTrue(favorites.store.folders.isEmpty)
            XCTAssertEqual(try Data(contentsOf: favorites.store.favoritesURL), broken)
            try history.load()
            XCTAssertEqual(history.items.map(\.content), ["new", "existing"])
        }
    }

    func testSettingsFailureDoesNotPreventEitherStoreFromLoading() throws {
        try withStores { history, favorites in
            try history.store.add(content: "history", sourceBundleID: nil)
            try favorites.store.addManualFavorite(content: "favorite")
            let result = LocalDataLoader.load(history: history, favorites: favorites) {
                throw CocoaError(.fileReadCorruptFile)
            }
            XCTAssertTrue(result.settingsFailed)
            XCTAssertEqual(result.warnings.count, 1)
            XCTAssertEqual(history.items.map(\.content), ["history"])
            XCTAssertEqual(favorites.items.map(\.contentSnapshot), ["favorite"])
        }
    }

    func testMissingFileIsAllowedButZeroByteFilesAreProtected() throws {
        try withStores { history, favorites in
            let first = LocalDataLoader.load(history: history, favorites: favorites, migrateSettings: {})
            XCTAssertTrue(first.warnings.isEmpty)
            try history.store.add(content: "ok", sourceBundleID: nil)
            let favorite = try favorites.store.addManualFavorite(content: "existing")
            try Data().write(to: history.store.historyURL)
            try Data().write(to: favorites.store.favoritesURL)
            let second = LocalDataLoader.load(history: history, favorites: favorites, migrateSettings: {})
            XCTAssertEqual(second.warnings.count, 2)
            XCTAssertThrowsError(try history.clear())
            XCTAssertThrowsError(try favorites.store.removeFavorite(id: favorite.id))
            XCTAssertEqual(favorites.store.items.map(\.id), [favorite.id])
            XCTAssertTrue(try Data(contentsOf: history.store.historyURL).isEmpty)
            XCTAssertTrue(try Data(contentsOf: favorites.store.favoritesURL).isEmpty)
        }
    }

    private func withStores(_ test: (ClipboardHistoryModel, FavoritesModel) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = ClipboardHistoryModel(store: ClipboardStore(historyURL: directory.appendingPathComponent("history.json")))
        let favorites = FavoritesModel(store: FavoriteStore(favoritesURL: directory.appendingPathComponent("favorites.json")))
        try test(history, favorites)
    }
}
