import AppKit
import Combine
import DockGroupsCore
import OSLog

/// Runs the app as a standalone group's agent: the small app with the group's own Dock icon.
///
/// Started from its Dock tile, the agent shows the group's popup over the Dock — above the tile when
/// the group's position is "above the clicked icon" (`DockTileLocator`); clicking the tile again
/// hides it, and clicking it with ⌥ held opens all of the group's apps right away. The popup opens
/// apps, Open All, Hide All and Close All as in the main app, but doesn't change the group:
/// reordering and removing apps happen in the main app. Restoring a running app's minimized windows
/// needs Accessibility access for the agent itself; it never asks for it.
///
/// Right-clicking (or Control-clicking) the tile shows the group's items — apps checked while
/// running, items that can't be opened disabled — with Open All, Hide All, Close All and Group
/// Settings… (`applicationDockMenu(_:)`; the popup's
/// gear does the same: the main app's group window opens on the group). The Dock asks only apps it
/// shows as running for such a menu, so while `PopupPreferences.showsStandaloneDockMenus` is on the
/// agent runs as a regular app: a running indicator under its tile, an entry in the app switcher
/// and, while the popup is open, a menu bar with Hide and Quit. With it off, the agent stays out of
/// both, like the `LSUIElement` app its bundle declares, and the Dock shows only its own items.
///
/// The popup and the Dock menu don't offer Start or Finish: the current group is the main app's.
/// Close All still leaves protected apps alone (the configuration has the protected apps of this
/// group), and Open All opens items with a launch delay after it, as in the main app; those wait in
/// the agent's own `DelayedLaunches`, which Hide All, Close All and quitting the agent cancel.
/// While the main app's "Ask for authentication before quitting apps" is on, Close All here quits
/// nothing and says so: only the main app asks for authentication.
///
/// Files and folders in the places macOS guards with its privacy settings (Desktop, Documents,
/// Downloads, iCloud Drive, other volumes) aren't looked at until they're opened
/// (`DeferringItemLocator`): each group's app is asked for access on its own, so it doesn't ask
/// just to draw its popup or menu. They show the icon of their type meanwhile.
///
/// The group comes from the bundle's `group-config.json` only, so the agent works while the main
/// app isn't running; the main app rewrites the file when the group changes and tells the agent
/// with `AgentNotification.configurationChanged`. Agents have no menu bar item, global shortcuts,
/// App Intents, launch statistics or links of their own: those belong to the main app, which
/// Group Settings reaches through its `cybokrondockgroups://settings/group/<id>` link.
@MainActor
final class AgentAppDelegate: NSObject, NSApplicationDelegate {
    /// A click on the Dock tile closes an open popup as an outside click before the reopen request
    /// of the same click arrives; a reopen this soon after such a close doesn't show it again.
    private static let reopenAfterCloseGrace: TimeInterval = 0.6

