import Combine
import Foundation

/// A one-shot wait that runs an action on the main actor; the session clock's timers.
@MainActor
public protocol SessionClockScheduling {
    /// Runs `action` after `delay`, give or take `tolerance`. Cancelling (or releasing) the
    /// returned value stops it.
    func schedule(after delay: Duration, tolerance: Duration, _ action: @escaping @MainActor () -> Void) -> AnyCancellable
}

/// Waits on `SuspendingClock`, which stands still while the Mac sleeps: a wait never wakes the Mac
/// and never fires for time spent asleep. The tolerance lets the system group the wake-up with
/// others.
public struct SuspendingClockScheduler: SessionClockScheduling {
    nonisolated public init() {}

    public func schedule(after delay: Duration, tolerance: Duration, _ action: @escaping @MainActor () -> Void) -> AnyCancellable {
        let task = Task { @MainActor in
            do {
                try await Task.sleep(for: delay, tolerance: tolerance, clock: .suspending)
            } catch {
                return
            }
            action()
        }
        return AnyCancellable { task.cancel() }
    }
}

/// Connects the session clock (`SessionClock`) to the app (design session-clock.md §2.3, §3.1):
/// follows Start and Finish through `ContextSession`, reports sleep, wake, the day change and
/// clock and time zone changes to it, runs its checkpoint every `SessionClock.checkpointInterval`
/// — only while it's counting — and works out the menu bar label, refreshed once a minute only
/// while the label shows time.
///
/// It never finishes a group, quits or closes anything, and sets no time limit; it tells the
/// limit's notifier (`limits`) about Start, Finish, sleep and wake.
@MainActor
public final class SessionClockDriver {
    /// How much the label's minute refresh may drift so the system can group wake-ups (D10).
    public static let labelRefreshTolerance: Duration = .seconds(5)
    /// How much the checkpoint may drift.
    public static let checkpointTolerance: Duration = .seconds(60)
    /// `NSWorkspace.willSleepNotification` and `didWakeNotification`, posted on
    /// `NSWorkspace.shared.notificationCenter` (named here so the core needn't import AppKit).
    public static let willSleepNotification = Notification.Name("NSWorkspaceWillSleepNotification")
    public static let didWakeNotification = Notification.Name("NSWorkspaceDidWakeNotification")

    public let clock: SessionClock
    /// The label the menu bar item should show now.
    public private(set) var label: MenuBarClockLabel = .appIcon
    /// Called when `label` changes.
    public var onLabelChange: (@MainActor (MenuBarClockLabel) -> Void)?
    /// The time limit and its notice (session-clock.md §3.2–§3.4); the app sets it.
    public var limits: SessionLimitNotifier?

    /// Whether the label's next minute refresh is waiting.
    public var isLabelRefreshScheduled: Bool { labelRefresh != nil }
    /// Whether the next checkpoint is waiting.
    public var isCheckpointScheduled: Bool { checkpointWait != nil }

    private let session: ContextSession
    private let showsTime: @MainActor () -> Bool
    private let emoji: @MainActor (DockGroup.ID) -> String?
    private let scheduler: SessionClockScheduling
    private let locale: @MainActor () -> Locale
    private var labelRefresh: AnyCancellable?
    private var checkpointWait: AnyCancellable?
    private var isAsleep = false
    private var subscriptions: Set<AnyCancellable> = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// - Parameters:
    ///   - clock: The session clock it drives.
    ///   - session: Start and Finish; every new `sessionToken` begins a clock session (D11).
    ///   - showsTime: `PopupPreferences.showsSessionTimeInMenuBar`.
    ///   - emoji: A group's emoji; `nil` when there's no such active group.
    ///   - scheduler: The timers; tests pass their own.
    ///   - locale: The locale the elapsed time is formatted in.
    public init(
        clock: SessionClock,
        session: ContextSession,
        showsTime: @escaping @MainActor () -> Bool,
        emoji: @escaping @MainActor (DockGroup.ID) -> String?,
        scheduler: SessionClockScheduling = SuspendingClockScheduler(),
        locale: @escaping @MainActor () -> Locale = { .autoupdatingCurrent }
    ) {
        self.clock = clock
        self.session = session
        self.showsTime = showsTime
        self.emoji = emoji
        self.scheduler = scheduler
        self.locale = locale
    }

