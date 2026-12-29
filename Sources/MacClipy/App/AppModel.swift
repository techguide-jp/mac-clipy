import AppKit
import Defaults
import KeyboardShortcuts
import Observation

@MainActor
@Observable
final class AppModel {
    private struct ClipboardSourceContext {
        let bundleIdentifier: String?
        let canCaptureNow: Bool
    }

    let settingsModel: SettingsModel
    let historyModel: ClipboardHistoryModel
    let favoritesModel: FavoritesModel
    let historyPopupModel: HistoryPopupModel
    let appUpdater: AppUpdater
    let monthlyMessageCenter = MonthlyMessageCenter()

    private var monitor: ClipboardMonitor?
    private var statusItemController: StatusItemController?
    private var floatingPanelController: FloatingPanelController?
    @ObservationIgnored private var settingsWindowController: SettingsWindowController?
    @ObservationIgnored private var onboardingWindowController: OnboardingWindowController?
    @ObservationIgnored private let developmentCrashReporter = DevelopmentCrashReporter()
    @ObservationIgnored private let anonymousAnalyticsRecorder: (any AnonymousAnalyticsRecording)?
    @ObservationIgnored private var analyticsTask: Task<Void, Never>?
    @ObservationIgnored private var monthlyMessageTask: Task<Void, Never>?
    @ObservationIgnored private var monthlyMessageWindowController: MonthlyMessageWindowController?
    private var pasteDestinationApplication: NSRunningApplication?
    var isKeyboardHelpPresented = false
    var developmentCrashReport: DevelopmentCrashReport?
    var selectedSettingsTab: SettingsTab = .general

    var isPaused: Bool {
        monitor?.isPaused == true
    }

    convenience init() {
        let settingsModel = SettingsModel()
        self.init(
            settingsModel: settingsModel,
            historyModel: ClipboardHistoryModel(),
            favoritesModel: FavoritesModel(),
            appUpdater: AppUpdater(),
            anonymousAnalyticsRecorder: AnonymousAnalyticsFactory.make(settingsModel: settingsModel)
        )
    }

    convenience init(
        anonymousAnalyticsRecorder: any AnonymousAnalyticsRecording,
        historyModel: ClipboardHistoryModel,
        favoritesModel: FavoritesModel,
        appUpdater: AppUpdater
    ) {
        self.init(
            settingsModel: SettingsModel(),
            historyModel: historyModel,
            favoritesModel: favoritesModel,
            appUpdater: appUpdater,
            anonymousAnalyticsRecorder: anonymousAnalyticsRecorder
        )
    }

    private init(
        settingsModel: SettingsModel,
        historyModel: ClipboardHistoryModel,
        favoritesModel: FavoritesModel,
        appUpdater: AppUpdater,
        anonymousAnalyticsRecorder: (any AnonymousAnalyticsRecording)?
    ) {
        self.settingsModel = settingsModel
        self.historyModel = historyModel
        self.favoritesModel = favoritesModel
        self.appUpdater = appUpdater
        self.anonymousAnalyticsRecorder = anonymousAnalyticsRecorder
        let popupModel = HistoryPopupModel(historyModel: historyModel, favoritesModel: favoritesModel)
        historyPopupModel = popupModel
        popupModel.onChoose = { [weak self] item in
            self?.copyAndPaste(item)
        }
        popupModel.onSequenceStarted = { [weak self] in
            guard let app = self?.pasteDestinationApplication, !app.isTerminated else { return }
            NSApp.yieldActivation(to: app)
            app.activate(from: .current, options: PasteController.previousApplicationActivationOptions)
        }
        popupModel.onSettingsRequested = { [weak self] in
            self?.showSettings()
        }
        popupModel.onHelpRequested = { [weak self] in
            self?.showKeyboardHelp()
        }
        popupModel.onPresented = { [weak self] initialMode in
            self?.recordPanelPresentation(initialMode)
        }
        popupModel.onSearchSession = { [weak self] in
            self?.anonymousAnalyticsRecorder?.recordFeatureUsage(.searchSession, at: Date())
        }
        popupModel.onItemUsed = { [weak self] itemSource in
            self?.anonymousAnalyticsRecorder?.recordFeatureUsage(itemSource.feature, at: Date())
        }
        popupModel.onFavoriteManagement = { [weak self] in
            self?.anonymousAnalyticsRecorder?.recordFeatureUsage(.favoriteManagement, at: Date())
        }
        favoritesModel.onFavoriteManagement = { [weak self] in
            let date = Date()
            self?.anonymousAnalyticsRecorder?.recordFeatureUsage(.favoriteManagement, at: date)
            self?.recordEngagement(at: date)
        }
        settingsWindowController = SettingsWindowController(appModel: self)
        setupMonthlyMessages()
        onboardingWindowController = OnboardingWindowController(
            isAccessibilityTrusted: { PasteController.isAccessibilityTrusted },
            requestAccessibilityPermission: { PasteController.requestAccessibilityPermission() },
            onDismiss: { OnboardingState.markCompleted() }
        )
    }

