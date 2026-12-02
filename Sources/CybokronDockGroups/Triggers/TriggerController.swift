import AppKit
import Combine
import DockGroupsCore
import OSLog

/// Runs the triggers while the app runs (triggers spec §2.5, DECISION 1): it owns the triggers
/// (`TriggerStore`, `triggers.json`), their state (`TriggerStateStore`, `trigger-state.json`), the
/// coordinator, the notice and the sources — the clock, the workspace, the displays and the
/// network — and
/// passes what the sources see to the coordinator, which decides and carries out through
/// `AutomationBridge` with `TransitionTrigger.automation`: nothing a trigger does quits an app or
/// asks a question.
///
/// - Rule changes start the changed triggers from a fresh baseline (`rulesChanged`); group changes
///   delete the triggers of deleted groups — never after the groups couldn't be loaded — and
///   archived groups' triggers just don't run (`activeGroups` is `store.groups`).
/// - The launch is told 5 seconds after the app finished launching (the launch settle): a link or
///   a Siri or Shortcuts request meanwhile makes it quiet, and so does the marker an update's or a
///   language change's relaunch leaves (`markQuietRelaunch`).
/// - The display source runs only while a display trigger can run, the network source only while
///   an Ethernet or Wi-Fi trigger can — its Wi-Fi part only with Location access —, the lock
///   source only while a lock or unlock trigger can, and the power source only while a power source
///   trigger can on a Mac with a built-in battery (`TriggerSourceNeeds`). Without a battery, a
///   runnable power source trigger only listens for one being found (`BatteryAttachWatching`).
/// - Location access (`LocationAccess`) is looked at only once a Wi-Fi trigger exists, and asked for
///   only by the editor's Allow…: no other trigger ever needs or asks for a permission.
/// - Only the main app creates one (`AppDelegate`): a standalone group's agent never evaluates,
///   runs or registers anything.
@MainActor
final class TriggerController: ObservableObject {
    /// How long after the launch it's told, so requests that came with it are seen first.
    static let launchSettle: Duration = .seconds(5)
    /// How long the quiet-launch marker lasts.
    static let quietRelaunchWindow: TimeInterval = 2 * 60

    let store: TriggerStore
    let loginItem: LoginItem
    /// Location access, for Wi-Fi triggers only.
    let locationAccess: LocationAccess
    let coordinator: TriggerCoordinator
    /// The state as the coordinator keeps it, for the rows' last-run lines and the pause.
    @Published private(set) var state: TriggerState
    /// When each trigger waiting for its delay runs, for the rows (`TriggerCoordinator.delayedUntil`).
    @Published private(set) var delayedUntil: [GroupTrigger.ID: Date] = [:]

