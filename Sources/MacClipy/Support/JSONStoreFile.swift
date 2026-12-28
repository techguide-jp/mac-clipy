import Foundation

/// 読み込めなかったファイルは、復旧して再読込するまで空のデータで上書きしない。
final class JSONStoreFile<Value: Codable> {
    private let url: URL
    private(set) var canWrite: Bool

    init(url: URL) {
        self.url = url
        canWrite = !FileManager.default.fileExists(atPath: url.path)
    }

    func load(or empty: @autoclosure () -> Value) throws -> Value {
        canWrite = false
        let value: Value
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            value = try decoder.decode(Value.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            value = empty()
        } catch {
            throw StoreReadError(filename: url.lastPathComponent)
        }
        canWrite = true
        return value
    }

    func requireWritable() throws {
        guard canWrite else { throw StoreReadError(filename: url.lastPathComponent) }
    }

    func save(_ value: Value) throws {
        try requireWritable()
        try AppPaths.ensureParentDirectory(for: url)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}

private struct StoreReadError: LocalizedError {
    let filename: String
    var errorDescription: String? {
        L10n.tr("alert.storeReadFailed.message", filename)
    }
}
