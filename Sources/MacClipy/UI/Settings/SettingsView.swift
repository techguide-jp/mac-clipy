import KeyboardShortcuts
import LaunchAtLogin
import SwiftUI

struct SettingsView: View {
    @Bindable var appModel: AppModel
    @State private var favoriteSearchFocusRevision = 0

    var body: some View {
        TabView(selection: $appModel.selectedSettingsTab) {
            GeneralSettingsView(
                settingsModel: appModel.settingsModel,
                historyModel: appModel.historyModel,
                updater: appModel.appUpdater,
                monthlyMessageCenter: appModel.monthlyMessageCenter,
                onHistoryChange: appModel.refreshHistory,
                onShowMonthlyMessage: appModel.showMonthlyMessage,
                onShortcutChange: {
                    appModel.updateSequenceShortcut()
                    appModel.refreshStatusMenu()
                },
                onShowOnboarding: appModel.showOnboarding,
                onShowKeyboardHelp: appModel.showKeyboardHelp
            )
            .tabItem {
                Label(L10n.tr("settings.tab.general"), systemImage: "gearshape")
            }
            .tag(SettingsTab.general)

            FavoritesManagementView(
                model: appModel.favoritesModel,
                searchFocusRevision: favoriteSearchFocusRevision
            )
            .tabItem {
                Label(L10n.tr("settings.tab.favorites"), systemImage: "star")
            }
            .tag(SettingsTab.favorites)

            ExcludedAppsSettingsView(model: appModel.settingsModel)
                .tabItem {
                    Label(L10n.tr("settings.tab.excludedApps"), systemImage: "eye.slash")
                }
                .tag(SettingsTab.excludedApps)

            AboutSettingsView()
                .tabItem {
                    Label(L10n.tr("settings.tab.about"), systemImage: "info.circle")
                }
                .tag(SettingsTab.about)
        }
        .padding(16)
        .frame(width: 820, height: 580)
        .sheet(isPresented: $appModel.isKeyboardHelpPresented) {
            KeyboardHelpView {
                appModel.isKeyboardHelpPresented = false
            }
        }
        .sheet(item: $appModel.developmentCrashReport) { report in
            DevelopmentCrashReportView(report: report) {
                appModel.developmentCrashReport = nil
            }
        }
        .background(
            KeyboardEventBridge { event, isTextEditing, _ in
                SettingsKeyAction.handle(
                    event: event,
                    isTextEditing: isTextEditing,
                    selectTab: { appModel.selectedSettingsTab = $0 },
                    focusFavoritesSearch: {
                        favoriteSearchFocusRevision += 1
                    },
                    showHelp: appModel.showKeyboardHelp
                )
            }
        )
    }
}