    private let groups: GroupStore
    private let stateStore: TriggerStateStore
    private let notice: TriggerNoticePanel
    private var clock: ClockSource?
    private var workspace: WorkspaceSource?
    private var displaySource: DisplaySource?
    private var networkSource: NetworkSource?
    private var screenLockSource: ScreenLockSource?
    private var applicationPresenceSource: ApplicationPresenceSource?
    private var powerSource: PowerSource?
    private let powerMonitor: any PowerSourceMonitoring
    private let powerSleeper: (any Sleeping)?
    private let batteryAttach: any BatteryAttachWatching
    /// Whether this Mac has a built-in battery, as last read (at start, when the triggers or groups
    /// change while a power source trigger exists, when the editor opens, when a battery is found).
    @Published private(set) var hasInternalBattery: Bool
    private(set) var applicationObservationGeneration: UInt64 = 0
    /// In-memory; resets on app restart.
    @Published private(set) var monitorIdentifiedAppsOnlyForSession = false
    /// macOS cannot currently identify all running apps for the presence trigger.
    @Published private var applicationPresenceUncertain = false
    private var rules: [GroupTrigger]
    private var subscriptions: Set<AnyCancellable> = []
    private var launchSettle: Task<Void, Never>?
    /// Redraws what shows the pause when it ends.
    private var pauseEnd: Task<Void, Never>?
    /// The groups that were active (not archived) at the last look, to tell a restored one.
    private var activeGroupIDs: Set<DockGroup.ID> = []
    private var requestsDuringLaunch = 0
    private var isLaunchSettled = false
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "Triggers")

    /// - Parameters: `store`, `stateStore`, `loginItem` and `locationAccess` default to the app's own
    ///   files, login item and Location access. `noticeSlot` is the app's one notice at a time,
    ///   shared with the session clock's limit notice. `powerMonitor`, `powerSleeper` and
    ///   `batteryAttach` default to IOKit and `Task.sleep` (tests put in their own).
    init(
        groups: GroupStore,
        noticeSlot: NoticeSlot? = nil,
        store: TriggerStore? = nil,
        stateStore: TriggerStateStore? = nil,
        loginItem: LoginItem? = nil,
        locationAccess: LocationAccess? = nil,
        powerMonitor: (any PowerSourceMonitoring)? = nil,
        powerSleeper: (any Sleeping)? = nil,
        batteryAttach: (any BatteryAttachWatching)? = nil
    ) {
        let store = store ?? TriggerStore(persistence: JSONFileTriggerPersistence())
        let stateStore = stateStore ?? TriggerStateStore()
        self.groups = groups
        notice = TriggerNoticePanel(slot: noticeSlot ?? NoticeSlot())
        self.store = store
        self.stateStore = stateStore
        self.loginItem = loginItem ?? LoginItem()
        self.locationAccess = locationAccess ?? LocationAccess()
        let powerMonitor = powerMonitor ?? IOKitPowerSourceMonitor()
        self.powerMonitor = powerMonitor
        self.powerSleeper = powerSleeper
        self.batteryAttach = batteryAttach ?? IOKitBatteryAttachWatch()
        hasInternalBattery = powerMonitor.hasInternalBattery
        rules = store.triggers
        state = stateStore.state
        // Archived and deleted groups aren't in `groups.groups`: their triggers never run.
        coordinator = TriggerCoordinator(
            state: stateStore.state,
            rules: { [store] in store.triggers },
            activeGroups: { [groups] in Set(groups.groups.map(\.id)) }
        )
        // Authorized application triggers act only while their running code is confirmed; code
        // that isn't the approved code makes them wait for re-approval, saved at once.
        coordinator.verifyRunningApplicationIdentities()
        coordinator.onApplicationIdentityCodeChanged = { [weak self] ids in
            self?.store.requireApplicationReapproval(for: ids)
        }
        coordinator.onDelayedFiringsChange = { [weak self] in
            guard let self else { return }
            self.delayedUntil = self.coordinator.delayedUntil
        }
        coordinator.onApplicationObservationsNeedRestart = { [weak self] in
            guard let self, self.applicationPresenceSource != nil else { return }
            self.resetApplicationPresenceSource()
            self.objectWillChange.send()
        }
    }

    // MARK: - Starting

    /// Starts the triggers: their baseline, the coordinator's handler and notice, the sources, and —
    /// after the launch settle — the launch itself.
    func start(handler: AutomationHandling, launchedAsLoginItem: Bool, launchedAt: Date) {
        guard clock == nil else { return }
        notice.describe = { [weak self] notice in
            guard let trigger = self?.store.trigger(withID: notice.triggerID) else { return "" }
            return TriggerDescriptions.noticeDetail(trigger, isCatchUp: notice.isCatchUp, appName: AppInfo.name, calendar: .autoupdatingCurrent, locale: .autoupdatingCurrent)
        }
        coordinator.onStateChange = { [weak self] state in
            guard let self else { return }
            let pauseChanged = state.pausedUntil != self.state.pausedUntil
            self.stateStore.update(state)
            self.state = state
            if pauseChanged {
                self.watchPauseEnd()
            }
        }
        coordinator.noticePresenter = notice
        coordinator.handler = handler
        store.pruneTriggers(for: groups)
        rules = store.triggers
        activeGroupIDs = Set(groups.groups.map(\.id))
        coordinator.start()
        state = coordinator.state
        watchPauseEnd()

        // @Published says before the value changes: look once it has.
        store.$triggers
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.triggersChanged() }
            .store(in: &subscriptions)
        groups.$groups
            .combineLatest(groups.$archivedGroups)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.groupsChanged() }
            .store(in: &subscriptions)
        // Location access allowed or taken back: the Wi-Fi part starts or stops, the rows say so.
        locationAccess.$status
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.locationAccessChanged() }
            .store(in: &subscriptions)

        let clock = ClockSource(
            nextDue: { [weak self] in self?.coordinator.nextDue },
            onTick: { [weak self] in self?.coordinator.receive(.clock) }
        )
        self.clock = clock
        let workspace = WorkspaceSource { [weak self] signal in
            self?.handleWorkspaceSignal(signal)
        }
        self.workspace = workspace
        workspace.start()
        clock.start()
        displaySource = DisplaySource { [weak self] signal in self?.coordinator.receive(signal) }
        screenLockSource = ScreenLockSource { [weak self] signal in self?.coordinator.receive(signal) }
        networkSource = NetworkSource(
            send: { [weak self] signal in self?.coordinator.receive(signal) },
            authorization: { [weak self] in self?.locationAccess.status ?? .notDetermined }
        )
        let powerSource = PowerSource(monitor: powerMonitor, sleeper: powerSleeper) { [weak self] signal in
            self?.coordinator.receive(signal)
        }
        // The rows say when the power source can't be read (or can again).
        powerSource.watcher.onStatusChange = { [weak self] in self?.objectWillChange.send() }
        self.powerSource = powerSource
        let presenceSource = ApplicationPresenceSource { [weak self] generation, sequence, counts in
            self?.handleApplicationSnapshot(generation: generation, sequence: sequence, counts: counts)
        }
        self.applicationPresenceSource = presenceSource
        updateSources()
        resetApplicationPresenceSource()

        launchSettle = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.launchSettle)
            guard let self, !Task.isCancelled else { return }
            self.isLaunchSettled = true
            let kind = LaunchClassifier.kind(
                launchedAsLoginItem: launchedAsLoginItem,
                consoleSessionStart: LaunchSignals.consoleSessionStart(),
                launchedAt: launchedAt,
                hadRequest: self.requestsDuringLaunch > 0
            )
            let counted = self.coordinator.launchKind(kind)
            self.logger.notice("Launch: \(String(describing: counted), privacy: .public)")
            self.coordinator.receive(.launched(counted))
            self.clock?.reschedule()
        }
    }

    /// A link, a document or a Siri or Shortcuts request reached the app: while the launch settles,
    /// it makes the launch quiet.
    func noteRequest() {
        guard !isLaunchSettled else { return }
        requestsDuringLaunch += 1
    }

    /// The app is about to relaunch for an update or a language change: the launch after it is
    /// quiet. Written to disk right away.
    func markQuietRelaunch() {
        coordinator.markQuietLaunch(until: Date().addingTimeInterval(Self.quietRelaunchWindow))
        stateStore.update(coordinator.state)
        stateStore.flushPendingSave()
    }

    /// Before the app quits.
    func flush() {
        store.flushPendingSave()
        stateStore.flushPendingSave()
    }

    // MARK: - Pausing

    var isPaused: Bool { coordinator.isPaused }

    func pause(_ length: TriggerPauseLength) {
        coordinator.pause(length)
    }

    func resume() {
        coordinator.resume()
    }

    /// How triggers are paused now; `nil` while they run.
    enum PauseStatus: Equatable {
        /// Until a time, as "18:00" or "Tomorrow at 0:00".
        case until(String)
        case untilResumed
        /// They ran too often (`TriggerBudget`).
        case budget
    }

    var pauseStatus: PauseStatus? {
        guard let until = state.pausedUntil, state.isPaused(at: Date()) else { return nil }
        if state.pauseReason == .budget { return .budget }
        // Until I Resume Them pauses until the distant future.
        if until.timeIntervalSinceNow > 365 * 24 * 3600 { return .untilResumed }
        return .until(Self.pauseEndText(until))
    }

    /// The pause as the menu bar menu and the group window say it: "Triggers paused until 18:00".
    var pauseDescription: String? {
        switch pauseStatus {
        case nil: return nil
        case .until(let time): return L10n.Triggers.MenuBar.pausedUntil(time)
        case .untilResumed: return L10n.Triggers.MenuBar.pausedIndefinitely
        case .budget: return TriggerBudget.pauseMessage
        }
    }

    /// The time of today, or the day and time ("Tomorrow at 0:00") of another day.
    private static func pauseEndText(_ date: Date) -> String {
        if Calendar.autoupdatingCurrent.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    /// Once the pause ends, what shows it shows the triggers running again.
    private func watchPauseEnd() {
        pauseEnd?.cancel()
        pauseEnd = nil
        guard let until = state.pausedUntil, until.timeIntervalSinceNow > 0, until.timeIntervalSinceNow < 365 * 24 * 3600 else { return }
        pauseEnd = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow + 1))
            guard !Task.isCancelled else { return }
            self?.objectWillChange.send()
        }
    }

    // MARK: - What the rows show

    /// Whether any trigger is on and can run.
    var hasRunnableTriggers: Bool { store.enabledCount > 0 }

    static func summary(of trigger: GroupTrigger) -> String {
        TriggerDescriptions.summary(trigger, appName: AppInfo.name, calendar: .autoupdatingCurrent, locale: .autoupdatingCurrent)
    }

    /// The last-run line of `trigger`, or why it can't run: an application trigger's approval, a VPN
    /// isn't watched (TS-8), a Wi-Fi network waits for Location access.
    func statusLine(of trigger: GroupTrigger) -> String {
        // An application trigger that runs nothing because of its approval says why, instead of
        // the generic "can't run" (a newer version's trigger keeps its own message).
        // An authorized one whose running code is confirmed (or being checked), or that was just
        // skipped because it couldn't be confirmed, tells its last run instead.
        if !trigger.isFromNewerVersion, let state = trigger.applicationIdentityState,
           let line = L10n.Triggers.Identity.statusLine(state),
           state != .verificationUnavailable || showsIdentityUnavailable(trigger) {
            return line
        }
        if let problem = trigger.problem { return problem }
        if groups.archivedGroup(withID: trigger.groupID) != nil {
            return L10n.Triggers.GroupWindow.archived
        }
        if case .applicationPresence = trigger.event, trigger.canRun, applicationPresenceUncertain {
            return L10n.Triggers.GroupWindow.waitingForApplicationIdentity
        }
        if case .condition(.vpn, _) = trigger.event {
            return L10n.Triggers.GroupWindow.vpnNotWatched
        }
        if case .condition(.powerSource, _) = trigger.event,
           let line = TriggerDescriptions.powerSourceStatus(hasInternalBattery: hasInternalBattery, status: powerSourceStatus) {
            return line
        }
        if trigger.event.needsLocation, !locationAccess.status.allowsNetworkNames {
            return L10n.Triggers.GroupWindow.waitingForLocation
        }
        let name = groups.group(withID: trigger.groupID)?.name ?? ""
        return TriggerDescriptions.lastRun(state.entry(for: trigger.id), groupName: name, now: Date(), calendar: .autoupdatingCurrent, locale: .autoupdatingCurrent)
    }

    /// The approval label under an application trigger's status line (`TriggerIdentityLabel`), or
    /// `nil` for none: not for other events or a newer version's trigger, and not for an authorized
    /// one whose running code is confirmed or being checked (its status line tells its last run).
    func identityBadge(of trigger: GroupTrigger) -> TriggerApplicationIdentityState? {
        guard !trigger.isFromNewerVersion, let state = trigger.applicationIdentityState else { return nil }
        if state == .verificationUnavailable, !coordinator.applicationIdentityIsUnconfirmed(trigger) { return nil }
        return state
    }

    /// Whether an authorized application trigger's line says its code can't be checked: not when
    /// its code is confirmed or being checked, and not when its last outcome already tells that it
    /// was skipped for this reason.
    private func showsIdentityUnavailable(_ trigger: GroupTrigger) -> Bool {
        guard coordinator.applicationIdentityIsUnconfirmed(trigger) else { return false }
        return state.entry(for: trigger.id).lastOutcome != .skipped(.applicationNotConfirmed)
    }

    // MARK: - Changes

    private func triggersChanged() {
        let previous = rules
        rules = store.triggers
        coordinator.rulesChanged(previous: previous)
        resetApplicationPresenceSource()
        clock?.reschedule()
        updateSources()
        objectWillChange.send()
    }

    /// Triggers of deleted groups go. A restored group's triggers start from a fresh baseline, as
    /// turned-on ones do: what came while it was archived never runs.
    private func groupsChanged() {
        let newActive = Set(groups.groups.map(\.id))
        let oldActive = activeGroupIDs
        let restored = newActive.subtracting(oldActive)
        activeGroupIDs = newActive
        store.pruneTriggers(for: groups)
        if store.triggers.contains(where: { restored.contains($0.groupID) }) {
            let asBefore = store.triggers.map { trigger -> GroupTrigger in
                guard restored.contains(trigger.groupID) else { return trigger }
                var off = trigger
                off.isEnabled = false
                return off
            }
            coordinator.rulesChanged(previous: asBefore)
        }
        // An archived or deleted group's trigger that waits for its delay is cancelled.
        coordinator.revalidateDelayedFirings()
        clock?.reschedule()
        updateSources()
        if oldActive != newActive {
            resetApplicationPresenceSource()
        }
        objectWillChange.send()
    }

    /// Starts the sources the triggers that can run need, and stops the others. Location access is
    /// looked at — never asked for — once a Wi-Fi trigger exists; the battery is read again once a
    /// power source trigger can run.
    private func updateSources() {
        let activeGroups = Set(groups.groups.map(\.id))
        let wantsPower = TriggerSourceNeeds.of(rules: store.triggers, activeGroups: activeGroups, hasInternalBattery: true).contains(.power)
        if wantsPower {
            readInternalBattery()
        }
        let needs = TriggerSourceNeeds.of(rules: store.triggers, activeGroups: activeGroups, hasInternalBattery: hasInternalBattery)
        if let displaySource {
            if needs.contains(.displays) { displaySource.start() } else { displaySource.stop() }
        }
        if let screenLockSource {
            if needs.contains(.screenLock) { screenLockSource.start() } else { screenLockSource.stop() }
        }
        if store.triggers.contains(where: { $0.event.needsLocation }) {
            locationAccess.lookIfNeeded()
        }
        networkSource?.watch(NetworkSource.Watching(
            ethernet: needs.contains(.ethernet),
            wifi: needs.contains(.wifi) && locationAccess.status.allowsNetworkNames
        ))
        if let powerSource {
            if needs.contains(.power) { powerSource.start() } else { powerSource.stop() }
            // No battery found yet (IOKit can take seconds at boot): wait for one, nothing polled.
            if wantsPower, !hasInternalBattery {
                isListeningForBattery = batteryAttach.start { [weak self] in self?.batteryAttached() }
            } else {
                batteryAttach.stop()
                isListeningForBattery = false
            }
        }
    }

    /// Whether it waits for IOKit to find a battery (a power source trigger on a Mac without one).
    private(set) var isListeningForBattery = false

    /// Whether the power source is watched now.
    var isWatchingPowerSource: Bool { powerSource?.isWatching ?? false }

    /// What the power source watcher says about itself (`.idle` before the start).
    var powerSourceStatus: PowerSourceStatus { powerSource?.status ?? .idle }

    /// Reads whether this Mac has a built-in battery now (the editor, when it opens); the sources
    /// follow when it changed.
    @discardableResult
    func refreshInternalBattery() -> Bool {
        if readInternalBattery() {
            updateSources()
        }
        return hasInternalBattery
    }

    /// Reads the battery; whether the answer changed.
    @discardableResult
    private func readInternalBattery() -> Bool {
        let found = powerMonitor.hasInternalBattery
        guard found != hasInternalBattery else { return false }
        hasInternalBattery = found
        return true
    }

    /// IOKit's batteries changed: a battery found late starts the power source.
    private func batteryAttached() {
        refreshInternalBattery()
        objectWillChange.send()
    }

    private func locationAccessChanged() {
        updateSources()
        objectWillChange.send()
    }

    /// The lowercased bundle identifiers of every enabled runnable `applicationPresence` trigger in an
    /// active group, as keys for the presence source.
    private func applicationPresenceKeys() -> Set<String> {
        let activeGroupIDs = Set(groups.groups.map(\.id))
        return Set(store.triggers.compactMap { trigger -> String? in
            guard trigger.canRun else { return nil }
            guard case .applicationPresence(let bundleIdentifier, _) = trigger.event else { return nil }
            guard activeGroupIDs.contains(trigger.groupID) else { return nil }
            return bundleIdentifier.lowercased()
        })
    }

    /// Stops the presence source and its observations, bumps the generation monotonically, then restarts
    /// them under the current rules if a runnable `applicationPresence` rule exists in an active group.
    private func resetApplicationPresenceSource() {
        applicationPresenceUncertain = false
        applicationPresenceSource?.stop()
        coordinator.stopApplicationObservations()
        guard applicationObservationGeneration < UInt64.max else { return }
        applicationObservationGeneration += 1
        let generation = applicationObservationGeneration
        let keys = applicationPresenceKeys()
        if !keys.isEmpty, coordinator.beginApplicationObservations(generation: generation) {
            applicationPresenceSource?.start(keys: keys, generation: generation, ignoreUnidentified: monitorIdentifiedAppsOnlyForSession)
        }
    }

    // MARK: - What the editor reads

    /// The displays connected now, for the editor's chooser and Use Current Displays.
    func connectedDisplays() -> [DisplayIdentity] {
        DisplaySource.connectedDisplays() ?? []
    }

    /// The Wi-Fi network the Mac is on, for Use Current Network; `nil` without Location access, off
    /// Wi-Fi, or when its name can't be a trigger's.
    func currentWiFiNetworkName() -> String? {
        guard case .connected(let network) = WiFiSource.reading(authorization: locationAccess.status), network.isValid else { return nil }
        return network.name
    }

    // MARK: - Approving an application trigger's app

    /// Approves application triggers' apps for the editor; tests put in their own.
    lazy var applicationApprover = TriggerApplicationApprover(store: store)

    /// The editor's Approve button: checks the code of the trigger's app running now and, only when
    /// it is verified, saves it as the trigger's approved code (`TriggerApplicationApprover`).
    /// Cancelled with the calling task. Doesn't turn the trigger on.
    /// An ad-hoc signed app is approved only after `confirmAdHoc` answers `true`.
    func approveApplication(ofTrigger id: GroupTrigger.ID, confirmAdHoc: TriggerApplicationApprover.AdHocConfirmation? = nil) async -> TriggerApplicationApprovalOutcome {
        await applicationApprover.approve(triggerID: id, confirmAdHoc: confirmAdHoc)
    }

    /// Internal seam for tests to simulate application presence snapshots deterministically.
    internal func handleApplicationSnapshot(generation: UInt64, sequence: UInt64, counts: [String: Int]) {
        guard generation == applicationObservationGeneration, applicationPresenceSource?.isObserving == true else { return }
        // The status follows the coordinator's verdict: a rejected (stale) snapshot leaves it alone,
        // and a stopped tracker (refresh failed, can't act) is shown as unknown, not left stale.
        switch coordinator.observeApplications(generation: generation, sequence: sequence, counts: counts) {
        case .rejected: break
        case .stopped: applicationPresenceUncertain = true
        case .accepted(let isUncertain): applicationPresenceUncertain = isUncertain
        }
    }

    /// Internal seam for tests to simulate workspace sleep/wake / session changes without
    /// relying on real NSWorkspace notifications.
    internal func handleWorkspaceSignal(_ signal: TriggerSignal) {
        let couldActBefore = coordinator.environment.canAct
        coordinator.receive(signal)
        let canActAfter = coordinator.environment.canAct
        switch signal {
        case .screens, .session:
            if couldActBefore != canActAfter {
                if canActAfter {
                    // Woke or came back to the session: no identity confirmed before the gap
                    // counts; the new generation's first snapshot is a baseline and its refresh
                    // starts fresh checks.
                    coordinator.resetApplicationIdentityVerification()
                    resetApplicationPresenceSource()
                } else {
                    applicationPresenceUncertain = false
                    applicationPresenceSource?.stop()
                    coordinator.stopApplicationObservations()
                    // Nothing checked or watched while the Mac can't act.
                    coordinator.resetApplicationIdentityVerification()
                }
            }
        default:
            break
        }
    }

    internal func setMonitorIdentifiedAppsOnlyForSession(_ enabled: Bool) {
        guard enabled != monitorIdentifiedAppsOnlyForSession else { return }
        applicationPresenceSource?.stop()
        coordinator.cancelApplicationPresenceForPolicyChange()
        monitorIdentifiedAppsOnlyForSession = enabled
        resetApplicationPresenceSource()
    }

    /// Minimal read-only observation state for test assertions.
    var isApplicationPresenceObserving: Bool {
        applicationPresenceSource?.isObserving ?? false
    }
}

