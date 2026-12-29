import KeyboardShortcuts

enum KeyboardShortcutDisplay {
    static func displayName(for name: KeyboardShortcuts.Name) -> String {
        KeyboardShortcuts.getShortcut(for: name).map { "\($0)" } ?? L10n.tr("settings.shortcut.notSet")
    }
}

enum SequenceShortcut {
    static var available: KeyboardShortcuts.Shortcut? {
        let reserved: [KeyboardShortcuts.Name] = [.showHistory, .showFavorites, .showHelp]
        return resolve(KeyboardShortcuts.Name.pasteNext.shortcut, reserved: reserved.map(\.shortcut))
    }

    static func resolve(
        _ requested: KeyboardShortcuts.Shortcut?,
        reserved: [KeyboardShortcuts.Shortcut?]
    ) -> KeyboardShortcuts.Shortcut? {
        guard let requested, !reserved.contains(requested) else { return nil }
        return requested
    }

    static var displayName: String {
        available.map { "\($0)" } ?? L10n.tr("sequence.menu")
    }

    static func update(active: Bool) {
        // 同じキーを既存の操作に割り当てていた場合はその操作を優先し、メニューから順番に貼り付ける。
        KeyboardShortcuts.enable(.showHistory, .showFavorites, .showHelp)
        guard available != nil else { return }
        if active {
            KeyboardShortcuts.enable(.pasteNext)
        } else {
            KeyboardShortcuts.disable(.pasteNext)
        }
    }
}