private struct AboutSettingsView: View {
    private var versionDescription: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        guard let version, !version.isEmpty else {
            return L10n.tr("settings.about.versionUnknown")
        }
        guard let build, !build.isEmpty else {
            return L10n.tr("settings.about.version", version)
        }
        return L10n.tr("settings.about.versionWithBuild", version, build)
    }

    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(L10n.tr("settings.about.appName"))
                    .font(.system(size: 28, weight: .bold))
                Text(versionDescription)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                Text(L10n.tr("settings.about.operatedBy"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(L10n.tr("settings.about.operatorName"))
                    .font(.headline)
            }

            HStack(spacing: 12) {
                Link(destination: AppConstants.Support.operatorInformationURL) {
                    Label(L10n.tr("settings.about.operatorLink"), systemImage: "building.2")
                }

                Link(destination: AppConstants.Support.contactURL) {
                    Label(L10n.tr("settings.about.contactLink"), systemImage: "envelope")
                }
                .buttonStyle(.borderedProminent)
            }

            Text(L10n.tr("settings.about.externalLinkHelp"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

private struct GeneralSettingsView: View {
    @Bindable var settingsModel: SettingsModel
    let historyModel: ClipboardHistoryModel
    @Bindable var updater: AppUpdater
    @Bindable var monthlyMessageCenter: MonthlyMessageCenter
    let onHistoryChange: () -> Void
    let onShowMonthlyMessage: () -> Void
    let onShortcutChange: () -> Void
    let onShowOnboarding: () -> Void
    let onShowKeyboardHelp: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsSection(
                    title: L10n.tr("settings.general.startup.title"),
                    description: L10n.tr("settings.general.startup.help"),
                    systemImage: "power"
                ) {
                    settingRow(title: L10n.tr("settings.launchAtLogin")) {
                        LaunchAtLogin.Toggle {
                            Text(L10n.tr("settings.launchAtLogin"))
                        }
                        .labelsHidden()
                    }
                }

                historySection

                SettingsSection(
                    title: L10n.tr("settings.general.shortcuts.title"),
                    description: L10n.tr("settings.general.shortcuts.help"),
                    systemImage: "keyboard"
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        settingRow(title: L10n.tr("settings.shortcut.title")) {
                            KeyboardShortcuts.Recorder(
                                for: .showHistory,
                                onChange: { _ in onShortcutChange() }
                            )
                        }

                        settingRow(title: L10n.tr("settings.favoriteShortcut.title")) {
                            KeyboardShortcuts.Recorder(
                                for: .showFavorites,
                                onChange: { _ in onShortcutChange() }
                            )
                        }

                        settingRow(title: L10n.tr("settings.sequenceShortcut.title")) {
                            KeyboardShortcuts.Recorder(for: .pasteNext, onChange: { _ in onShortcutChange() })
                        }

                        settingRow(title: L10n.tr("settings.helpShortcut.title")) {
                            KeyboardShortcuts.Recorder(
                                for: .showHelp,
                                onChange: { _ in onShortcutChange() }
                            )
                        }
                    }
                }

                SettingsSection(
                    title: L10n.tr("settings.updates.title"),
                    description: L10n.tr("settings.updates.help"),
                    systemImage: "arrow.triangle.2.circlepath"
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        settingRow(title: L10n.tr("settings.updates.automaticChecks")) {
                            Toggle(
                                L10n.tr("settings.updates.automaticChecks"),
                                isOn: Binding(
                                    get: { updater.automaticallyChecksForUpdates },
                                    set: { updater.automaticallyChecksForUpdates = $0 }
                                )
                            )
                            .labelsHidden()
                        }

                        settingRow(title: L10n.tr("settings.updates.automaticDownloads")) {
                            Toggle(
                                L10n.tr("settings.updates.automaticDownloads"),
                                isOn: Binding(
                                    get: { updater.automaticallyDownloadsUpdates },
                                    set: { updater.automaticallyDownloadsUpdates = $0 }
                                )
                            )
                            .labelsHidden()
                            .disabled(!updater.allowsAutomaticUpdates)
                        }

                        Button {
                            updater.checkForUpdates()
                        } label: {
                            Label(L10n.tr("settings.updates.checkNow"), systemImage: "arrow.down.circle")
                        }
                        .disabled(!updater.canCheckForUpdates)
                    }
                }

                SettingsSection(
                    title: L10n.tr("monthly.settingsTitle"),
                    description: L10n.tr("monthly.settingsHelp"),
                    systemImage: "envelope"
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(L10n.tr("monthly.enabled"), isOn: $monthlyMessageCenter.isAutomaticMessagesEnabled)
                        Button(L10n.tr("menu.monthlyMessage"), action: onShowMonthlyMessage)
                    }
                }

                SettingsSection(
                    title: L10n.tr("settings.analytics.title"),
                    description: L10n.tr("settings.analytics.help"),
                    systemImage: "chart.bar.xaxis"
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        settingRow(title: L10n.tr("settings.analytics.enabled")) {
                            Toggle(
                                L10n.tr("settings.analytics.enabled"),
                                isOn: Binding(
                                    get: { settingsModel.isAnonymousAnalyticsEnabled },
                                    set: { settingsModel.setAnonymousAnalyticsEnabled($0) }
                                )
                            )
                            .labelsHidden()
                        }

                        Text(L10n.tr("settings.analytics.dataDescription"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Link(destination: AppConstants.Support.privacyURL) {
                            Label(
                                L10n.tr("settings.analytics.privacyPolicy"),
                                systemImage: "hand.raised"
                            )
                        }
                    }
                }

                SettingsSection(
                    title: L10n.tr("settings.general.guide.title"),
                    description: L10n.tr("settings.general.guide.help"),
                    systemImage: "book.closed"
                ) {
                    HStack(spacing: 10) {
                        Button(action: onShowOnboarding) {
                            Label(L10n.tr("settings.general.guide.show"), systemImage: "play.rectangle")
                        }

                        Button(action: onShowKeyboardHelp) {
                            Label(L10n.tr("settings.general.guide.keyboardHelp"), systemImage: "keyboard")
                        }

                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    private var historySection: some View {
        SettingsSection(
            title: L10n.tr("settings.history.title"),
            description: L10n.tr("settings.history.help"),
            systemImage: "clock.arrow.circlepath"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                settingRow(title: L10n.tr("settings.history.retention")) {
                    Picker(
                        L10n.tr("settings.history.retention"),
                        selection: Binding(get: { historyModel.retention }, set: { changeRetention($0) })
                    ) {
                        ForEach(HistoryRetention.allCases, id: \.self) { value in
                            Text(verbatim: value.title).tag(value)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 142, alignment: .leading)
                }
                settingRow(title: L10n.tr("settings.history.captureImages")) {
                    Toggle(L10n.tr("settings.history.captureImages"), isOn: $settingsModel.captureImages)
                        .labelsHidden()
                }
                Text(L10n.tr("settings.history.imageLimits"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func changeRetention(_ value: HistoryRetention) {
        guard value != historyModel.retention else { return }
        let count = historyModel.countExpiring(with: value)
        if count > 0 {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.tr("history.retention.confirm", count)
            alert.informativeText = L10n.tr("history.retention.detail", value.title)
            alert.addButton(withTitle: L10n.tr("button.cancel"))
            alert.addButton(withTitle: L10n.tr("history.retention.apply")).hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        do {
            try historyModel.updateRetention(value)
            onHistoryChange()
        } catch {
            let alert = NSAlert()
            alert.messageText = L10n.tr("settings.status.saveFailed", error.localizedDescription)
            alert.runModal()
        }
    }

    private func settingRow(title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 16) {
            Text(verbatim: title)
                .frame(width: 220, alignment: .leading)

            control()

            Spacer()
        }
    }
}

private struct SettingsSection<Content: View>: View {
    let title: String
    let description: String
    let systemImage: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title)
                        .font(.headline)
                    Text(verbatim: description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            content()
                .padding(.leading, 42)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        }
    }
}
