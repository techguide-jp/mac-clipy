import Foundation

struct LocalDataLoader {
    let warnings: [String]
    let settingsFailed: Bool

    @MainActor
    static func load(
        history: ClipboardHistoryModel,
        favorites: FavoritesModel,
        migrateSettings: () throws -> Void = { try SettingsMigration.migrateIfNeeded() }
    ) -> Self {
        var warnings: [String] = []
        let settingsFailed: Bool
        do {
            try migrateSettings()
            settingsFailed = false
        } catch {
            // 以前の除外設定が不明なまま自動保存を開始しない。
            settingsFailed = true
            warnings.append(L10n.tr("alert.settingsReadFailed.message"))
        }
        // 片方の破損で正常なファイルまで未読のまま編集可能にしない。
        do { try history.load() } catch { warnings.append(error.localizedDescription) }
        do { try favorites.load() } catch { warnings.append(error.localizedDescription) }
        return Self(warnings: warnings, settingsFailed: settingsFailed)
    }
}
