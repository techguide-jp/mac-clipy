import Foundation
@testable import MacClipy
import XCTest

/// 翻訳漏れ検査と区別するため、入力検証用の日本語はUnicodeエスケープで記す。
final class MonthlyMessageTextTests: XCTestCase {
    func testMailMagaURLIsClickableWithoutChangingJapaneseTextOrLineBreaks() throws {
        let message = "\u{304A}\u{77E5}\u{3089}\u{305B}🎍\n\nMailMaga：https://app.mailmaga.net/\n\u{672C}\u{6587}"
        let text = MonthlyMessageText.withLinks(message)
        XCTAssertEqual(String(text.characters), message)
        let links = text.runs.filter { $0.link != nil }
        XCTAssertEqual(links.count, 1)
        let link = try XCTUnwrap(links.first)
        XCTAssertEqual(link.link?.absoluteString, "https://app.mailmaga.net/")
        XCTAssertEqual(String(text[link.range].characters), "https://app.mailmaga.net/")
    }

    func testMultipleWebURLsKeepTheirOwnDestinationsAndExcludePunctuation() {
        let message = "\u{672C}\u{6587}（https://app.mailmaga.net/）。\nhttp://example.com/path?a=1&b=2 \u{672C}\u{6587}"
        let text = MonthlyMessageText.withLinks(message)
        XCTAssertEqual(String(text.characters), message)
        XCTAssertEqual(text.runs.compactMap(\.link).map(\.absoluteString), [
            "https://app.mailmaga.net/",
            "http://example.com/path?a=1&b=2"
        ])
    }

    func testEmailAndNonWebSchemesDoNotBecomeActiveLinks() {
        let message = "mailto:info@example.com\ntel:0312345678\nfile:///tmp/example\ncustomapp://open\nhttps://app.mailmaga.net/"
        let text = MonthlyMessageText.withLinks(message)
        XCTAssertEqual(String(text.characters), message)
        XCTAssertEqual(text.runs.compactMap(\.link).map(\.absoluteString), ["https://app.mailmaga.net/"])
    }

    func testPlainTextAndMarkdownCharactersArePreserved() {
        for message in ["", "\u{672C}\u{6587}\n\u{30FB}\u{8FFD}\u{52A0}", "**\u{898B}\u{51FA}\u{3057}**_\u{672C}\u{6587}_"] {
            let text = MonthlyMessageText.withLinks(message)
            XCTAssertEqual(String(text.characters), message)
            XCTAssertTrue(text.runs.allSatisfy { $0.link == nil })
        }
    }
}
