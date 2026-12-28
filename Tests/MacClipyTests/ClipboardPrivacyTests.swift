import AppKit
@testable import MacClipy
import XCTest

@MainActor
final class ClipboardPrivacyTests: XCTestCase {
    private let editor = "com.example.Editor"
    private let excluded = "com.example.Excluded"

    func testResumeDiscardsPausedChangesEvenWithoutPolling() throws {
        try withMonitor { monitor, board, store in
            for pollWhilePaused in [true, false] {
                monitor.setPaused(true)
                write("paused", to: board)
                if pollWhilePaused {
                    XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
                }
                monitor.setPaused(false)
                XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
                XCTAssertTrue(store.items.isEmpty)
            }
            write("new", to: board)
            monitor.setPaused(false)
            XCTAssertTrue(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
            XCTAssertEqual(store.items.map(\.content), ["new"])
        }
    }

    func testConcealedAndTransientContentIsNotSaved() throws {
        try withMonitor { monitor, board, store in
            for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
                let item = NSPasteboardItem()
                item.setString("private", forType: .string)
                item.setData(Data(), forType: .init(marker))
                board.clearContents()
                XCTAssertTrue(board.writeObjects([item]))
                XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
            }
            XCTAssertTrue(store.items.isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.historyURL.path))
        }
    }

    func testMixedItemsAndExplicitlyExcludedSourceAreSkipped() throws {
        try withMonitor { monitor, board, store in
            for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.source"] {
                let first = NSPasteboardItem()
                first.setString("first", forType: .string)
                let second = NSPasteboardItem()
                second.setString("second", forType: .string)
                second.setString(excluded.uppercased(), forType: .init(marker))
                board.clearContents()
                XCTAssertTrue(board.writeObjects([first, second]))
                XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
            }
            XCTAssertTrue(store.items.isEmpty)
        }
    }

    func testExcludedAppCopyCannotLeakOnSwitchOrImmediateHistoryOpen() throws {
        try withMonitor { monitor, board, store in
            for pollFirst in [true, false] {
                monitor.applicationDidActivate(bundleIdentifier: excluded)
                write("private", to: board)
                if pollFirst {
                    XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
                }
                monitor.applicationDidActivate(bundleIdentifier: editor)
                XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
                XCTAssertTrue(store.items.isEmpty)
            }
            write("after-switch", to: board)
            monitor.applicationDidActivate(bundleIdentifier: "com.example.Other")
            XCTAssertTrue(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: "com.example.Other"))
            XCTAssertEqual(store.items.map(\.content), ["after-switch"])
        }
    }

    func testLegacyMarkerAndUnknownSourceAreIgnoredBeforeNormalCapture() throws {
        try withMonitor { monitor, board, store in
            let marker = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
            board.declareTypes([.string, marker], owner: nil)
            board.setString("private", forType: .string)
            board.setData(Data(), forType: marker)
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
            write("unattributed", to: board)
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: nil))
            XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
            write("normal", to: board)
            XCTAssertTrue(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: editor))
            XCTAssertEqual(store.items.map(\.content), ["normal"])
        }
    }

    func testDevelopmentBuildFollowsMacClipyExclusion() {
        let board = NSPasteboard.withUniqueName()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let store = ClipboardStore(historyURL: directory.appendingPathComponent("history.json"))
        let monitor = ClipboardMonitor(
            store: store,
            excludedBundleIdentifiers: { SettingsDefaults.defaultExcludedBundleIdentifiers },
            pasteboard: board,
            onChange: {}
        )
        write("development", to: board)
        XCTAssertFalse(monitor.captureCurrentPasteboardIfNeeded(sourceBundleID: "jp.techguide.macclipy.development"))
        XCTAssertTrue(store.items.isEmpty)
    }

    private func write(_ text: String, to board: NSPasteboard) {
        board.clearContents()
        XCTAssertTrue(board.setString(text, forType: .string))
    }

    private func withMonitor(_ run: (ClipboardMonitor, NSPasteboard, ClipboardStore) throws -> Void) throws {
        let board = NSPasteboard.withUniqueName()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let store = ClipboardStore(historyURL: directory.appendingPathComponent("history.json"))
        let monitor = ClipboardMonitor(store: store, excludedBundleIdentifiers: { [self.excluded] }, pasteboard: board, onChange: {})
        try run(monitor, board, store)
    }
}