    func applicationDidFinishLaunching() {
        NSApp.setActivationPolicy(.accessory)
        rememberFrontmostApplication()
        let previousCrashReport = developmentCrashReporter.startLaunch()
        let shouldShowOnboarding = OnboardingState.shouldPresentAtLaunch()

        let startup = LocalDataLoader.load(history: historyModel, favorites: favoritesModel)
        settingsModel.reload()
        if !startup.warnings.isEmpty {
            showAlert(title: L10n.tr("alert.initializationFailed.title"), message: startup.warnings.joined(separator: "\n\n"))
        }

        setupClipboardMonitor()
        monitor?.setPaused(startup.settingsFailed)
        setupFloatingPanel()
        setupStatusItem()
        setupKeyboardShortcuts()
        analyticsTask = Task { [weak self] in
            await self?.anonymousAnalyticsRecorder?.recordLaunch(at: Date())
        }

        if shouldShowOnboarding {
            showOnboarding()
        } else if let previousCrashReport {
            showDevelopmentCrashReport(previousCrashReport)
        }
        monthlyMessageTask = Task { [weak self] in
            await self?.monthlyMessageCenter.refresh()
            self?.refreshStatusMenu()
        }
    }

    func applicationWillTerminate() {
        analyticsTask?.cancel()
        monthlyMessageTask?.cancel()
        monitor?.stop()
        developmentCrashReporter.markCleanTermination()
    }

    func applicationDidActivate(_ application: NSRunningApplication) {
        monitor?.applicationDidActivate(bundleIdentifier: application.bundleIdentifier)
        rememberPasteDestination(application)
    }

    func applicationDidConfirmRunning(at date: Date = Date()) async {
        monitor?.purgeExpired()
        await anonymousAnalyticsRecorder?.recordRunning(at: date)
        await monthlyMessageCenter.refresh()
        refreshStatusMenu()
    }

    func showHistoryPopup() {
        let clipboardSource = rememberFrontmostApplication()
        syncCurrentClipboard(from: clipboardSource)
        floatingPanelController?.show(at: NSEvent.mouseLocation, initialMode: .all)
    }

    func showFavoritePopup() {
        let clipboardSource = rememberFrontmostApplication()
        syncCurrentClipboard(from: clipboardSource)
        floatingPanelController?.show(at: NSEvent.mouseLocation, initialMode: .favorites)
    }

    func showSettings() {
        settingsWindowController?.show()
    }

    func showAbout() {
        settingsWindowController?.show(tab: .about)
    }

    func showKeyboardHelp() {
        floatingPanelController?.close()
        developmentCrashReport = nil
        settingsWindowController?.showKeyboardHelp()
    }

    func showOnboarding() {
        floatingPanelController?.close()
        onboardingWindowController?.show()
    }

    func checkForUpdates() {
        appUpdater.checkForUpdates()
    }

    func showDevelopmentCrashReport(_ report: DevelopmentCrashReport) {
        floatingPanelController?.close()
        isKeyboardHelpPresented = false
        settingsWindowController?.show()
        developmentCrashReport = report
    }

    func refreshStatusMenu() {
        statusItemController?.rebuild()
    }

    func refreshHistory() {
        historyModel.refreshFromStore()
        floatingPanelController?.refresh()
        refreshStatusMenu()
    }

    private func setupClipboardMonitor() {
        monitor = ClipboardMonitor(
            store: historyModel.store,
            excludedBundleIdentifiers: { [weak self] in
                self?.settingsModel.excludedBundleIdentifiers ?? SettingsDefaults.defaultExcludedBundleIdentifiers
            },
            shouldCaptureImages: { [weak self] in self?.settingsModel.captureImages == true },
            onChange: { [weak self] in self?.refreshHistory() }
        )
        monitor?.start()
    }