    /// Starts following `session` and the system's notifications: the day, clock and time zone
    /// changes on `center`, sleep and wake on `workspaceCenter` (`NSWorkspace`'s).
    ///
    /// `ContextSession` publishes before it changes, so a change is read once the current
    /// main-queue turn has finished, when the Start or Finish is complete.
    public func start(center: NotificationCenter = .default, workspaceCenter: NotificationCenter) {
        guard subscriptions.isEmpty, observers.isEmpty else { return }
        session.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sessionChanged() }
            .store(in: &subscriptions)
        observe(center, .NSCalendarDayChanged) { $0.calendarDayChanged() }
        observe(center, .NSSystemClockDidChange) { $0.systemClockChanged() }
        observe(center, .NSSystemTimeZoneDidChange) { $0.timeZoneChanged() }
        observe(workspaceCenter, Self.willSleepNotification) { $0.systemWillSleep() }
        observe(workspaceCenter, Self.didWakeNotification) { $0.systemDidWake() }
        sessionChanged()
    }

    /// Quitting the app: the clock session ends (its time is recorded while time per group is on,
    /// D6), the timers stop and nothing is followed any more.
    public func stop() {
        subscriptions.removeAll()
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        limits?.stop()
        clock.end()
        labelRefresh = nil
        checkpointWait = nil
    }

    // MARK: Events

    /// Start, Finish or a removed group changed `ContextSession`: the clock follows its
    /// `sessionToken` (a new token begins a session, none ends it).
    public func sessionChanged() {
        let token = clock.session?.token
        clock.sync(with: session)
        if clock.session?.token != token {
            restartCheckpoint()
        }
        limits?.sessionChanged()
        refreshLabel()
    }

    public func systemWillSleep() {
        clock.systemWillSleep()
        limits?.systemWillSleep()
        isAsleep = true
        // Nothing waits while the Mac sleeps; wake starts them again.
        labelRefresh = nil
        checkpointWait = nil
    }

    public func systemDidWake() {
        isAsleep = false
        clock.systemDidWake()
        restartCheckpoint()
        refreshLabel()
        limits?.systemDidWake()
    }

    public func calendarDayChanged() {
        clock.calendarDayChanged()
        restartCheckpoint()
        refreshLabel()
    }

    public func systemClockChanged() {
        clock.systemClockChanged()
        restartCheckpoint()
        refreshLabel()
    }

    public func timeZoneChanged() {
        clock.timeZoneChanged()
        restartCheckpoint()
        refreshLabel()
    }

    /// `keepsSessionTimes` or `showsSessionTimeInMenuBar` changed.
    public func preferencesChanged() {
        clock.recordingSettingChanged()
        restartCheckpoint()
        refreshLabel()
    }

    /// A group was renamed, got another emoji, or was removed.
    public func groupsChanged() {
        refreshLabel()
    }

    // MARK: Label

    /// Works out the label; while it shows time, waits for the next whole elapsed minute.
    public func refreshLabel() {
        let current = session.current
        // A session belongs to the group it began for; a group shown again by Finish has none.
        let elapsed = clock.session?.groupID == current ? clock.elapsed() : nil
        let next = MenuBarClockLabel.make(emoji: current.flatMap(emoji), elapsed: elapsed, showsTime: showsTime(), locale: locale())
        if next != label {
            label = next
            onLabelChange?(next)
        }
        labelRefresh = nil
        guard case .emojiAndTime = next, !isAsleep, let elapsed else { return }
        labelRefresh = scheduler.schedule(
            after: MenuBarClockLabel.delayUntilNextMinute(after: elapsed),
            tolerance: Self.labelRefreshTolerance
        ) { [weak self] in
            self?.labelRefresh = nil
            self?.refreshLabel()
        }
    }

    // MARK: Checkpoint

    /// Waits `checkpointInterval` from now while the clock counts; stops waiting otherwise.
    private func restartCheckpoint() {
        checkpointWait = nil
        guard clock.isCounting, !isAsleep else { return }
        checkpointWait = scheduler.schedule(after: SessionClock.checkpointInterval, tolerance: Self.checkpointTolerance) { [weak self] in
            guard let self else { return }
            self.checkpointWait = nil
            self.clock.checkpoint()
            self.restartCheckpoint()
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor @Sendable (SessionClockDriver) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self)
            }
        }
        observers.append((center, observer))
    }
}
