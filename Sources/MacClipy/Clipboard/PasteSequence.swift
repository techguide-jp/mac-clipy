import Foundation
import Observation

/// 下書きも確定後の順番も履歴のIDのみを持ち、削除・期限切れの内容は保持しない。
@MainActor
@Observable
final class PasteSequence {
    enum Order {
        case copied
        case selected
    }

    var order: Order = .copied
    private(set) var isSelecting = false
    private(set) var selectedIDs: [UUID] = []
    private(set) var pendingIDs: [UUID] = [] {
        didSet {
            if pendingIDs != oldValue { onPendingChange?(pendingIDs.isEmpty != oldValue.isEmpty) }
        }
    }

    @ObservationIgnored var onPendingChange: ((_ activityChanged: Bool) -> Void)?
    private var nextAllowedTime: TimeInterval = 0
    private var isPasting = false

    func begin() {
        guard pendingIDs.isEmpty else { return }
        isSelecting = true
        order = .copied
        selectedIDs = []
    }

    func toggle(_ id: UUID) {
        guard isSelecting else { return }
        if let index = selectedIDs.firstIndex(of: id) {
            selectedIDs.remove(at: index)
        } else {
            selectedIDs.append(id)
        }
    }

    func orderedIDs(in items: [ClipboardItem]) -> [UUID] {
        guard order == .copied else { return selectedIDs }
        let chosen = Set(selectedIDs)
        return items.reversed().filter { chosen.contains($0.id) }
            .sorted { $0.copiedAt < $1.copiedAt }.map(\.id)
    }

    @discardableResult
    func start(in items: [ClipboardItem]) -> Bool {
        guard isSelecting else { return false }
        prune(using: items)
        guard !selectedIDs.isEmpty else { return false }
        pendingIDs = orderedIDs(in: items)
        discardDraft()
        return true
    }

    func discardDraft() {
        isSelecting = false
        selectedIDs = []
    }

    func cancel() {
        discardDraft()
        pendingIDs = []
    }

    func prune(using items: [ClipboardItem]) {
        guard !pendingIDs.isEmpty || !selectedIDs.isEmpty else { return }
        let valid = Set(items.map(\.id))
        if !pendingIDs.isEmpty { pendingIDs.removeAll { !valid.contains($0) } }
        if !selectedIDs.isEmpty { selectedIDs.removeAll { !valid.contains($0) } }
    }

    func pasteNext(
        in items: [ClipboardItem],
        uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        paste: (ClipboardItem) -> Bool
    ) {
        guard !isPasting, uptime() >= nextAllowedTime else { return }
        prune(using: items)
        guard let id = pendingIDs.first, let item = items.first(where: { $0.id == id }) else { return }
        isPasting = true
        defer { isPasting = false }
        // 直前の⌘Vが届く前に次の内容でペーストボードを上書きしない。
        guard paste(item), pendingIDs.first == id else { return }
        nextAllowedTime = uptime() + AppConstants.Paste.delayBeforeSendingCommandV + 0.10
        pendingIDs.removeFirst()
    }
}
