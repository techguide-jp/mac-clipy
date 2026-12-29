import Defaults
import Foundation
import Observation

@MainActor
@Observable
final class ClipboardHistoryModel {
    let store: ClipboardStore
    let sequence = PasteSequence()
    private(set) var retention: HistoryRetention
    private(set) var items: [ClipboardItem] = []

    init(store: ClipboardStore = ClipboardStore(retention: .saved)) {
        self.store = store
        retention = store.retention
    }

    func load() throws {
        try store.load()
        refreshFromStore()
    }

    func refreshFromStore() {
        items = store.items
        sequence.prune(using: items)
    }

    func countExpiring(with value: HistoryRetention, at date: Date = Date()) -> Int {
        items.count(where: { value.hasExpired($0, at: date) })
    }

    func updateRetention(_ value: HistoryRetention) throws {
        try store.setRetention(value)
        retention = value
        Defaults[.historyRetentionDays] = value.rawValue
        refreshFromStore()
    }

    func search(_ query: String) -> [ClipboardItem] {
        store.search(query)
    }

    func clear() throws {
        try store.clear()
        refreshFromStore()
    }
}