    private func setupFloatingPanel() {
        floatingPanelController = FloatingPanelController(model: historyPopupModel) { [weak self] in
            self?.monthlyMessageCenter.retryAfterDismissal()
        }
    }

    private func setupStatusItem() {
        let controller = StatusItemController(
            historyModel: historyModel,
            monitorState: { [weak self] in self?.isPaused == true },
            onCopyHistoryItem: { [weak self] item in
                self?.useHistoryItemFromMenu(item)
            },
            onPasteNext: { [weak self] in self?.pasteNext() },
            onShowHistory: { [weak self] in self?.showHistoryPopup() },
            onShowFavorites: { [weak self] in self?.showFavoritePopup() },
            onShowHelp: { [weak self] in self?.showKeyboardHelp() },
            onShowOnboarding: { [weak self] in self?.showOnboarding() },
            onTogglePause: { [weak self] in self?.togglePause() },
            onClearHistory: { [weak self] in self?.clearHistory() },
            onShowSettings: { [weak self] in self?.showSettings() },
            onShowAbout: { [weak self] in self?.showAbout() },
            onShowMonthlyMessage: { [weak self] in self?.showMonthlyMessage() },
            hasUnreadMonthlyMessage: { [weak self] in self?.monthlyMessageCenter.hasUnreadMessage == true },
            canCheckForUpdates: { [weak self] in self?.appUpdater.canCheckForUpdates == true },
            onCheckForUpdates: { [weak self] in self?.checkForUpdates() },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        controller.install()
        statusItemController = controller
    }
}

extension AppModel {
    private func setupKeyboardShortcuts() {
        KeyboardShortcuts.onKeyUp(for: .showHistory) { [weak self] in
            Task { @MainActor in
                self?.showHistoryPopup()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .showFavorites) { [weak self] in
            Task { @MainActor in
                self?.showFavoritePopup()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .showHelp) { [weak self] in
            Task { @MainActor in
                self?.showKeyboardHelp()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .pasteNext) { [weak self] in
            guard SequenceShortcut.available != nil else { return }
            Task { @MainActor in self?.pasteNext() }
        }
        updateSequenceShortcut()
        historyModel.sequence.onPendingChange = { [weak self] activityChanged in
            if activityChanged { self?.updateSequenceShortcut() }
            self?.refreshStatusMenu()
        }
    }

    func updateSequenceShortcut() {
        SequenceShortcut.update(active: !historyModel.sequence.pendingIDs.isEmpty)
    }

    private func pasteNext() {
        monitor?.purgeExpired()
        historyModel.sequence.pasteNext(in: historyModel.items) { item in
            rememberFrontmostApplication()
            floatingPanelController?.close()
            return copyAndPaste(item)
        }
    }

    private func togglePause() {
        guard let monitor else {
            return
        }

        monitor.setPaused(!monitor.isPaused)
        refreshStatusMenu()
    }

    private func clearHistory() {
        let alert = NSAlert()
        alert.messageText = L10n.tr("alert.clearHistory.title")
        alert.informativeText = L10n.tr("alert.clearHistory.message")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.tr("button.deleteHistoryOnly"))
        alert.addButton(withTitle: L10n.tr("button.deleteHistoryAndFavorites"))
        alert.addButton(withTitle: L10n.tr("button.cancel"))

        do {
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                try historyModel.clear()
            case .alertSecondButtonReturn:
                try favoritesModel.store.requireWritable()
                try historyModel.clear()
                try favoritesModel.store.clear()
                favoritesModel.refreshFromStore()
            default:
                return
            }

            floatingPanelController?.refresh()
            refreshStatusMenu()
        } catch {
            showAlert(title: L10n.tr("alert.clearHistoryFailed.title"), message: error.localizedDescription)
        }
    }

    @discardableResult
    private func copyAndPaste(_ item: ClipboardItem) -> Bool {
        guard let monitor else {
            return false
        }

        do {
            try monitor.copyToPasteboard(item)
            historyModel.refreshFromStore()
            switch PasteController.pasteIntoPreviousApplication(pasteDestinationApplication) {
            case .scheduled:
                return true
            case .permissionRequired:
                showAccessibilityPermissionAlert()
            case .destinationUnavailable:
                showAlert(
                    title: L10n.tr("alert.copy.title"),
                    message: L10n.tr("alert.pasteDestinationUnavailable.message")
                )
            case .activationFailed:
                showAlert(
                    title: L10n.tr("alert.copy.title"),
                    message: L10n.tr("alert.pasteDestinationActivationFailed.message")
                )
            }
        } catch {
            showAlert(title: L10n.tr("alert.pasteFailed.title"), message: error.localizedDescription)
        }
        return false
    }

    func useHistoryItemFromMenu(_ item: ClipboardItem) {
        anonymousAnalyticsRecorder?.recordFeatureUsage(.historyItemUse, at: Date())
        recordEngagement()
        copyAndPaste(item)
    }

    private func recordPanelPresentation(_ initialMode: HistoryPopupInitialMode) {
        let feature: AnalyticsFeature = initialMode == .favorites ? .favoritesPanel : .historyPanel
        anonymousAnalyticsRecorder?.recordFeatureUsage(feature, at: Date())
        recordEngagement()
    }

    private func recordEngagement(at date: Date = Date()) {
        Task { [weak self] in
            await self?.anonymousAnalyticsRecorder?.recordEngagement(at: date)
        }
    }

    private func syncCurrentClipboard(from source: ClipboardSourceContext) {
        if source.canCaptureNow {
            monitor?.captureCurrentPasteboardIfNeeded(sourceBundleID: source.bundleIdentifier)
        }
        historyModel.refreshFromStore()
    }

    @discardableResult
    private func rememberFrontmostApplication() -> ClipboardSourceContext {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication else {
            return ClipboardSourceContext(bundleIdentifier: nil, canCaptureNow: false)
        }

        if frontmostApplication.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            rememberPasteDestination(frontmostApplication)
            return ClipboardSourceContext(bundleIdentifier: frontmostApplication.bundleIdentifier, canCaptureNow: true)
        }

        return ClipboardSourceContext(bundleIdentifier: nil, canCaptureNow: false)
    }

