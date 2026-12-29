import AppKit
import KeyboardShortcuts

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    enum CommandItem: Equatable {
        case settings
        case about
        case onboarding
        case checkForUpdates
        case help
        case search
        case favorites
        case pause
        case clearHistory
        case separator
        case quit
    }

    static let commandItemOrder: [CommandItem] = [
        .settings,
        .about,
        .onboarding,
        .checkForUpdates,
        .help,
        .search,
        .favorites,
        .pause,
        .clearHistory,
        .separator,
        .quit
    ]

    static let menuBarIconSymbolName = "clipboard"
    static let statusItemLength = NSStatusItem.squareLength

    private let historyModel: ClipboardHistoryModel
    private let monitorState: () -> Bool
    private let onCopyHistoryItem: (ClipboardItem) -> Void
    private let onPasteNext: () -> Void
    private let onShowHistory: () -> Void
    private let onShowFavorites: () -> Void
    private let onShowHelp: () -> Void
    private let onShowOnboarding: () -> Void
    private let onTogglePause: () -> Void
    private let onClearHistory: () -> Void
    private let onShowSettings: () -> Void
    private let onShowAbout: () -> Void
    private let onShowMonthlyMessage: () -> Void
    private let hasUnreadMonthlyMessage: () -> Bool
    private let canCheckForUpdates: () -> Bool
    private let onCheckForUpdates: () -> Void
    private let onQuit: () -> Void

    private var statusItem: NSStatusItem?

    init(
        historyModel: ClipboardHistoryModel,
        monitorState: @escaping () -> Bool,
        onCopyHistoryItem: @escaping (ClipboardItem) -> Void,
        onPasteNext: @escaping () -> Void,
        onShowHistory: @escaping () -> Void,
        onShowFavorites: @escaping () -> Void,
        onShowHelp: @escaping () -> Void,
        onShowOnboarding: @escaping () -> Void,
        onTogglePause: @escaping () -> Void,
        onClearHistory: @escaping () -> Void,
        onShowSettings: @escaping () -> Void,
        onShowAbout: @escaping () -> Void,
        onShowMonthlyMessage: @escaping () -> Void,
        hasUnreadMonthlyMessage: @escaping () -> Bool,
        canCheckForUpdates: @escaping () -> Bool,
        onCheckForUpdates: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.historyModel = historyModel
        self.monitorState = monitorState
        self.onCopyHistoryItem = onCopyHistoryItem
        self.onPasteNext = onPasteNext
        self.onShowHistory = onShowHistory
        self.onShowFavorites = onShowFavorites
        self.onShowHelp = onShowHelp
        self.onShowOnboarding = onShowOnboarding
        self.onTogglePause = onTogglePause
        self.onClearHistory = onClearHistory
        self.onShowSettings = onShowSettings
        self.onShowAbout = onShowAbout
        self.onShowMonthlyMessage = onShowMonthlyMessage
        self.hasUnreadMonthlyMessage = hasUnreadMonthlyMessage
        self.canCheckForUpdates = canCheckForUpdates
        self.onCheckForUpdates = onCheckForUpdates
        self.onQuit = onQuit
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: Self.statusItemLength)
        statusItem = item

        if let button = item.button {
            if let icon = Self.makeMenuBarIcon() {
                button.image = icon
                button.imagePosition = .imageOnly
                button.title = ""
            } else {
                button.image = nil
                button.imagePosition = .noImage
                button.title = "MacClipy"
            }
            button.toolTip = "MacClipy"
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        rebuild()
    }

    private static func makeMenuBarIcon() -> NSImage? {
        guard let image = NSImage(systemSymbolName: menuBarIconSymbolName, accessibilityDescription: "MacClipy") else {
            return nil
        }

        image.isTemplate = true
        return image
    }

    func menuNeedsUpdate(_: NSMenu) {
        rebuild(previewImages: true)
    }

    func rebuild(previewImages: Bool = false) {
        guard let menu = statusItem?.menu else {
            return
        }

        menu.removeAllItems()
        addSequenceItems(to: menu)
        addHistoryItems(to: menu, previewImages: previewImages)
        menu.addItem(.separator())
        addStatusItems(to: menu)
        menu.addItem(.separator())
        addCommandItems(to: menu)
    }

    private func addSequenceItems(to menu: NSMenu) {
        let remaining = historyModel.sequence.pendingIDs.count
        statusItem?.length = remaining > 0 ? NSStatusItem.variableLength : Self.statusItemLength
        if let button = statusItem?.button, button.image != nil {
            button.imagePosition = remaining > 0 ? .imageLeading : .imageOnly
            button.title = remaining > 0 ? " \(remaining)" : ""
        }
        guard remaining > 0 else { return }
        let next = NSMenuItem(
            title: L10n.tr("sequence.next", remaining, SequenceShortcut.displayName),
            action: #selector(pasteNext), keyEquivalent: ""
        )
        next.target = self
        menu.addItem(next)
        let stop = NSMenuItem(title: L10n.tr("sequence.stop"), action: #selector(stopSequence), keyEquivalent: "")
        stop.target = self
        menu.addItem(stop)
        menu.addItem(.separator())
    }

    @objc private func pasteNext() {
        onPasteNext()
    }

    @objc private func stopSequence() {
        historyModel.sequence.cancel()
    }

    private func addHistoryItems(to menu: NSMenu, previewImages: Bool) {
        if historyModel.items.isEmpty {
            let emptyItem = NSMenuItem(title: L10n.tr("menu.emptyHistory"), action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
            return
        }

        for (index, item) in historyModel.items.prefix(AppConstants.MenuBar.recentHistoryItemLimit).enumerated() {
            let menuNumber = index + 1
            let menuItem = NSMenuItem(
                title: "\(menuNumber). \(item.menuTitle)",
                action: #selector(copyMenuItem(_:)),
                keyEquivalent: index < AppConstants.MenuBar.keyEquivalentItemLimit ? "\(menuNumber)" : ""
            )
            menuItem.target = self
            menuItem.representedObject = item.id.uuidString
            if let url = historyModel.store.imageURL(for: item) {
                menuItem.image = NSImage(systemSymbolName: "photo", accessibilityDescription: item.menuTitle)
                if previewImages { loadPreview(url, for: menuItem) }
            }
            menu.addItem(menuItem)
        }
    }

    private func loadPreview(_ url: URL, for menuItem: NSMenuItem) {
        Task { [weak menuItem] in
            guard let thumbnail = await ClipboardThumbnailLoader.shared.load(url, maxPixels: 48),
                  let menuItem, menuItem.menu != nil else { return }
            let size = NSSize(width: CGFloat(thumbnail.width) / 2, height: CGFloat(thumbnail.height) / 2)
            menuItem.image = NSImage(cgImage: thumbnail, size: size)
        }
    }

    private func addStatusItems(to menu: NSMenu) {
        let hotKeyItem = NSMenuItem(
            title: L10n.tr("menu.hotKey", shortcutDisplayName(for: .showHistory)),
            action: nil,
            keyEquivalent: ""
        )
        hotKeyItem.isEnabled = false
        menu.addItem(hotKeyItem)

        let favoriteHotKeyItem = NSMenuItem(
            title: L10n.tr("menu.favoriteHotKey", shortcutDisplayName(for: .showFavorites)),
            action: nil,
            keyEquivalent: ""
        )
        favoriteHotKeyItem.isEnabled = false
        menu.addItem(favoriteHotKeyItem)

        let helpHotKeyItem = NSMenuItem(
            title: L10n.tr("menu.helpHotKey", shortcutDisplayName(for: .showHelp)),
            action: nil,
            keyEquivalent: ""
        )
        helpHotKeyItem.isEnabled = false
        menu.addItem(helpHotKeyItem)

        if monitorState() {
            let pausedItem = NSMenuItem(title: L10n.tr("menu.pauseStatus"), action: nil, keyEquivalent: "")
            pausedItem.isEnabled = false
            menu.addItem(pausedItem)
        }
    }

    private func addCommandItems(to menu: NSMenu) {
        let title = L10n.tr(hasUnreadMonthlyMessage() ? "menu.monthlyMessageUnread" : "menu.monthlyMessage")
        let monthlyItem = NSMenuItem(title: title, action: #selector(showMonthlyMessage), keyEquivalent: "")
        monthlyItem.target = self
        menu.addItem(monthlyItem)
        for item in Self.commandItemOrder {
            switch item {
            case .settings:
                let menuItem = NSMenuItem(title: L10n.tr("menu.settings"), action: #selector(showSettings), keyEquivalent: ",")
                menuItem.target = self
                menu.addItem(menuItem)
            case .about:
                let menuItem = NSMenuItem(
                    title: L10n.tr("menu.about"),
                    action: #selector(showAbout),
                    keyEquivalent: ""
                )
                menuItem.target = self
                menu.addItem(menuItem)
            case .onboarding:
                let menuItem = NSMenuItem(
                    title: L10n.tr("menu.onboarding"),
                    action: #selector(showOnboarding),
                    keyEquivalent: ""
                )
                menuItem.target = self
                menu.addItem(menuItem)
            case .checkForUpdates:
                let menuItem = NSMenuItem(
                    title: L10n.tr("menu.checkForUpdates"),
                    action: #selector(checkForUpdates),
                    keyEquivalent: ""
                )
                menuItem.target = self
                menuItem.isEnabled = canCheckForUpdates()
                menu.addItem(menuItem)
            case .help:
                let menuItem = NSMenuItem(title: L10n.tr("menu.keyboardHelp"), action: #selector(showHelp), keyEquivalent: "/")
                menuItem.keyEquivalentModifierMask = [.command, .shift]
                menuItem.target = self
                menu.addItem(menuItem)
            case .search:
                let menuItem = NSMenuItem(title: L10n.tr("menu.search"), action: #selector(showHistory), keyEquivalent: "")
                menuItem.target = self
                menu.addItem(menuItem)
            case .favorites:
                let menuItem = NSMenuItem(title: L10n.tr("menu.favorites"), action: #selector(showFavorites), keyEquivalent: "")
                menuItem.target = self
                menu.addItem(menuItem)
            case .pause:
                let title = monitorState() ? L10n.tr("menu.pauseResume") : L10n.tr("menu.pauseStart")
                let menuItem = NSMenuItem(title: title, action: #selector(togglePause), keyEquivalent: "")
                menuItem.target = self
                menu.addItem(menuItem)
            case .clearHistory:
                let menuItem = NSMenuItem(title: L10n.tr("menu.clearHistory"), action: #selector(clearHistory), keyEquivalent: "")
                menuItem.target = self
                menuItem.isEnabled = !historyModel.items.isEmpty
                menu.addItem(menuItem)
            case .separator:
                menu.addItem(.separator())
            case .quit:
                let menuItem = NSMenuItem(title: L10n.tr("menu.quit"), action: #selector(quit), keyEquivalent: "q")
                menuItem.target = self
                menu.addItem(menuItem)
            }
        }
    }

    private func shortcutDisplayName(for name: KeyboardShortcuts.Name) -> String {
        KeyboardShortcutDisplay.displayName(for: name)
    }

    @objc private func copyMenuItem(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String,
              let id = UUID(uuidString: idString),
              let item = historyModel.items.first(where: { $0.id == id })
        else {
            return
        }

        onCopyHistoryItem(item)
    }

    @objc private func showHistory() {
        onShowHistory()
    }

    @objc private func showFavorites() {
        onShowFavorites()
    }

    @objc private func showHelp() {
        onShowHelp()
    }

    @objc private func showOnboarding() {
        onShowOnboarding()
    }

    @objc private func togglePause() {
        onTogglePause()
    }

    @objc private func clearHistory() {
        onClearHistory()
    }

    @objc private func showSettings() {
        onShowSettings()
    }

    @objc private func showAbout() {
        onShowAbout()
    }

    @objc private func showMonthlyMessage() {
        onShowMonthlyMessage()
    }

    @objc private func checkForUpdates() {
        onCheckForUpdates()
    }

    @objc private func quit() {
        onQuit()
    }
}
