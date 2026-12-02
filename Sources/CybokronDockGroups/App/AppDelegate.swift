import AppIntents
import AppKit
import Combine
import DockGroupsCore
import DockGroupsWidgetModel
import OSLog

/// Owns the app's long-lived objects. The app is a menu bar utility (`LSUIElement`): it has no Dock
/// icon, and its windows open from the menu bar or when the app is opened again while running.
/// Group popups also open from the global shortcuts, Siri and Shortcuts, and `cybokrondockgroups:`
/// URLs; a group's own keyboard shortcut shows its popup, opens it or starts it
/// (`performGroupShortcut`). App launches are counted for the Most Used list while it's turned on. Standalone groups get their own
/// apps with their own Dock icons (`StandaloneController`); those run with `AgentAppDelegate`.
/// `AutoUpdater` looks for new releases on GitHub (only here, never in an agent). A second copy of
/// the app, launched while one runs, hands its URLs to the running copy and quits (`SecondCopyHandoff`).
///
/// Groups are started and finished (`ContextSwitcher`) from the popup, the menu bar menu, the group
/// window, links, Siri and Shortcuts, and started, opened or shown when a Focus with the app's
/// filter turns on (`GroupFocusFilter`, through `FocusRequestCoordinator`, never quitting anything);
/// the current group is kept in memory only (`ContextSession`).
/// Items with a launch delay wait in one `DelayedLaunches`, shared by Open All, Start, Finish, Hide
/// All and Close All, and cancelled when the app quits.
///
/// New Group from Open Apps… and Add Open Apps… (the menu bar menu, the group window, an empty
/// group's popup, `capture` links) read the open apps first, while the app the user was in is still
/// in front, and then show the capture sheet in the group window (`beginCapture`, `CaptureController`).
///
/// Triggers (a time, login, the app opening, the screens waking or sleeping) run while the app runs
/// (`TriggerController`): they start, open, show or finish groups through `AutomationBridge` with
/// `TransitionTrigger.automation`, so they never quit an app or ask a question. Links and Siri or
/// Shortcuts requests that come with the launch make it quiet, as an update's relaunch does.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Lazy, like everything that reads the files: a second copy that hands its URLs over and quits
    // (`SecondCopyHandoff`, decided before launching finishes) never loads them — and so never
    // moves an unreadable file aside under the running copy.
    private lazy var store = GroupStore(persistence: JSONFileGroupPersistence(), approvals: .onThisMac)
    private lazy var preferences = PreferencesStore(persistence: JSONFilePreferencesPersistence())
    /// The triggers (`triggers.json`, `trigger-state.json`), read when the app finishes launching
    /// (or when a link arrives before that), so a second copy that hands its URLs over reads nothing.
    private var loadedTriggers: TriggerController?
    private var triggers: TriggerController {
        if let loadedTriggers { return loadedTriggers }
        let triggers = TriggerController(groups: store, noticeSlot: noticeSlot)
        loadedTriggers = triggers
        return triggers
    }
    /// What triggers do, the way the app's own buttons do it, as `TransitionTrigger.automation`.
    private lazy var automation = AutomationBridge(actions: AutomationBridge.Actions(
        group: { [weak self] id in self?.store.group(withID: id) },
        currentGroupID: { [weak self] in self?.session.current },
        currentGroupStartTrigger: { [weak self] in self?.session.startTrigger },
        start: { [weak self] id, trigger in
            guard let self else { throw CancellationError() }
            return try await self.switcher.start(id, trigger: trigger)
        },
        finish: { [weak self] id, trigger, showsPrevious in
            guard let self else { throw CancellationError() }
            return try await self.switcher.finish(id, trigger: trigger, showsPrevious: showsPrevious)
        },
        // The app delegate lives as long as the app.
        openAll: { [unowned self] group in await self.launcher.openAll(group, source: .trigger) },
        showPopup: { [weak self] group in self?.popupController.show(groupID: group.id) }
    ))
    /// The templates (`templates.json`), read when the group window or Settings first needs them,
    /// so quitting before that reads nothing.
    private var loadedTemplates: TemplateStore?
    private var templates: TemplateStore {
        if let loadedTemplates { return loadedTemplates }
        let templates = TemplateStore(persistence: JSONFileTemplatePersistence())
        loadedTemplates = templates
        return templates
    }
    /// Open All's and Start's items that wait for their launch delay; what they couldn't open is
    /// shown once they've all had their turn.
    private lazy var delayedLaunches: DelayedLaunches = {
        let delayed = DelayedLaunches { [weak self] id in self?.store.group(withID: id) }
        delayed.onFinished = { report in LaunchReportPresenter.presentProblems(in: report) }
        return delayed
    }()
    /// A shortcut runs only while the session dictionary says the screen is unlocked; the agent's
    /// launcher has no reading, so it never runs one.
    private lazy var launcher = GroupLauncher(workspace: SystemApplicationWorkspace(), pendingLaunches: delayedLaunches, approvals: .onThisMac,
                                              screenLock: { ScreenLockSource.sessionDictionaryReading() })
    /// Close All leaves the protected apps (Settings → Switching) alone, whoever asks.
    private lazy var terminator = GroupTerminator(
        applications: SystemRunningApplications(),
        ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        protectedApps: { [weak self] in self?.preferences.preferences.protectedApps ?? ProtectedApps() },
        pendingLaunches: delayedLaunches
    )
    /// The current group and the groups started before it, forgotten when the app quits.
    private let session = ContextSession()
    /// Start and Finish, one at a time; a link's question goes through `quitRequests`, so it never
    /// shows while a quit link's does.
    private lazy var switcher = ContextSwitcher(
        store: store,
        preferences: preferences,
        session: session,
        launcher: launcher,
        terminator: terminator,
        applications: SystemRunningApplicationsListing(),
        questions: quitRequests,
        authentication: quitAuthentication
    )
    /// The widgets' snapshot (`widget-snapshot.json`); `nil` unless this is the main app. Without
    /// the app group in the signature it never writes. After each write (and after removing the
    /// file) the widgets and, on macOS 26 and later, the Control Center controls reload it: their
    /// timeline never refreshes by itself (`WidgetReloading`).
    private lazy var widgetSnapshots = WidgetSnapshotWriter(
        bundleIdentifier: Bundle.main.bundleIdentifier,
        fileURL: WidgetSnapshotLocation.current(),
        filesChanged: { WidgetReloading.reloadAll() }
    )
    private let icons = WorkspaceAppIconProvider()
    private let runningApps = RunningAppsMonitor()
    /// Records launches only while Most Used is on (asked at every launch and activation).
    private lazy var usage: UsageStore = UsageStore(
        persistence: JSONFileUsagePersistence(),
        sessionLength: TimeInterval(preferences.preferences.mostUsedSessionSeconds),
        isRecordingEnabled: { [weak self] in self?.preferences.preferences.showsMostUsed ?? false },
        suggestionPersistence: JSONFileSuggestionStatePersistence(),
        areSuggestionsEnabled: { [weak self] in self?.preferences.preferences.showsSuggestions ?? false },
        sessionClock: sessionClock,
        unreadableCopiesDirectory: JSONFileUsagePersistence.defaultLaunchesFileURL.deletingLastPathComponent()
    )
    /// The session clock's core; time per group is off by default (`keepsSessionTimes`), and then
    /// `session-times.json` is never read or written. Clear History deletes it.
    private lazy var sessionClock = SessionClock(
        persistence: JSONFileSessionTimesPersistence(),
        isRecordingEnabled: { [weak self] in self?.preferences.preferences.keepsSessionTimes ?? false },
        existingGroups: { [weak self] in
            guard let self else { return nil }
            return Set(self.store.groups.map(\.id) + self.store.archivedGroups.map(\.id))
        }
    )
    /// Follows Start and Finish, sleep, wake, the day and clock changes for the session clock, and
    /// works out the menu bar label (the current group's emoji; with the time when Settings →
    /// Switching says so). Started when launching finishes; a second copy never starts it.
    private lazy var sessionClockDriver = SessionClockDriver(
        clock: sessionClock,
        session: session,
        showsTime: { [weak self] in self?.preferences.preferences.showsSessionTimeInMenuBar ?? false },
        emoji: { [weak self] id in self?.store.group(withID: id)?.emoji }
    )
    /// One notice panel at a time: the trigger notice and the session clock's limit notice wait
    /// for each other.
    private let noticeSlot = NoticeSlot()
    /// The current session's time limit and its notice: set only by the user's click in the menu,
    /// and only the notice's Finish click finishes (as the menu's Finish).
    private lazy var sessionLimits = SessionLimitNotifier(
        clock: sessionClock,
        availability: { SessionNoticeAvailability.reading() },
        groupName: { [weak self] id in self?.store.group(withID: id)?.name },
        finish: { [weak self] id in
            guard let self, let group = self.store.group(withID: id) else { return }
            self.finish(group)
        }
    )
    private lazy var sessionLimitNotice = SessionLimitNoticePanel(slot: noticeSlot)
    private let sessionNoticeAvailability = SessionNoticeAvailability()
    private lazy var usageMonitor = UsageMonitor(usage: usage)
    private lazy var mostUsed = MostUsedProvider(usage: usage, preferences: preferences, icons: icons)
    private lazy var tiles: TileImageCache = TileImageCache(iconProvider: icons)
    private lazy var standalone = StandaloneController(store: store, preferences: preferences, icons: icons)
    /// Capturing the open apps: the order apps came to the front, the snapshot, the sheet's plan.
    private lazy var capture = CaptureController(store: store, preferences: preferences, suggestions: suggestions)
    /// Local Suggestions: only the menu bar menu and Settings show them (D5); off by default.
    private lazy var suggestions = SuggestionCenter(
        usage: usage,
        preferences: preferences,
        groups: store,
        isInstalled: { [icons] app in icons.isInstalled(app) }
    )
    private var statusBarController: StatusBarController?
    private var subscriptions: Set<AnyCancellable> = []
    /// Set while this is a second copy of the app, launched next to the copy that runs: it then
    /// only hands its URLs over to that copy and quits.
    private var secondCopyHandoff: SecondCopyHandoff?
    private var urlGate = URLCommandGate()
    /// While "Ask for authentication before quitting apps" is on, at most one alert per 5 seconds
    /// about links refused for it; the rest only go to the log.
    private var linkRefusalNotice = LinkRefusalNotice()
    /// Close All from every source; a link asks first. It also asks a start or finish link's
    /// question, one question at a time.
    private lazy var quitRequests = GroupQuitRequests(
        prompt: QuitConfirmationAlert(),
        transitionPrompt: TransitionConfirmationAlert(),
        authentication: quitAuthentication
    ) { [terminator] group, mode in
        terminator.closeAll(group, mode: mode)
    }
    /// "Ask for authentication before quitting apps" (Settings → Switching): Close All, Force Quit,
    /// and Start and Finish when they'd quit apps ask for Touch ID, an Apple Watch or the password
    /// first; links, Siri and Shortcuts then quit nothing.
    private lazy var quitAuthentication = QuitAuthentication(
        isRequired: { [weak self] in self?.preferences.preferences.asksForAuthenticationBeforeQuitting ?? true },
        authenticator: DeviceOwnerAuthenticator()
    )
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "App")
    private let urlLogger = Logger(subsystem: "com.cybokron.dockgroups", category: "URLScheme")

    private lazy var mainWindowController: MainWindowController = {
        let controller = MainWindowController(
            store: store,
            templates: templates,
            tiles: tiles,
            icons: icons,
            runningApps: runningApps,
            standalone: standalone,
            session: session,
            shortcuts: shortcutMonitor,
            capture: capture,
            triggers: triggers,
            sessionClock: sessionClock,
            actions: MainWindowView.Actions(
                openAll: { [weak self] group in self?.openAll(group, source: .userAction) },
                hideAll: { [weak self] group in self?.hideAll(group) },
                showPopup: { [weak self] group in self?.popupController.show(groupID: group.id) },
                start: { [weak self] group in self?.start(group) },
                finish: { [weak self] group in self?.finish(group) },
                showProtectedApps: { [weak self] in self?.showSwitchingSettings() },
                archive: { [weak self] group in self?.archive(group) },
                restore: { [weak self] id in self?.restore(id) },
                capture: { [weak self] target in self?.beginCapture(target) },
                showTriggerSettings: { [weak self] in self?.showTriggerSettings() }
            )
        )
        // A standalone group's Dock tile may have been dragged out of the Dock meanwhile.
        controller.willShow = { [weak self] in self?.standalone.checkDockTiles() }
        return controller
    }()
    private lazy var settingsWindowController: SettingsWindowController = SettingsWindowController(
        preferences: preferences,
        store: store,
        templates: templates,
        usage: usage,
        suggestions: suggestions,
        shortcuts: shortcutMonitor,
        updater: updater,
        session: session,
        runningApps: runningApps,
        icons: icons,
        triggers: triggers,
        quitAuthentication: quitAuthentication,
        sessionClock: sessionClock,
        widgetGroupCount: { [weak self] in
            if case .on(let count)? = self?.widgetSnapshots?.status { return count }
            return 0
        },
        isStatusItemShown: { [weak self] in self?.statusBarController?.itemFrame != nil },
        // Standalone groups from a backup get their Dock tiles instead of being turned off.
        groupsRestored: { [weak self] groups in self?.standalone.adoptRestoredGroups(groups) },
        showGroupSettings: { [weak self] id in
            _ = self?.mainWindowController.showSettings(ofGroup: id.uuidString)
        }
    )
    private lazy var aboutWindowController = AboutWindowController()
    private lazy var addWebsiteWindowController = AddWebsiteWindowController(store: store)
    private lazy var updater = AutoUpdater(preferences: preferences, groups: store, templateCount: { [unowned self] in self.templates.templates.count })
    private lazy var updateWindowController = UpdateWindowController(updater: updater)
    private lazy var shortcutMonitor: GlobalShortcutMonitor = GlobalShortcutMonitor(
        preferences: preferences,
        store: store,
        onShortcut: { [weak self] digit in self?.togglePopup(forShortcut: digit) },
        onGroupShortcut: { [weak self] id, action in self?.performGroupShortcut(id, action: action) },
        switcher: GlobalShortcutMonitor.SwitcherHooks(
            onKey: { [weak self] key in self?.groupSwitcherKeyPressed(key) },
            isOpen: { [weak self] in self?.groupSwitcher.isShown ?? false },
            onDigit: { [weak self] digit in self?.groupSwitcher.handle(.digit(digit)) }
        )
    )
    /// The group switcher (docs/design/group-switcher.md), opened by ⌃⌥Tab / ⌃⌥⇧Tab or from the menu
    /// bar menu's Show Groups: its Start and Open All are the menu's, as the user's click.
    private lazy var groupSwitcher: GroupSwitcherController = {
        let panel = GroupSwitcherPanelController()
        let controller = GroupSwitcherController(
            actions: GroupSwitcherController.Actions(
                groups: { [weak self] in self?.store.groups ?? [] },
                currentGroupID: { [weak self] in self?.session.current },
                start: { [weak self] group, trigger in self?.start(group, trigger: trigger) },
                openAll: { [weak self] group, source in self?.openAll(group, source: source) },
                willShow: { [weak self] in self?.popupController.close() }
            ),
            presenter: panel
        )
        panel.onInput = { [weak controller] input in controller?.handle(input) }
        panel.onClick = { [weak controller] id, choice in controller?.click(id, choice: choice) }
        panel.onCancel = { [weak controller] reason in controller?.cancel(reason: reason) }
        return controller
    }()
    private lazy var popupController: PopupPanelController = PopupPanelController(
        store: store,
        preferences: preferences,
        tiles: tiles,
        icons: icons,
        runningApps: runningApps,
        mostUsed: mostUsed,
        session: session,
        actions: PopupPanelController.Actions(
            open: { [weak self] app, group in self?.open(app, in: group) },
            openAll: { [weak self] group in self?.openAll(group, source: .userAction) },
            closeAll: { [weak self] group, mode in self?.closeAllFromClick(group, mode: mode) },
            hideAll: { [weak self] group in self?.hideAll(group) },
            manageGroups: { [weak self] in self?.mainWindowController.show() },
            showGroupSettings: { [weak self] group in self?.mainWindowController.showSettings(ofGroup: group.id.uuidString) },
            addWebsite: { [weak self] group in self?.addWebsiteWindowController.show(for: group) },
            inGroupWindow: { [weak self] action, group in
                self?.mainWindowController.perform(action, inGroup: group.id)
            },
            start: { [weak self] group in self?.start(group) },
            finish: { [weak self] group in self?.finish(group) },
            captureOpenApps: { [weak self] group in self?.beginCapture(.group(group.id)) }
        )
    )

    override init() {
        super.init()
        // Intents may arrive as soon as the app runs; they reach the store through the delegate.
        GroupIntentSupport.handler = self
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Before the URLs the app was launched with arrive.
        secondCopyHandoff = SecondCopyHandoff.toOlderRunningCopy()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // While the open-application event is the one being handled (TS-3).
        let launchedAsLoginItem = LaunchSignals.isLoginItemLaunch()
        var launchURLs: [URL] = []
        if let handoff = secondCopyHandoff {
            if handoff.isPrimaryRunning {
                handoff.finishLaunching()
                return
            }
            // The other copy quit meanwhile: this one runs as the app.
            launchURLs = handoff.takePendingURLs()
            secondCopyHandoff = nil
        }
        NSApp.mainMenu = MainMenuBuilder.makeMainMenu()
        usageMonitor.start()
        capture.start()
        preferences.$preferences
            .map(\.mostUsedSessionSeconds)
            .removeDuplicates()
            .sink { [weak self] seconds in self?.usage.sessionLength = TimeInterval(seconds) }
            .store(in: &subscriptions)
        // Changed and deleted groups lose their cached tiles.
        store.$groups
            .sink { [weak self] groups in self?.tiles.synchronize(with: groups) }
            .store(in: &subscriptions)
        // Recording a shortcut lets go of the hot keys: an open switcher is cancelled.
        shortcutMonitor.$isRecording
            .filter { $0 }
            .sink { [weak self] _ in self?.groupSwitcher.cancel(reason: .recording) }
            .store(in: &subscriptions)
        // A change to the list cancels an open group switcher.
        store.$groups
            .sink { [weak self] groups in self?.groupSwitcher.groupsChanged(groups) }
            .store(in: &subscriptions)
        // Siri learns the group names from the app's shortcuts; tell it when they change.
        store.$groups
            .map { groups in groups.map { "\($0.id.uuidString) \($0.name)" } }
            .removeDuplicates()
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { _ in DockGroupsShortcuts.updateAppShortcutParameters() }
            .store(in: &subscriptions)
        statusBarController = StatusBarController(
            store: store,
            actions: StatusBarController.Actions(
                showPopup: { [weak self] group in
                    guard let self else { return }
                    self.popupController.toggle(groupID: group.id, source: self.menuBarSource)
                },
                openAll: { [weak self] group in self?.openAll(group, source: .userAction) },
                hideAll: { [weak self] group in self?.hideAll(group) },
                start: { [weak self] group in self?.start(group) },
                finish: { [weak self] group in self?.finish(group) },
                switchingOffer: { [weak self] group in self?.switchingOffer(for: group) },
                currentGroupID: { [weak self] in self?.session.current },
                sessionLimit: { [weak self] in self?.sessionLimitMenu() },
                setTimeLimit: { [weak self] token, minutes in
                    self?.sessionLimits.setLimit(minutes: minutes, token: token, by: .userAction)
                },
                customTimeLimit: { [weak self] token in self?.askCustomTimeLimit(token: token) },
                showMainWindow: { [weak self] in self?.mainWindowController.show() },
                captureNewGroup: { [weak self] in self?.beginCapture(.newGroup) },
                showGroupSwitcher: { [weak self] in self?.groupSwitcher.show() },
                groupSwitcherStatus: { [weak self] in self?.shortcutMonitor.switcherStatus ?? .off },
                triggerMenu: { [weak self] in self?.triggerMenu() },
                pauseTriggers: { [weak self] length in self?.triggers.pause(length) },
                resumeTriggers: { [weak self] in self?.triggers.resume() },
                showSettings: { [weak self] in self?.showSettingsWindow(nil) },
                showAbout: { [weak self] in self?.showAboutWindow(nil) },
                checkForUpdates: { [weak self] in self?.checkForUpdates(nil) },
                menuWillOpen: { [weak self] in
                    self?.popupController.close()
                    self?.groupSwitcher.cancel(reason: .menuOpened)
                },
                tileImage: { [weak self] group in
                    self?.tiles.image(for: group, pointSize: StatusBarController.menuTileSize) ?? NSImage()
                },
                shortcutTitle: { [weak self] group in self?.shortcutTitle(for: group) },
                mostUsedEntries: { [weak self] in self?.mostUsed.entries() },
                showMostUsedPopup: { [weak self] in
                    guard let self else { return }
                    self.popupController.toggle(groupID: MostUsedGroup.id, source: self.menuBarSource)
                },
                openMostUsedApp: { [weak self] app in self?.open(app, in: MostUsedGroup.group(with: [])) },
                appIcon: { [weak self] app in self?.menuIcon(for: app) ?? NSImage() },
                suggestionRows: { [weak self] in self?.suggestions.menuRows() ?? [] },
                reviewSuggestion: { [weak self] plan in self?.reviewSuggestion(plan) }
            )
        )
        startSessionClock()
        startWidgetSnapshots()
        shortcutMonitor.start()
        // Removes stranded agents, then keeps the standalone groups' agents up to date.
        standalone.start()
        updater.showWindow = { [weak self] in
            self?.popupController.close()
            self?.updateWindowController.show()
        }
        updater.closeWindow = { [weak self] in self?.updateWindowController.close() }
        updater.isWindowShown = { [weak self] in self?.updateWindowController.window?.isVisible == true }
        // The launch after an update's or a language change's relaunch runs no launch trigger.
        updater.beforeRelaunch = { [weak self] in self?.triggers.markQuietRelaunch() }
        updater.triggerStatus = { [weak self] in
            guard let self else { return (0, false) }
            return (self.triggers.store.enabledCount, self.triggers.loginItem.isOn)
        }
        AppLanguageSupport.beforeRelaunch = { [weak self] in self?.triggers.markQuietRelaunch() }
        updater.start()
        // Focus filter calls that came while the app started wait until now.
        FocusFilterBridge.coordinator.handler = self
        triggers.start(
            handler: automation,
            launchedAsLoginItem: launchedAsLoginItem,
            launchedAt: NSRunningApplication.current.launchDate ?? Date()
        )
        // The window stays closed at launch unless there's a problem the user needs to see.
        if store.issue != nil || triggers.store.issue != nil {
            mainWindowController.show()
        }
        for url in launchURLs {
            handle(url)
        }
    }

    /// Opening the app again (Finder, `open -a`, Spotlight) while it runs shows a popup — the one
    /// shown last, else the first group's — and brings the app forward. Without groups, or when a
    /// popup is already showing, it shows the group window instead.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard secondCopyHandoff == nil else { return false }
        if popupController.isShown {
            popupController.close()
            mainWindowController.show()
        } else if let group = popupController.lastGroupID.flatMap(popupController.group(withID:)) ?? store.groups.first {
            logger.notice("Reopened: showing the popup of group \(group.id, privacy: .public)")
            NSApp.activate()
            popupController.show(groupID: group.id)
        } else {
            mainWindowController.show()
        }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let secondCopyHandoff {
            secondCopyHandoff.receive(urls)
            return
        }
        for url in urls {
            handle(url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A second copy changed nothing; the copy that runs owns the files.
        guard secondCopyHandoff == nil else { return }
        // Items still waiting for their launch delay don't open after the app is gone, and what
        // the others couldn't open isn't shown in an alert now.
        delayedLaunches.onFinished = nil
        delayedLaunches.cancelAll()
        store.flushPendingSave()
        preferences.flushPendingSave()
        usage.flushPendingSave()
        loadedTemplates?.flushPendingSave()
        loadedTriggers?.flush()
        // The clock session ends with the app (session-clock.md D6); so do its limit and notice.
        sessionNoticeAvailability.stop()
        sessionClockDriver.stop()
        // Nothing is current once the app is gone.
        widgetSnapshots?.stop()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// The menu bar label and the session clock's events. Stores publish before they change, so
    /// their changes are read on the next main-queue turn (which also runs while a menu is open).
    private func startSessionClock() {
        sessionClockDriver.onLabelChange = { [weak self] label in self?.statusBarController?.showLabel(label) }
        sessionLimits.presenter = sessionLimitNotice
        sessionClockDriver.limits = sessionLimits
        sessionNoticeAvailability.start { [weak self] in self?.sessionLimits.noticeMayShow() }
        sessionClockDriver.start(workspaceCenter: NSWorkspace.shared.notificationCenter)
        statusBarController?.showLabel(sessionClockDriver.label)
        preferences.$preferences
            .map { ($0.keepsSessionTimes, $0.showsSessionTimeInMenuBar) }
            .removeDuplicates { $0 == $1 }
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sessionClockDriver.preferencesChanged() }
            .store(in: &subscriptions)
        store.$groups
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sessionClockDriver.groupsChanged() }
            .store(in: &subscriptions)
    }

    /// The widgets' snapshot follows the groups, the current group and "Show Groups in Widgets"
    /// (widgets-and-controls.md §2.3). Stores publish before they change, so changes are read on
    /// the next main-queue turn.
    private func startWidgetSnapshots() {
        guard let writer = widgetSnapshots else { return }
        writer.start(groups: store.groups, isEnabled: preferences.preferences.showGroupsInWidgets)
        let changes: [AnyPublisher<Void, Never>] = [
            store.$groups.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            session.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.widgetSnapshots?.update(groups: self.store.groups, activeGroupID: self.session.current)
            }
            .store(in: &subscriptions)
        preferences.$preferences
            .map(\.showGroupsInWidgets)
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isOn in self?.widgetSnapshots?.setEnabled(isOn) }
            .store(in: &subscriptions)
    }

    /// Time Limit ▸ for the menu: only while the current group has a clock session.
    private func sessionLimitMenu() -> StatusBarController.SessionLimitMenu? {
        guard let clockSession = sessionClock.session, clockSession.groupID == session.current else { return nil }
        var line: String?
        if let timeUp = clockSession.timeUp {
            line = L10n.SessionClock.MenuBar.timeUp(timeUp.at.formatted(date: .omitted, time: .shortened), timeUp)
        } else if let remaining = sessionClock.remaining() {
            line = L10n.SessionClock.MenuBar.left(SessionTimeLimit.remainingText(remaining, locale: .autoupdatingCurrent))
        }
        return StatusBarController.SessionLimitMenu(
            token: clockSession.token,
            hasLimit: clockSession.limit != nil,
            minutes: clockSession.limit.flatMap(Self.wholeMinutes),
            line: line
        )
    }

    /// A limit in whole minutes; `nil` when it isn't one (after 5 More Minutes).
    private static func wholeMinutes(_ limit: Duration) -> Int? {
        let parts = limit.components
        guard parts.attoseconds == 0, parts.seconds % 60 == 0 else { return nil }
        return Int(parts.seconds / 60)
    }

    /// Time Limit ▸ Custom…: the user's minutes, for the session the menu showed.
    private func askCustomTimeLimit(token: UUID) {
        guard let clockSession = sessionClock.session, clockSession.token == token,
              let group = store.group(withID: clockSession.groupID) else { return }
        let current = clockSession.limit.flatMap(Self.wholeMinutes).flatMap { SessionTimeLimit.isValid(minutes: $0) ? $0 : nil }
        guard let minutes = SessionLimitCustomPrompt.ask(groupName: group.name, current: current) else { return }
        sessionLimits.setLimit(minutes: minutes, token: token, by: .userAction)
    }

    /// Target of the Settings… menu items (reached through the responder chain).
    @objc func showSettingsWindow(_ sender: Any?) {
        popupController.close()
        settingsWindowController.show()
    }

    /// Settings on the Switching pane (the group window's Protected Apps…).
    private func showSwitchingSettings() {
        popupController.close()
        settingsWindowController.show(pane: .switching)
    }

    /// Settings on the Triggers pane (the group window's Open at Login Turn On…).
    private func showTriggerSettings() {
        popupController.close()
        settingsWindowController.show(pane: .triggers)
    }

    /// What the menu bar menu shows about triggers: nothing without any.
    private func triggerMenu() -> StatusBarController.TriggerMenu? {
        let triggers = self.triggers
        guard !triggers.store.triggers.isEmpty else { return nil }
        return StatusBarController.TriggerMenu(
            pauseDescription: triggers.pauseDescription,
            isPaused: triggers.isPaused,
            quitTooltip: triggers.hasRunnableTriggers ? L10n.Triggers.MenuBar.quitTooltip(AppInfo.name) : nil
        )
    }

    /// Target of the About menu items.
    @objc func showAboutWindow(_ sender: Any?) {
        popupController.close()
        aboutWindowController.show()
    }

    /// Target of the Check for Updates… menu items: shows the update window, which follows the check.
    @objc func checkForUpdates(_ sender: Any?) {
        updater.checkForUpdatesFromMenu()
    }

    /// Popups chosen from the menu bar menu open under its item when their position is "above the
    /// clicked icon".
    private var menuBarSource: PopupSource {
        statusBarController?.itemFrame.map(PopupSource.menuBarItem) ?? .unspecified
    }

    // MARK: - Group actions

    /// Opens an item from a popup or the Most Used menu; a running app comes back with its windows
    /// when Settings → Popup → Running Apps says so. A website opens in the default browser, a file
    /// or folder with its default app.
    private func open(_ app: AppReference, in group: DockGroup) {
        let restoresWindows = preferences.preferences.restoresWindowsOfRunningApps
        if restoresWindows, app.kind.hasProcess {
            AccessibilityAccess.promptOnceForRestoringWindows(of: app)
        }
        Task { @MainActor in
            let report = await launcher.open(app, inGroup: group, restoringWindows: restoresWindows, source: .userAction)
            LaunchReportPresenter.presentProblems(in: report)
        }
    }

    /// Opens the group's items; `source` says who asked (`LaunchSource`).
    private func openAll(_ group: DockGroup, source: LaunchSource) {
        Task { @MainActor in
            LaunchReportPresenter.presentProblems(in: await launchAll(group, source: source))
        }
    }

    private func launchAll(_ group: DockGroup, source: LaunchSource) async -> LaunchReport {
        triggers.noteRequest()
        return await launcher.openAll(group, source: source)
    }

    /// Quits the group's running apps, asking first when a link asked (`QuitRequestSource`). While
    /// authentication is required, a link quits nothing and says why.
    private func closeAll(_ group: DockGroup, mode: QuitMode, from source: QuitRequestSource) -> GroupQuitRequests.Outcome {
        let outcome = quitRequests.request(group, mode: mode, from: source)
        present(outcome, from: source)
        return outcome
    }

    /// Close All or Force Quit from the popup: right away, as before, unless authentication is
    /// required — then it asks first, and quits nothing unless that succeeds.
    private func closeAllFromClick(_ group: DockGroup, mode: QuitMode) {
        guard quitRequests.requiresAuthentication else {
            _ = closeAll(group, mode: mode, from: .userAction)
            return
        }
        Task { @MainActor in
            let outcome = await quitRequests.quit(group, mode: mode, from: .userAction)
            if outcome == .dropped {
                logger.notice("Close All of group \(group.id, privacy: .public): another question or authentication prompt is showing")
            }
            present(outcome, from: .userAction)
        }
    }

    private func present(_ outcome: GroupQuitRequests.Outcome, from source: QuitRequestSource) {
        switch outcome {
        case .quit(let report):
            LaunchReportPresenter.presentProblems(in: report)
        case .notAuthenticated(let failure) where source == .link:
            presentLinkRefusal(failure)
        case .notAuthenticated(let failure):
            LaunchReportPresenter.presentRefusal(failure)
        case .declined, .dropped:
            break
        }
    }

    /// A link refused while authentication is required says why — once per
    /// `LinkRefusalNotice.window`: a script sending many links gets one alert, the rest are logged.
    private func presentLinkRefusal(_ failure: QuitAuthenticationFailure) {
        guard linkRefusalNotice.shouldAlert() else {
            urlLogger.notice("Not showing why a link was refused (\(failure.rawValue, privacy: .public)): an alert about it is showing or was dismissed less than \(Int(LinkRefusalNotice.window)) seconds ago")
            return
        }
        LaunchReportPresenter.presentRefusal(failure)
        linkRefusalNotice.alertDismissed()
    }

    private func hideAll(_ group: DockGroup) {
        Task { @MainActor in
            LaunchReportPresenter.presentProblems(in: await terminator.hideAllSettled(group))
        }
    }

    /// Start from the popup, the menu bar menu, the group window or the group switcher: the user's
    /// click, which quits what the group's settings say without asking (as Close All does).
    private func start(_ group: DockGroup, trigger: TransitionTrigger = .userAction) {
        Task { @MainActor in
            do {
                LaunchReportPresenter.presentProblems(in: try await switcher.start(group.id, trigger: trigger))
            } catch {
                logger.error("Starting group \(group.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Finish from the popup, the menu bar menu or the group window.
    private func finish(_ group: DockGroup) {
        Task { @MainActor in
            do {
                LaunchReportPresenter.presentProblems(in: try await switcher.finish(group.id, trigger: .userAction))
            } catch {
                logger.error("Finishing group \(group.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Archive, from the group window (spec §1.7): the group leaves every menu, shortcut, link and
    /// agent with `store.groups`, and its items still waiting for their launch delay don't open.
    /// Running apps aren't touched.
    private func archive(_ group: DockGroup) {
        delayedLaunches.cancel(group: group.id)
        guard store.archiveGroup(group.id) != nil else { return }
        logger.notice("Archived group \(group.id, privacy: .public)\(group.isStandalone ? ": its own app and Dock icon are removed" : "", privacy: .public)")
    }

    /// Restore, from the group window: the group is active again at the end of the list. One that
    /// was standalone gets its own app and Dock icon back the way the Standalone toggle does, with
    /// its alert when that fails (spec §2.10).
    private func restore(_ id: DockGroup.ID) -> GroupRestoreResult? {
        guard let result = store.restoreGroup(id) else { return nil }
        logger.notice("Restored group \(id, privacy: .public)\(result.removedShortcut != nil ? " without its shortcut, which another group has" : "", privacy: .public)")
        if result.restoresStandalone {
            standalone.setStandalone(true, for: id)
        }
        return result
    }

    /// New Group from Open Apps… or Add Open Apps… (capture spec §2.6): the open apps are read now —
    /// the menu bar menu and the popup don't bring this app to the front, so the app the user was in
    /// is still the front one; from the group window, the history puts the app used before it first
    /// — and only then does the group window come forward with the sheet. An archived or deleted
    /// group is never a target. Nothing is opened, hidden or quit; the sheet's click adds the apps.
    private func beginCapture(_ target: CaptureTarget) {
        if case .group(let id) = target, store.group(withID: id) == nil {
            logger.notice("Capture into group \(id, privacy: .public): no such active group")
            NSSound.beep()
            return
        }
        let snapshot = capture.snapshot()
        popupController.close()
        mainWindowController.capture(target, from: snapshot)
    }

    /// A Local Suggestion's Review… (local-suggestions.md §4.2): the review sheet in the group
    /// window, only while it's still a current suggestion. Nothing is created, opened or changed
    /// here; the sheet's commit does that.
    private func reviewSuggestion(_ plan: SuggestionPlan) {
        guard suggestions.isCurrent(plan) else {
            logger.notice("Suggestion review: it isn't a current suggestion any more")
            NSSound.beep()
            return
        }
        popupController.close()
        mainWindowController.review(plan)
    }

    /// What the menu bar menu offers for the group: Finish for the current group, Start otherwise.
    private func switchingOffer(for group: DockGroup) -> SwitchingOffer {
        SwitchingOffer.offer(for: group, current: session.current, previous: session.previous, in: store.groups)
    }

    // MARK: - Global shortcuts

    /// Shortcut *n* shows or hides the *n*-th group's popup.
    private func togglePopup(forShortcut digit: Int) {
        // Watched number shortcuts (event monitors) while the switcher is open select its row.
        if groupSwitcher.isShown {
            groupSwitcher.handle(.digit(digit))
            return
        }
        guard let group = GroupShortcuts.group(forDigit: digit, in: store.groups) else {
            logger.debug("Shortcut \(digit) has no group")
            return
        }
        popupController.toggle(groupID: group.id)
    }

    /// ⌃⌥Tab or ⌃⌥⇧Tab: opens the group switcher in chord mode, or moves its selection. Without an
    /// active group nothing opens (§7).
    private func groupSwitcherKeyPressed(_ key: GroupSwitcherKey) {
        guard groupSwitcher.hotKeyPressed(key, previousGroupID: session.previous) else {
            logger.debug("Group switcher key: no active group")
            return
        }
    }

    /// A group's own shortcut (spec §1.4): shows or hides its popup, opens its items, or starts it —
    /// finishes it when it's the current group (`ShortcutTransition`). Start and Finish run as
    /// `TransitionTrigger.shortcut`: when they'd quit apps they ask first with the link's alert
    /// (Hide Instead, Cancel). Only active groups have their shortcuts registered.
    private func performGroupShortcut(_ id: DockGroup.ID, action: GroupShortcutAction) {
        guard let group = store.group(withID: id) else {
            logger.notice("Group shortcut of \(id, privacy: .public): no such group")
            return
        }
        switch action {
        case .showPopup:
            popupController.toggle(groupID: id)
        case .openAll:
            openAll(group, source: .keyboardShortcut)
        case .startOrFinish:
            switch ShortcutTransition.forGroup(id, in: session, at: Date()) {
            case .start:
                transitionFromShortcut(group, starting: true)
            case .finish:
                transitionFromShortcut(group, starting: false)
            case .nothing:
                logger.notice("Group shortcut of \(id, privacy: .public): started just now, nothing to do")
            }
        }
    }

    private func transitionFromShortcut(_ group: DockGroup, starting: Bool) {
        Task { @MainActor in
            do {
                let report = starting
                    ? try await switcher.start(group.id, trigger: .shortcut)
                    : try await switcher.finish(group.id, trigger: .shortcut)
                switch report.outcome {
                case .done, .repeated:
                    LaunchReportPresenter.presentProblems(in: report)
                case .declined:
                    logger.notice("\(starting ? "Start" : "Finish", privacy: .public) of group \(group.id, privacy: .public) from its shortcut: cancelled")
                case .dropped:
                    logger.notice("\(starting ? "Start" : "Finish", privacy: .public) of group \(group.id, privacy: .public) from its shortcut: another question is showing")
                case .notAuthenticated:
                    logger.notice("\(starting ? "Start" : "Finish", privacy: .public) of group \(group.id, privacy: .public) from its shortcut: not authenticated, nothing done")
                    LaunchReportPresenter.presentProblems(in: report)
                }
            } catch {
                logger.error("\(starting ? "Starting" : "Finishing", privacy: .public) group \(group.id, privacy: .public) from its shortcut failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// A copy of the app's icon sized for a menu item; the shared icon keeps its size.
    private func menuIcon(for app: AppReference) -> NSImage {
        let icon = (icons.icon(for: app).copy() as? NSImage) ?? NSImage()
        icon.size = NSSize(width: StatusBarController.menuTileSize, height: StatusBarController.menuTileSize)
        return icon
    }

    /// The group's shortcuts for its menu bar menu item's tooltip: its number shortcut and its own
    /// shortcut while that works ("⌃⌥1, ⌃⌥C"; with what the own one does when that isn't showing the
    /// popup). Not the item's key equivalent, which would break its ⌥, ⇧⌥ and ⌃⌥ alternates.
    private func shortcutTitle(for group: DockGroup) -> String? {
        let settings = preferences.preferences
        var titles: [String] = []
        if settings.shortcutsEnabled, let digit = GroupShortcuts.digit(forGroup: group.id, in: store.groups) {
            titles.append(GroupShortcuts.title(digit: digit, modifiers: settings.shortcutModifiers))
        }
        if let shortcut = group.shortcut, shortcutMonitor.groupStatuses[group.id] == .on {
            let keys = KeyNames.title(for: shortcut.keys)
            titles.append(shortcut.action == .showPopup ? keys : "\(keys) (\(shortcut.action.title))")
        }
        return titles.isEmpty ? nil : titles.joined(separator: ", ")
    }

    // MARK: - URL scheme

    private func handle(_ url: URL) {
        // A link that comes with the launch: the app was opened for it, not for launch triggers.
        triggers.noteRequest()
        guard let link = LinkCommand(url: url) else {
            urlLogger.error("Ignored unsupported URL \(url.absoluteString, privacy: .private)")
            return
        }
        switch urlGate.accept(link) {
        case .accepted:
            break
        case .repeated:
            urlLogger.notice("Ignored \(url.absoluteString, privacy: .private): repeated within the \(Int(CommandThrottle.urlCooldown))-second cooldown")
            return
        case .groupActionLimited:
            urlLogger.notice("Ignored \(url.absoluteString, privacy: .private): a link opened or hid a group's apps less than \(Int(CommandThrottle.urlCooldown)) seconds ago")
            return
        }
        urlLogger.notice("Handling \(url.absoluteString, privacy: .private)")
        // Run once the activation that comes with an opened URL has settled.
        Task { @MainActor [weak self] in
            switch link {
            case .command(let command): self?.perform(command)
            case .switching(let command): await self?.perform(command)
            }
        }
    }

    /// A start or finish link: asks first when it would quit apps (`TransitionConfirmationAlert`,
    /// one question at a time with quit links), offering to hide them instead.
    private func perform(_ command: SwitchingURLCommand) async {
        guard let group = group(named: command.group) else { return }
        let report: TransitionReport
        do {
            switch command {
            case .start: report = try await switcher.start(group.id, trigger: .link)
            case .finish: report = try await switcher.finish(group.id, trigger: .link)
            }
        } catch {
            urlLogger.error("\(command.throttleKey, privacy: .private) failed: \(String(describing: error), privacy: .public)")
            return
        }
        switch report.outcome {
        case .done, .repeated:
            LaunchReportPresenter.presentProblems(in: report)
        case .declined:
            urlLogger.notice("\(command.throttleKey, privacy: .private) for group \(group.id, privacy: .public): cancelled")
        case .dropped:
            urlLogger.notice("Ignored \(command.throttleKey, privacy: .private) for group \(group.id, privacy: .public): another link's question is showing")
            return
        case .notAuthenticated(let failure):
            // A link can't ask for authentication: it would quit apps, so it did nothing.
            urlLogger.notice("\(command.throttleKey, privacy: .private) for group \(group.id, privacy: .public): would quit apps, which needs authentication a link can't ask for; nothing done")
            presentLinkRefusal(failure)
            urlGate.restartCooldown(for: command)
            return
        }
        // As for quit links: the cooldown starts again once the question is answered.
        if report.wasAsked {
            urlGate.restartCooldown(for: command)
        }
    }

    private func perform(_ command: URLCommand) {
        switch command {
        case .showGroup(let name):
            if let group = group(named: name) { popupController.show(groupID: group.id) }
        case .launchGroup(let name):
            if let group = group(named: name) { openAll(group, source: .link) }
        case .quitGroup(let name, let mode):
            guard let group = group(named: name) else { return }
            switch closeAll(group, mode: mode, from: .link) {
            case .quit:
                urlLogger.notice("Quitting the apps of group \(group.id, privacy: .public) (\(mode.rawValue, privacy: .public)): confirmed")
            case .declined:
                urlLogger.notice("Quitting the apps of group \(group.id, privacy: .public): cancelled")
            case .dropped:
                urlLogger.notice("Ignored quitting the apps of group \(group.id, privacy: .public): another link's question is showing")
                return
            case .notAuthenticated:
                urlLogger.notice("Quitting the apps of group \(group.id, privacy: .public): needs authentication, which a link can't ask for; nothing quit")
            }
            // The cooldown starts once the question is answered, so links that came while it showed
            // (or right after) don't ask again.
            urlGate.restartCooldown(for: command)
        case .hideGroup(let name):
            if let group = group(named: name) { hideAll(group) }
        case .showShortcut(let digit):
            if let group = GroupShortcuts.group(forDigit: digit, in: store.groups) {
                popupController.show(groupID: group.id)
            } else {
                urlLogger.error("Shortcut \(digit) has no group")
                NSSound.beep()
            }
        case .closePopup:
            popupController.close()
        case .openSettings:
            showSettingsWindow(nil)
        case .showGroupSettings(let name):
            popupController.close()
            if case .unmatched = mainWindowController.showSettings(ofGroup: name) {
                // The window still opens, on the group it showed before, and says why.
                // The name stays private; the archived match names groups by identifier only.
                let archived = self.archivedMatch(for: name)
                urlLogger.error("No group matches “\(name, privacy: .private)”\(archived, privacy: .public): showing the group window as it was")
                GroupLinkProblemAlert.present(GroupLookup.resolve(name, in: store.groups))
            }
        case .manageGroups:
            popupController.close()
            mainWindowController.show()
        case .captureNewGroup:
            // Only the sheet: the user's click makes the group (capture spec Decision 5).
            beginCapture(.newGroup)
        case .captureOpenApps(let name):
            if let group = group(named: name) { beginCapture(.group(group.id)) }
        }
    }

    /// Links act on active groups only: an archived group is never found (spec §2.11). A link whose
    /// identifier no group has, or whose name no group or more than one has, does nothing and says
    /// so in an alert (`GroupLinkProblemAlert`): never another group, never silently.
    private func group(named name: String) -> DockGroup? {
        let resolution = GroupLookup.resolve(name, in: store.groups)
        switch resolution {
        case .found(let group):
            return group
        case .notFound:
            let archived = archivedMatch(for: name)
            urlLogger.error("No group matches “\(name, privacy: .private)”\(archived, privacy: .public)")
        case .ambiguous(_, let matches):
            urlLogger.error("\(matches.count) groups match “\(name, privacy: .private)”: opening none of them")
        }
        GroupLinkProblemAlert.present(resolution)
        return nil
    }

    /// For the log of a link no active group matches: ", but archived group <id> does" when an
    /// archived one does (by identifier; archived groups aren't named in the log).
    private func archivedMatch(for name: String) -> String {
        switch GroupLookup.resolve(name, in: store.archivedGroups.map(\.group)) {
        case .found(let archived): return ", but archived group \(archived.id.uuidString) does"
        case .ambiguous(_, let ids): return ", but archived groups \(ids.map(\.uuidString).joined(separator: ", ")) do"
        case .notFound: return ""
        }
    }
}

// MARK: - Siri and Shortcuts

extension AppDelegate: GroupIntentHandling {
    var groups: [DockGroup] { store.groups }
    var archivedGroups: [ArchivedGroup] { store.archivedGroups }

    func showPopup(forGroup id: DockGroup.ID) {
        triggers.noteRequest()
        popupController.show(groupID: id)
    }

    func launchAll(_ group: DockGroup) async -> LaunchReport {
        await launchAll(group, source: .intent)
    }

    /// Siri and Shortcuts ask in their own way (`QuitGroupIntent`), not with the app's alert.
    func quitAll(_ group: DockGroup, mode: QuitMode, confirm: (QuitConfirmation) async throws -> Void) async throws -> QuitReport {
        triggers.noteRequest()
        do {
            return try await quitRequests.requestFromIntent(group, mode: mode, confirm: confirm)
        } catch is QuitAuthenticationRefusal {
            logger.notice("Quit Group (Siri or Shortcuts) for group \(group.id, privacy: .public): needs authentication, which Siri and Shortcuts can't ask for; nothing quit")
            throw GroupIntentError.authenticationRequired
        }
    }

    /// Start Group: asks in Siri or Shortcuts (`confirm`) before quitting anything.
    func start(_ group: DockGroup, confirm: @escaping (TransitionConfirmation) async throws -> Void) async throws -> TransitionReport {
        triggers.noteRequest()
        return try await switcher.start(group.id, trigger: .intent, confirm: confirm)
    }

    /// Finish Group: asks in Siri or Shortcuts (`confirm`) before quitting anything.
    func finish(_ group: DockGroup, confirm: @escaping (TransitionConfirmation) async throws -> Void) async throws -> TransitionReport {
        triggers.noteRequest()
        return try await switcher.finish(group.id, trigger: .intent, confirm: confirm)
    }

    /// New Group from Open Apps from Siri or Shortcuts: no sheet, the app isn't brought forward.
    func captureNewGroup(named name: String?, onlyAppsWithWindows: Bool?) -> CaptureOutcome {
        triggers.noteRequest()
        return capture.captureWithoutSheet(into: .newGroup, typedName: name, onlyAppsWithWindows: onlyAppsWithWindows)
    }

    /// Add Open Apps to Group from Siri or Shortcuts: no sheet, the app isn't brought forward.
    func captureOpenApps(into group: DockGroup, onlyAppsWithWindows: Bool?) -> CaptureOutcome {
        triggers.noteRequest()
        return capture.captureWithoutSheet(into: .group(group.id), typedName: nil, onlyAppsWithWindows: onlyAppsWithWindows)
    }
}

// MARK: - Focus

/// What a Focus asks for, carried out with `trigger: .focus` (`FocusRequestCoordinator`): a Focus
/// never quits apps, and nothing it does asks a question.
extension AppDelegate: FocusRequestHandling {
    func group(withID id: DockGroup.ID) -> DockGroup? {
        store.group(withID: id)
    }

    var currentGroupID: DockGroup.ID? { session.current }
    var currentGroupStartTrigger: TransitionTrigger? { session.startTrigger }

    func startGroup(_ id: DockGroup.ID, trigger: TransitionTrigger) async {
        do {
            LaunchReportPresenter.presentProblems(in: try await switcher.start(id, trigger: trigger))
        } catch {
            logger.error("A Focus couldn't start group \(id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    func finishGroup(_ id: DockGroup.ID, trigger: TransitionTrigger, showsPrevious: Bool) async {
        do {
            LaunchReportPresenter.presentProblems(in: try await switcher.finish(id, trigger: trigger, showsPrevious: showsPrevious))
        } catch {
            logger.error("A Focus couldn't finish group \(id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    func openAllItems(of group: DockGroup) async {
        LaunchReportPresenter.presentProblems(in: await launchAll(group, source: .focus))
    }

    func showPopup(of group: DockGroup) {
        popupController.show(groupID: group.id)
    }
}
