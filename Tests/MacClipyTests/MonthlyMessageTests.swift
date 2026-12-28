import AppKit
import Defaults
@testable import MacClipy
import XCTest

final class MonthlyMessageTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Defaults.Keys.monthlyMessageShownMonth.reset()
        Defaults.Keys.monthlyMessagesEnabled.reset()
    }

    override func tearDown() {
        Defaults.Keys.monthlyMessageShownMonth.reset()
        Defaults.Keys.monthlyMessagesEnabled.reset()
        super.tearDown()
    }

    func testMonthBoundaryUsesJapanCalendar() throws {
        let formatter = ISO8601DateFormatter()
        let before = try XCTUnwrap(formatter.date(from: "2026-09-30T14:59:59Z"))
        let after = try XCTUnwrap(formatter.date(from: "2026-09-30T15:00:00Z"))
        XCTAssertEqual(MonthlyMessageCalendar.month(at: before), "2026-09")
        XCTAssertEqual(MonthlyMessageCalendar.month(at: after), "2026-10")
    }

    @MainActor
    func testOnlyOneAutomaticPresentationAcrossRestarts() async throws {
        let message = try fixture()
        var presentations = 0
        let first = MonthlyMessageCenter(allowsFetching: true, fetch: { message })
        first.onAutomaticPresentation = { presentations += 1
            return true
        }
        await first.refresh()
        await first.refresh()
        let second = MonthlyMessageCenter(allowsFetching: true, fetch: { message })
        second.onAutomaticPresentation = { presentations += 1
            return true
        }
        await second.refresh()
        XCTAssertEqual(presentations, 1)
        XCTAssertFalse(second.hasUnreadMessage)
    }

    @MainActor
    func testFailedFetchDoesNotMarkMonthAndCanRetry() async throws {
        let message = try fixture()
        var attempts = 0
        let center = MonthlyMessageCenter(allowsFetching: true, fetch: {
            attempts += 1
            if attempts == 1 {
                throw URLError(.notConnectedToInternet)
            }
            return message
        })
        center.onAutomaticPresentation = { true }
        await center.refresh()
        XCTAssertNil(center.message)
        XCTAssertFalse(center.errorMessage.isEmpty)
        XCTAssertEqual(Defaults[.monthlyMessageShownMonth], "")
        await center.refresh()
        XCTAssertEqual(attempts, 1)
        await center.refresh(force: true)
        XCTAssertEqual(Defaults[.monthlyMessageShownMonth], message.month)
    }

    @MainActor
    func testWindowClosureRetriesOnceWithoutAnotherFetch() async throws {
        let message = try fixture()
        var fetches = 0
        var blocked = true
        var presentations = 0
        var menuUpdates = 0
        let center = MonthlyMessageCenter(allowsFetching: true, fetch: {
            fetches += 1
            return message
        })
        center.onAutomaticPresentation = {
            guard !blocked else { return false }
            presentations += 1
            return true
        }
        center.onMarkedPresented = { menuUpdates += 1 }
        await center.refresh()
        XCTAssertTrue(center.hasUnreadMessage)
        await postWindowEvent(NSWindow.didResignKeyNotification)
        XCTAssertTrue(center.hasUnreadMessage)
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: nil)
        blocked = false
        await postWindowEvent(NSWindow.didEndSheetNotification)
        await postWindowEvent(NSWindow.didResignKeyNotification)
        XCTAssertFalse(center.hasUnreadMessage)
        XCTAssertEqual(fetches, 1)
        XCTAssertEqual(presentations, 1)
        XCTAssertEqual(menuUpdates, 1)
    }

    @MainActor
    func testHistoryPanelOrderOutRetriesOnResignKeyAlone() async throws {
        let message = try fixture()
        let center = MonthlyMessageCenter(allowsFetching: true, fetch: { message })
        center.onAutomaticPresentation = { false }
        await center.refresh()
        center.onAutomaticPresentation = { true }
        await postWindowEvent(NSWindow.didResignKeyNotification)
        XCTAssertFalse(center.hasUnreadMessage)
    }

    @MainActor
    func testOrderingOutNonKeyPopupRetriesWithoutCloseNotification() async throws {
        _ = NSApplication.shared
        let message = try fixture()
        let center = MonthlyMessageCenter(allowsFetching: true, fetch: { message })
        let panel = PopupPanel(
            contentRect: NSRect(x: 0, y: 0, width: 90, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.onOrderOut = { center.retryAfterDismissal() }
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        center.onAutomaticPresentation = { [weak panel] in panel?.isVisible == false }
        await center.refresh()
        XCTAssertTrue(center.hasUnreadMessage)
        panel.cancelOperation(nil)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertFalse(center.hasUnreadMessage)
    }

    @MainActor
    func testPendingPresentationHonorsOptOutReadStateAndMonthChange() async throws {
        for action in ["disable", "manual", "month"] {
            Defaults.Keys.monthlyMessageShownMonth.reset()
            Defaults.Keys.monthlyMessagesEnabled.reset()
            var date = Date()
            let message = try fixture()
            let center = MonthlyMessageCenter(allowsFetching: true, fetch: { message }, now: { date })
            center.onAutomaticPresentation = { false }
            await center.refresh()
            XCTAssertTrue(center.hasUnreadMessage)
            center.onAutomaticPresentation = { XCTFail("Unexpected retry after \(action)")
                return true
            }
            switch action {
            case "disable": center.isAutomaticMessagesEnabled = false
            case "manual": center.markPresented()
            default: date = date.addingTimeInterval(32 * 86400)
            }
            await postWindowEvent(NSWindow.willCloseNotification)
            XCTAssertEqual(Defaults[.monthlyMessageShownMonth], action == "manual" ? message.month : "")
        }
    }

    @MainActor
    private func postWindowEvent(_ name: Notification.Name) async {
        NotificationCenter.default.post(name: name, object: nil)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @MainActor
    func testOptOutStillAllowsManualRetrieval() async throws {
        let message = try fixture()
        let center = MonthlyMessageCenter(allowsFetching: true, fetch: { message })
        center.isAutomaticMessagesEnabled = false
        center.onAutomaticPresentation = { XCTFail("Automatic presentation while disabled")
            return true
        }
        await center.refresh(automatically: false)
        XCTAssertEqual(center.message, message)
        XCTAssertTrue(center.hasUnreadMessage)
        center.markPresented()
        XCTAssertFalse(center.hasUnreadMessage)
    }

    @MainActor
    func testDevelopmentBuildDoesNotFetch() async {
        let center = MonthlyMessageCenter(allowsFetching: false, fetch: {
            XCTFail("Unexpected network request")
            throw URLError(.badURL)
        })
        await center.refresh(force: true)
        XCTAssertNil(center.message)
    }

    func testSurveyURLAndMonthAreRestricted() throws {
        let month = MonthlyMessageCalendar.month(at: Date())
        for value in [
            "https://example.com/macclipy/survey/\(month)/",
            "http://techguide.jp/macclipy/survey/\(month)/",
            "https://techguide.jp/macclipy/survey/\(month)/?redirect=example.com"
        ] {
            let url = try XCTUnwrap(URL(string: value))
            XCTAssertFalse(MonthlyMessage(month: month, title: "Monthly", message: "Hello", surveyURL: url).isValid(for: month))
        }
        XCTAssertFalse(try fixture().isValid(for: "2025-01"))
    }

    @MainActor
    func testFetchCrossingMonthBoundaryIsDiscarded() async throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-09-30T14:59:59Z"))
        let url = try XCTUnwrap(URL(string: "https://techguide.jp/macclipy/survey/2026-09/"))
        var current = date
        let center = MonthlyMessageCenter(allowsFetching: true, fetch: {
            current = date.addingTimeInterval(2)
            return MonthlyMessage(month: "2026-09", title: "Monthly", message: "Hello", surveyURL: url)
        }, now: { current })
        center.onAutomaticPresentation = { XCTFail("Stale message presented")
            return true
        }
        await center.refresh()
        XCTAssertNil(center.message)
        XCTAssertEqual(Defaults[.monthlyMessageShownMonth], "")
    }

    private func fixture() throws -> MonthlyMessage {
        let month = MonthlyMessageCalendar.month(at: Date())
        let url = try XCTUnwrap(URL(string: "https://techguide.jp/macclipy/survey/\(month)/"))
        return MonthlyMessage(month: month, title: "Monthly", message: "Hello", surveyURL: url)
    }
}
