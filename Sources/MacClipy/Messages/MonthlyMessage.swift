import Foundation

struct MonthlyMessage: Codable, Equatable {
    let month: String
    let title: String
    let message: String
    let surveyURL: URL
    var messageFormat: String?

    func isValid(for month: String) -> Bool {
        self.month == month && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            title.count <= 120 && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            message.count <= 6000 && surveyURL.absoluteString == "https://techguide.jp/macclipy/survey/\(month)/"
    }
}

enum MonthlyMessageCalendar {
    static func month(at date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 0) ?? .current
        let components = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0)
    }
}

enum MonthlyMessageHTTPClient {
    private static let byteLimit = 32000

    static func fetch() async throws -> MonthlyMessage {
        // 公式配信先からのリダイレクトは許可しない。
        let session = AnalyticsURLSessionFactory.make()
        defer { session.invalidateAndCancel() }
        return try await fetch(using: session)
    }

    static func fetch(using session: URLSession) async throws -> MonthlyMessage {
        guard let url = URL(string: "https://techguide.jp/api/macclipy/monthly/?format=markdown") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.expectedContentLength <= Int64(byteLimit) else {
            throw URLError(.badServerResponse)
        }
        if let length = response.value(forHTTPHeaderField: "Content-Length") {
            guard let size = Int(length), (0 ... byteLimit).contains(size) else {
                throw URLError(.badServerResponse)
            }
        }
        // Content-Length が省略された応答や展開後に上限を超える本文も、受信中に打ち切る。
        var data = Data()
        for try await byte in bytes {
            guard data.count < byteLimit else { throw URLError(.badServerResponse) }
            data.append(byte)
        }
        return try JSONDecoder().decode(MonthlyMessage.self, from: data)
    }
}