    private let groupID: DockGroup.ID
    private var bundleURL = Bundle.main.bundleURL
    /// Open All's items that wait for their launch delay, looked up again in this agent's group.
    private lazy var delayedLaunches: DelayedLaunches = {
        let delayed = DelayedLaunches { [weak self] id in self?.store?.group(withID: id) }
        delayed.onFinished = { report in LaunchReportPresenter.presentProblems(in: report) }
        return delayed
    }()
    /// Checks an item's launch action against the main app's approval file, as the main app does.
    private lazy var launcher = GroupLauncher(workspace: SystemApplicationWorkspace(), pendingLaunches: delayedLaunches, approvals: .onThisMac)
    /// Close All leaves the group's protected apps (from the configuration) alone.
    private lazy var terminator = GroupTerminator(
        applications: SystemRunningApplications(),
        ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        protectedApps: { [weak self] in self?.preferences?.preferences.protectedApps ?? ProtectedApps() },
        pendingLaunches: delayedLaunches
    )
    /// The main app's "Ask for authentication before quitting apps", from the configuration; the
    /// agent never asks (no authenticator), so while it's on Close All quits nothing here.
    private lazy var quitAuthentication = QuitAuthentication(
        isRequired: { [weak self] in self?.preferences.map(\.preferences.asksForAuthenticationBeforeQuitting) ?? true },
        authenticator: nil
    )
    private let icons = WorkspaceAppIconProvider(locator: DeferringItemLocator(base: WorkspaceItemLocator()))
    private let runningApps = RunningAppsMonitor()
    /// Read before the app finishes launching, so the activation policy is in place first.
    private var launchConfiguration: Result<AgentConfiguration, Error>?
    private var store: GroupStore?
    private var preferences: PreferencesStore?
    private var popupController: PopupPanelController?
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "Agent")

    init(groupID: DockGroup.ID) {
        self.groupID = groupID
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        let configuration = Result { try loadConfiguration() }
        launchConfiguration = configuration
        if case .success(let configuration) = configuration {
            applyDockPresence(for: configuration)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configuration: AgentConfiguration
        do {
            configuration = try (launchConfiguration ?? Result { try loadConfiguration() }).get()
            launchConfiguration = nil
        } catch {
            logger.error("Agent \(self.groupID, privacy: .public) can't start: \(String(describing: error), privacy: .public)")
            presentDamagedBundleAlert(error)
            NSApp.terminate(nil)
            return
        }
        logger.notice("Agent started for group \(self.groupID, privacy: .public)")
        setUp(with: configuration)
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(configurationChanged(_:)),
            name: AgentNotification.configurationChanged,
            object: groupID.uuidString,
            suspensionBehavior: .deliverImmediately
        )
        respondToTileClick()
    }

    /// A click on the Dock tile while the agent runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        respondToTileClick()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Items still waiting for their launch delay don't open after the agent is gone, and what
        // the others couldn't open isn't shown in an alert now.
        delayedLaunches.onFinished = nil
        delayedLaunches.cancelAll()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: - Tile clicks

    private func respondToTileClick() {
        guard let popupController, let group = store?.group(withID: groupID) else {
            NSSound.beep()
            return
        }
        if NSEvent.modifierFlags.contains(.option) {
            popupController.close(reason: .appAction)
            openAll(group)
            return
        }
        if popupController.isShown {
            popupController.close(reason: .toggled)
            return
        }
        if let last = popupController.lastClose,
           [.outsideClick, .lostFocus].contains(last.reason),
           Date().timeIntervalSince(last.date) < Self.reopenAfterCloseGrace {
            logger.debug("The tile click closed the popup")
            return
        }
        if NSApp.isHidden {
            // Hidden when the popup closed last; a hidden app's windows stay off screen.
            NSApp.unhideWithoutActivation()
        }
        popupController.show(groupID: groupID, source: tileSource(for: group))
    }

    /// The tile the popup opens above, looked up only when the group's position asks for it.
    private func tileSource(for group: DockGroup) -> PopupSource {
        guard preferences?.preferences.resolved(with: group.popup).anchor == .dockIcon else { return .unspecified }
        return DockTileLocator.source(forTileOf: bundleURL)
    }

    // MARK: - Configuration

    private var configurationURL: URL {
        AgentBundleLayout(bundleURL: bundleURL).configurationURL
    }

    private func loadConfiguration() throws -> AgentConfiguration {
        let configuration = try AgentConfiguration.load(from: configurationURL)
        guard configuration.group.id == groupID else {
            throw AgentLaunchError.groupMismatch
        }
        return configuration
    }

    private func setUp(with configuration: AgentConfiguration) {
        let store = GroupStore(persistence: FixedGroupPersistence(groups: [configuration.group]), saveDelay: .zero)
        let preferences = PreferencesStore(persistence: FixedPreferencesPersistence(preferences: configuration.preferences), saveDelay: .zero)
        let tiles = TileImageCache(iconProvider: icons)
        let popupController = PopupPanelController(
            store: store,
            preferences: preferences,
            tiles: tiles,
            icons: icons,
            runningApps: runningApps,
            mostUsed: nil,
            allowsEditing: false,
            actions: PopupPanelController.Actions(
                open: { [weak self] app, group in self?.open(app, in: group) },
                openAll: { [weak self] group in self?.openAll(group) },
                closeAll: { [weak self] group, mode in self?.closeAll(group, mode: mode) },
                hideAll: { [weak self] group in self?.hideAll(group) },
                manageGroups: { [weak self] in self?.openMainApp() },
                showGroupSettings: { [weak self] _ in self?.openGroupSettings() }
            )
        )
        popupController.onClose = { reason in
            // The agent was brought forward by the tile click; give the focus back to the app the
            // user was in. Clicks elsewhere and opened apps move the focus on their own.
            if [.escape, .toggled, .requested, .groupDeleted].contains(reason), NSApp.isActive {
                NSApp.hide(nil)
            }
        }
        self.store = store
        self.preferences = preferences
        self.popupController = popupController
    }

    /// Delivered on the main thread, where the observer was added. Any process can post the
    /// notification, so a new bundle path is followed only when it's an agent bundle in the agents
    /// folder with this agent's own bundle identifier (`AgentNotification.acceptedBundleURL`);
    /// otherwise the notification is ignored.
    @objc private func configurationChanged(_ notification: Notification) {
        if let value = notification.userInfo?[AgentNotification.bundlePathKey] {
            guard let path = value as? String,
                  let ownIdentifier = Bundle.main.bundleIdentifier,
                  let accepted = AgentNotification.acceptedBundleURL(fromPath: path, bundleIdentifier: ownIdentifier)
            else {
                logger.error("Agent \(self.groupID, privacy: .public) ignored a configuration change naming another bundle: \(String(describing: value), privacy: .private)")
                return
            }
            bundleURL = accepted
        }
        do {
            let configuration = try loadConfiguration()
            store?.updateGroup(groupID) { $0 = configuration.group }
            preferences?.update { $0 = configuration.preferences }
            applyDockPresence(for: configuration)
            logger.notice("Agent \(self.groupID, privacy: .public) reloaded its configuration")
        } catch {
            logger.error("Agent \(self.groupID, privacy: .public): reloading the configuration failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Dock menu

    /// Runs the agent as a regular app while its Dock menu is on — the Dock asks only apps it shows
    /// as running for a menu — and as an agent app without a Dock presence otherwise. The menu bar
    /// it then gets (shown only while the agent is active, that is while its popup is open) has just
    /// Hide and Quit, named after the group.
    private func applyDockPresence(for configuration: AgentConfiguration) {
        let showsDockMenu = configuration.preferences.showsStandaloneDockMenus
        NSApp.mainMenu = showsDockMenu ? MainMenuBuilder.makeAgentMenu(groupName: configuration.group.name) : nil
        let policy: NSApplication.ActivationPolicy = showsDockMenu ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        if !NSApp.setActivationPolicy(policy) {
            logger.error("Agent \(self.groupID, privacy: .public) couldn't switch to activation policy \(policy.rawValue)")
        }
    }

    /// The tile's menu, asked for on every right-click or Control-click. The Dock draws it itself,
    /// without item images, so the items are listed by the name they're shown with (an alias, when
    /// they have one), apps checked while they run, and
    /// items that can't be opened (`ItemAction.available` in `.dockMenu`) disabled; it adds its
    /// own items (Options, Show All Windows, Hide, Quit) below.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard preferences?.preferences.showsStandaloneDockMenus == true,
              let group = store?.group(withID: groupID)
        else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        if group.apps.isEmpty {
            let placeholder = NSMenuItem(title: L10n.Item.emptyGroup, action: nil, keyEquivalent: "")
            placeholder.isEnabled = false
            menu.addItem(placeholder)
        }
        for app in group.apps {
            let item = NSMenuItem(title: app.displayName, action: #selector(openAppFromDockMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app.bundleIdentifier
            let isRunning = runningApps.isRunning(app)
            item.state = isRunning ? .on : .off
            item.isEnabled = isRunning || ItemAction.available(for: app, presence: icons.presence(of: app), in: .dockMenu).contains(.open)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let hasRunningApps = runningApps.runningCount(in: group) > 0
        menu.addItem(dockMenuItem(L10n.Common.openAll, action: #selector(openAllFromDockMenu(_:)), isEnabled: !group.apps.isEmpty))
        menu.addItem(dockMenuItem(L10n.Common.hideAll, action: #selector(hideAllFromDockMenu(_:)), isEnabled: hasRunningApps))
        menu.addItem(dockMenuItem(L10n.Common.closeAll, action: #selector(closeAllFromDockMenu(_:)), isEnabled: hasRunningApps))
        menu.addItem(.separator())
        menu.addItem(dockMenuItem(L10n.GroupSettings.menuItem, action: #selector(groupSettingsFromDockMenu(_:)), isEnabled: true))
        return menu
    }

    private func dockMenuItem(_ title: String, action: Selector, isEnabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = isEnabled
        return item
    }

    /// Opens the item — an app is brought to the front when it's running.
    @objc private func openAppFromDockMenu(_ sender: NSMenuItem) {
        guard let group = store?.group(withID: groupID),
              let identifier = (sender.representedObject as? String)?.lowercased(),
              let app = group.apps.first(where: { $0.normalizedBundleIdentifier == identifier })
        else { return }
        popupController?.close(reason: .appAction)
        open(app, in: group)
    }

    @objc private func openAllFromDockMenu(_ sender: NSMenuItem) {
        guard let group = store?.group(withID: groupID) else { return }
        popupController?.close(reason: .appAction)
        openAll(group)
    }

    @objc private func hideAllFromDockMenu(_ sender: NSMenuItem) {
        guard let group = store?.group(withID: groupID) else { return }
        popupController?.close(reason: .appAction)
        hideAll(group)
    }

    @objc private func closeAllFromDockMenu(_ sender: NSMenuItem) {
        guard let group = store?.group(withID: groupID) else { return }
        popupController?.close(reason: .appAction)
        closeAll(group, mode: .graceful)
    }

    @objc private func groupSettingsFromDockMenu(_ sender: NSMenuItem) {
        popupController?.close(reason: .appAction)
        openGroupSettings()
    }

    // MARK: - Actions

    private func open(_ app: AppReference, in group: DockGroup) {
        let restoresWindows = preferences?.preferences.restoresWindowsOfRunningApps ?? PopupPreferences().restoresWindowsOfRunningApps
        Task { @MainActor in
            LaunchReportPresenter.presentProblems(in: await launcher.open(app, inGroup: group, restoringWindows: restoresWindows, source: .standaloneAgent))
        }
    }

    private func openAll(_ group: DockGroup) {
        Task { @MainActor in
            LaunchReportPresenter.presentProblems(in: await launcher.openAll(group, source: .standaloneAgent))
        }
    }

    /// Close All from the popup or the Dock menu. While "Ask for authentication before quitting
    /// apps" is on (the main app's setting, in the configuration), a group's own app can't ask for
    /// it — only the main app does — so it quits nothing and says why.
    private func closeAll(_ group: DockGroup, mode: QuitMode) {
        if let failure = quitAuthentication.refusalWithoutAsking(interactive: false) {
            logger.notice("Close All in group \(group.id, privacy: .public): needs authentication, which a group's own app can't ask for; nothing quit")
            LaunchReportPresenter.presentRefusal(failure)
            return
        }
        LaunchReportPresenter.presentProblems(in: terminator.closeAll(group, mode: mode))
    }

    private func hideAll(_ group: DockGroup) {
        Task { @MainActor in
            LaunchReportPresenter.presentProblems(in: await terminator.hideAllSettled(group))
        }
    }

    /// Groups are edited in the main app: open its group window.
    private func openMainApp() {
        guard let url = URL(string: "cybokrondockgroups://groups") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Group Settings (the popup's gear, the Dock menu): the main app's group window on this group,
    /// through its link — which also launches the main app when it isn't running.
    private func openGroupSettings() {
        NSWorkspace.shared.open(URLCommand.groupSettingsURL(for: groupID))
    }

    private func presentDamagedBundleAlert(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.Agent.damagedTitle
        alert.informativeText = L10n.Agent.damagedMessage(error.localizedDescription, appName: AppInfo.name)
        NSApp.activate()
        alert.runModal()
    }
}

enum AgentLaunchError: LocalizedError {
    case groupMismatch

    var errorDescription: String? {
        L10n.Agent.groupMismatch
    }
}

/// The agent's one group, kept in memory: the main app owns the saved group list.
private struct FixedGroupPersistence: GroupPersisting {
    let groups: [DockGroup]

    func loadGroups() throws -> [DockGroup] { groups }
    func saveGroups(_ groups: [DockGroup]) throws {}
    func preserveUnreadableData() throws -> URL? { nil }
}

/// The preferences snapshot from the agent's configuration, kept in memory.
private struct FixedPreferencesPersistence: PreferencesPersisting {
    let preferences: PopupPreferences

    func loadPreferences() throws -> PopupPreferences? { preferences }
    func savePreferences(_ preferences: PopupPreferences) throws {}
    func preserveUnreadableData() throws -> URL? { nil }
}