/// What triggers do, done the way the app's own buttons do it (triggers spec §2.5): Start and Finish
/// through the `ContextSwitcher` with the trigger they're given (always
/// `TransitionTrigger.automation`), Open All through the launcher, the popup through the popup's
/// controller. Problems — items that couldn't open, apps that couldn't be hidden — are shown after
/// the action returns, so an alert never holds the next trigger up. A Start or Finish that fails
/// (the group is gone) returns `nil`.
@MainActor
final class AutomationBridge: AutomationHandling {
    struct Actions {
        let group: (DockGroup.ID) -> DockGroup?
        let currentGroupID: () -> DockGroup.ID?
        let currentGroupStartTrigger: () -> TransitionTrigger?
        let start: (DockGroup.ID, TransitionTrigger) async throws -> TransitionReport
        let finish: (DockGroup.ID, TransitionTrigger, Bool) async throws -> TransitionReport
        let openAll: (DockGroup) async -> LaunchReport
        let showPopup: (DockGroup) -> Void
    }

    private let actions: Actions
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "Triggers")

    init(actions: Actions) {
        self.actions = actions
    }

    func group(withID id: DockGroup.ID) -> DockGroup? { actions.group(id) }
    var currentGroupID: DockGroup.ID? { actions.currentGroupID() }
    var currentGroupStartTrigger: TransitionTrigger? { actions.currentGroupStartTrigger() }

    func startGroup(_ id: DockGroup.ID, trigger: TransitionTrigger) async -> TransitionReport? {
        do {
            let report = try await actions.start(id, trigger)
            Self.presentLater(report)
            return report
        } catch {
            logger.error("A trigger couldn't start group \(id, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func finishGroup(_ id: DockGroup.ID, trigger: TransitionTrigger, showsPrevious: Bool) async -> TransitionReport? {
        do {
            let report = try await actions.finish(id, trigger, showsPrevious)
            Self.presentLater(report)
            return report
        } catch {
            logger.error("A trigger couldn't finish group \(id, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func openAllItems(of group: DockGroup) async -> LaunchReport {
        let report = await actions.openAll(group)
        Task { @MainActor in LaunchReportPresenter.presentProblems(in: report) }
        return report
    }

    func showPopup(of group: DockGroup) {
        actions.showPopup(group)
    }

    private static func presentLater(_ report: TransitionReport) {
        Task { @MainActor in LaunchReportPresenter.presentProblems(in: report) }
    }
}
