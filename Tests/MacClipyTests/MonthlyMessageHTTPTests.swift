import Foundation
@testable import MacClipy
import XCTest

private class MonthlyResponse: URLProtocol {
    var declaredLength: Int? {
        nil
    }

    var bodyLength: Int {
        32000
    }

    var finishes: Bool {
        true
    }

    var status: Int {
        200
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        XCTAssertEqual(request.url?.query, "format=markdown")
        var headers = ["Content-Type": "application/json"]
        if let declaredLength { headers["Content-Length"] = String(declaredLength) }
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if bodyLength > 0 {
            let json = #"{"month":"2026-12","title":"News","message":"Hello","surveyURL":"https://techguide.jp/macclipy/survey/2026-12/"}"#
            var body = Data(json.utf8)
            body.append(Data(repeating: 32, count: bodyLength - body.count))
            client?.urlProtocol(self, didLoad: body.prefix(16000))
            client?.urlProtocol(self, didLoad: body.dropFirst(16000))
        }
        if finishes { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() {}
}

private final class LargeHeader: MonthlyResponse {
    override var declaredLength: Int? {
        32001
    }

    override var bodyLength: Int {
        0
    }

    override var finishes: Bool {
        false
    }
}

private final class LargeBody: MonthlyResponse {
    override var bodyLength: Int {
        32001
    }
}

private final class StreamingBody: MonthlyResponse {
    override var bodyLength: Int {
        65536
    }

    override var finishes: Bool {
        false
    }
}

private final class BadStatus: MonthlyResponse {
    override var status: Int {
        503
    }
}

@MainActor
final class MonthlyMessageHTTPTests: XCTestCase {
    func testAcceptsExactly32000BytesWithNoContentLength() async throws {
        let session = makeSession(MonthlyResponse.self)
        defer { session.invalidateAndCancel() }
        let result = try await MonthlyMessageHTTPClient.fetch(using: session)
        XCTAssertTrue(result.isValid(for: "2026-12"))
    }

    func testStopsOnOversizedHeaderBeforeBodyArrives() async {
        await assertRejected(LargeHeader.self)
    }

    func testRejectsOneByteOverWithoutContentLength() async {
        await assertRejected(LargeBody.self)
    }

    func testRejectsOversizedStreamWithoutWaitingForEnd() async {
        await assertRejected(StreamingBody.self)
    }

    func testRejectsUnsuccessfulResponseWithValidBody() async {
        await assertRejected(BadStatus.self)
    }

    private func assertRejected(_ response: MonthlyResponse.Type) async {
        let session = makeSession(response)
        defer { session.invalidateAndCancel() }
        do {
            _ = try await MonthlyMessageHTTPClient.fetch(using: session)
            XCTFail("Unexpectedly accepted response")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
    }

    private func makeSession(_ response: MonthlyResponse.Type) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [response]
        configuration.timeoutIntervalForResource = 3
        return URLSession(configuration: configuration)
    }
}