    private func rememberPasteDestination(_ application: NSRunningApplication) {
        // MacClipyやメニューバー常駐アプリの操作で、実際の貼り付け先を上書きしない。
        guard Self.shouldRememberPasteDestination(
            processIdentifier: application.processIdentifier,
            activationPolicy: application.activationPolicy,
            isTerminated: application.isTerminated
        ) else {
            return
        }

        pasteDestinationApplication = application
    }

    static func shouldRememberPasteDestination(
        processIdentifier: pid_t,
        activationPolicy: NSApplication.ActivationPolicy,
        isTerminated: Bool,
        currentProcessIdentifier: pid_t = ProcessInfo.processInfo.processIdentifier
    ) -> Bool {
        processIdentifier != currentProcessIdentifier
            && activationPolicy == .regular
            && !isTerminated
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.tr("button.ok"))
        alert.runModal()
    }

    private func showAccessibilityPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = L10n.tr("alert.accessibilityPermission.title")
        alert.informativeText = L10n.tr("alert.accessibilityPermission.message")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.tr("button.openSystemSettings"))
        alert.addButton(withTitle: L10n.tr("button.cancel"))

        if alert.runModal() == .alertFirstButtonReturn {
            PasteController.requestAccessibilityPermission()
        }
    }
}

extension AppModel {
    private func setupMonthlyMessages() {
        monthlyMessageWindowController = MonthlyMessageWindowController(center: monthlyMessageCenter)
        monthlyMessageCenter.onMarkedPresented = { [weak self] in self?.refreshStatusMenu() }
        monthlyMessageCenter.onAutomaticPresentation = { [weak self] in
            guard let self, let monthlyMessageWindowController, !Defaults[.isOnboardingPending],
                  onboardingWindowController?.isVisible != true, settingsWindowController?.isVisible != true,
                  floatingPanelController?.isVisible != true, NSApp.keyWindow == nil, NSApp.modalWindow == nil else {
                return false
            }
            monthlyMessageWindowController.show(automatically: true)
            return true
        }
    }

    func showMonthlyMessage() {
        monthlyMessageWindowController?.show(automatically: false)
        monthlyMessageTask = Task { [weak self] in
            await self?.monthlyMessageCenter.refresh(automatically: false, force: true)
            self?.monthlyMessageCenter.markPresented()
            self?.refreshStatusMenu()
        }
    }
}
