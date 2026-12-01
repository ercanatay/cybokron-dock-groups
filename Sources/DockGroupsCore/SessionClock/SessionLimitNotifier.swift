import Combine
import Foundation
import OSLog

/// The time limits the user can choose for the current session (session-clock.md §3.2, D2, D10).
public enum SessionTimeLimit {
    /// The menu's ready-made limits, in minutes.
    public static let presetMinutes = [25, 50, 90]
    /// Custom…: values outside are refused, never clamped.
    public static let customMinutes = 5...480
    /// 5 More Minutes.
    public static let moreTime: Duration = .seconds(5 * 60)

    public static func isValid(minutes: Int) -> Bool {
        customMinutes.contains(minutes)
    }

    /// "25 minutes", "90 minutes": a limit in the menu, spelled by Foundation.
    public static func minutesText(_ minutes: Int, locale: Locale) -> String {
        format(TimeInterval(minutes * 60), units: [.minute], style: .full, locale: locale) ?? "\(minutes)"
    }

    /// "38m", "1h 5m": the awake time left, rounded up to whole minutes so it never reads "0m"
    /// before the limit is reached.
    public static func remainingText(_ remaining: Duration, locale: Locale) -> String {
        let seconds = max(remaining.components.seconds + (remaining.components.attoseconds > 0 ? 1 : 0), 0)
        let minutes = (seconds + 59) / 60
        return format(TimeInterval(minutes * 60), units: [.hour, .minute], style: .abbreviated, locale: locale) ?? "\(minutes)"
    }

    private static func format(_ interval: TimeInterval, units: NSCalendar.Unit, style: DateComponentsFormatter.UnitsStyle, locale: Locale) -> String? {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = style
        formatter.allowedUnits = units
        formatter.zeroFormattingBehavior = .dropAll
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: interval)
    }
}

/// The notice when a session's limit is reached (session-clock.md §3.3).
public struct SessionLimitNotice: Hashable, Sendable {
    /// How long the notice waits for an answer before it closes by itself (D10, as Ask First).
    public static let answerTimeout: Duration = .seconds(120)

    /// The session it's for; a click on a notice of an ended session does nothing.
    public let token: UUID
    public let groupID: DockGroup.ID
    public let groupName: String
    /// The wall time the limit was reached.
    public let timeUpAt: Date
    /// Set when the notice comes late, after it couldn't be shown (§3.4).
    public let lateReason: SessionNoticeDeferral?

    public init(token: UUID, groupID: DockGroup.ID, groupName: String, timeUpAt: Date, lateReason: SessionNoticeDeferral?) {
        self.token = token
        self.groupID = groupID
        self.groupName = groupName
        self.timeUpAt = timeUpAt
        self.lateReason = lateReason
    }
}

/// How a limit notice ended.
public enum SessionLimitAnswer: Hashable, Sendable {
    /// The user clicked Finish.
    case finish
    /// The user clicked 5 More Minutes.
    case moreTime
    /// The user clicked Ignore.
    case ignore
    /// No answer within `SessionLimitNotice.answerTimeout`.
    case timedOut
    /// Closed by the app: the session ended, a new limit was chosen, or the app quits.
    case dismissed
}

/// Shows the limit notice (the app's panel); tests answer for it.
@MainActor
public protocol SessionLimitNoticePresenting: AnyObject {
    /// Shows `notice` (after any other notice showing) and returns once it's answered, timed out or
    /// dismissed. It closes by itself after `SessionLimitNotice.answerTimeout` with `.timedOut`.
    func present(_ notice: SessionLimitNotice) async -> SessionLimitAnswer
    /// Ends the notice showing or waiting to show; its `present` returns `.dismissed`.
    func dismiss()
}

/// The time limit of the current session and its notice (session-clock.md §3.2–§3.4, §5.2, §5.3).
///
/// - Only the user's click in the app's own menu or sheet sets a limit (`setLimit(minutes:token:by:)`
///   refuses every `TransitionTrigger` but `.userAction`); a limit belongs to one session and goes
///   with it.
/// - At the limit's end (a one-shot wait on `SuspendingClock`, which stands still while the Mac
///   sleeps), one notice: Finish · 5 More Minutes · Ignore. Only the Finish click finishes, through
///   the same Finish as the menu's. Ignore and no answer in 2 minutes remove the limit; nothing else
///   happens. 5 More Minutes sets a new end, as often as the user clicks it (D3).
/// - While the screen is locked, the displays sleep, another user is active or the Mac goes to
///   sleep, the notice waits and is shown once, marked late, as soon as it can be (D4).
/// - With no notice panel the menu's "Time was up" line says so; it's never swallowed.
///
/// It never finishes, quits, hides or closes anything by itself.
@MainActor
public final class SessionLimitNotifier {
    /// How much the limit's wait may drift.
    public static let waitTolerance: Duration = .seconds(1)

    /// Shows the notices; without one, a reached limit is only recorded in the menu.
    public weak var presenter: SessionLimitNoticePresenting?

    /// Whether the limit's end is being waited for.
    public var isWaiting: Bool { limitWait != nil }
    /// Whether a notice is showing (or waiting for another notice to close).
    public var isPresenting: Bool { presentation != nil }

    private let clock: SessionClock
    private let scheduler: SessionClockScheduling
    private let availability: @MainActor () -> SessionNoticeDeferral?
    private let wallNow: @MainActor () -> Date
    private let groupName: @MainActor (DockGroup.ID) -> String?
    private let finish: @MainActor (DockGroup.ID) -> Void
    private var limitWait: AnyCancellable?
    private var watchedToken: UUID?
    private var presentation: UUID?
    private var isAsleep = false
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "SessionClock")

    /// - Parameters:
    ///   - clock: The session clock whose current session has the limit.
    ///   - scheduler: The limit's wait; tests pass their own.
    ///   - availability: Why a notice can't be shown now (screen locked, displays asleep, another
    ///     user active), `nil` when it can — or when that can't be told: then it's shown.
    ///   - wallNow: The wall clock, for "Time was up at 10:50".
    ///   - groupName: A group's name; `nil` when there's no such active group.
    ///   - finish: The user's Finish of a group, as the menu's Finish does it.
    public init(
        clock: SessionClock,
        scheduler: SessionClockScheduling = SuspendingClockScheduler(),
        availability: @escaping @MainActor () -> SessionNoticeDeferral?,
        wallNow: @escaping @MainActor () -> Date = Date.init,
        groupName: @escaping @MainActor (DockGroup.ID) -> String?,
        finish: @escaping @MainActor (DockGroup.ID) -> Void
    ) {
        self.clock = clock
        self.scheduler = scheduler
        self.availability = availability
        self.wallNow = wallNow
        self.groupName = groupName
        self.finish = finish
        watchedToken = clock.session?.token
    }

    // MARK: Setting a limit

    /// Sets the limit of the session `token` began, counted from its start; `nil` removes it. Only
    /// the user's click (`.userAction`) can: links, the CLI, Siri, Shortcuts, Focus, triggers,
    /// keyboard shortcuts and agents can't (§5.3). Returns whether the limit was set.
    @discardableResult
    public func setLimit(minutes: Int?, token: UUID, by trigger: TransitionTrigger) -> Bool {
        guard trigger == .userAction else {
            logger.notice("A time limit can only be set by the user's click: refused (\(trigger.rawValue, privacy: .public))")
            return false
        }
        guard let session = clock.session, session.token == token else { return false }
        if let minutes, !SessionTimeLimit.isValid(minutes: minutes) {
            return false
        }
        // A notice of the old limit closes; the new limit has its own.
        endPresentation()
        clock.setLimit(minutes.map { .seconds($0 * 60) })
        scheduleLimitWait()
        return true
    }

    // MARK: Events

    /// Start, Finish or a removed group: a session that ended takes its wait and its notice with
    /// it. A new session has no limit.
    public func sessionChanged() {
        let token = clock.session?.token
        guard token != watchedToken else { return }
        watchedToken = token
        limitWait = nil
        endPresentation()
    }

    /// `NSWorkspace.willSleepNotification`: a limit that ends now waits for the wake.
    public func systemWillSleep() {
        isAsleep = true
    }

    /// `NSWorkspace.didWakeNotification`.
    public func systemDidWake() {
        isAsleep = false
        noticeMayShow()
    }

    /// The screen was unlocked, the displays woke, the session became active again, or the Mac
    /// woke: a notice that had to wait is shown now, once, marked late.
    public func noticeMayShow() {
        guard let session = clock.session, case .deferred = session.noticeState else { return }
        guard blocker() == nil else { return }
        present(token: session.token, late: true)
    }

    /// Quitting the app: the wait stops and a notice closes, answering nothing.
    public func stop() {
        limitWait = nil
        endPresentation()
    }

    // MARK: The limit's end

    private func scheduleLimitWait() {
        limitWait = nil
        guard let session = clock.session, session.noticeState == .none, let remaining = clock.remaining() else { return }
        let token = session.token
        limitWait = scheduler.schedule(after: max(remaining, .zero), tolerance: Self.waitTolerance) { [weak self] in
            self?.limitWait = nil
            self?.limitReached(token: token)
        }
    }

    private func limitReached(token: UUID) {
        guard let session = clock.session, session.token == token, session.noticeState == .none,
              let remaining = clock.remaining() else { return }
        guard remaining <= .zero else {
            scheduleLimitWait()
            return
        }
        let seconds = TimeInterval(remaining.components.seconds) + TimeInterval(remaining.components.attoseconds) / 1e18
        var timeUp = SessionTimeUp(at: wallNow().addingTimeInterval(seconds))
        if let reason = blocker() {
            timeUp.deferral = reason
            clock.updateNotice(token: token) {
                $0.timeUp = timeUp
                $0.noticeState = .deferred(reason)
            }
            logger.notice("Time limit reached; the notice waits: \(String(describing: reason), privacy: .public)")
            return
        }
        clock.updateNotice(token: token) {
            $0.timeUp = timeUp
            $0.noticeState = .due
        }
        present(token: token, late: false)
    }

    private func blocker() -> SessionNoticeDeferral? {
        isAsleep ? .displaysAsleep : availability()
    }

    private func present(token: UUID, late: Bool) {
        guard let session = clock.session, session.token == token, let timeUp = session.timeUp else { return }
        guard let presenter, let name = groupName(session.groupID) else {
            logger.error("Time limit reached and no notice can be shown: recorded in the menu only")
            clock.updateNotice(token: token) {
                $0.timeUp?.couldNotShow = true
                $0.noticeState = .answered
            }
            return
        }
        endPresentation()
        let id = UUID()
        presentation = id
        clock.updateNotice(token: token) { $0.noticeState = .shown }
        let notice = SessionLimitNotice(
            token: token,
            groupID: session.groupID,
            groupName: name,
            timeUpAt: timeUp.at,
            lateReason: late ? timeUp.deferral : nil
        )
        logger.notice("Time limit notice shown\(late ? " (late)" : "", privacy: .public)")
        Task { @MainActor [weak self] in
            // The session may have ended (or a new limit been chosen) before this turn.
            guard let self, self.presentation == id else { return }
            let answer = await presenter.present(notice)
            self.answered(answer, to: notice, presentation: id)
        }
    }

    private func answered(_ answer: SessionLimitAnswer, to notice: SessionLimitNotice, presentation id: UUID) {
        // A notice the app closed, or one a newer notice took the place of.
        guard presentation == id else { return }
        presentation = nil
        guard let session = clock.session, session.token == notice.token else { return }
        logger.notice("Time limit notice answered: \(String(describing: answer), privacy: .public)")
        switch answer {
        case .finish:
            clock.updateNotice(token: notice.token) { $0.noticeState = .answered }
            // Only if the group is still current in that same session; then the user's Finish.
            guard session.groupID == notice.groupID else { return }
            finish(notice.groupID)
        case .moreTime:
            clock.extendLimit(by: SessionTimeLimit.moreTime, token: notice.token)
            scheduleLimitWait()
        case .ignore, .timedOut:
            clock.updateNotice(token: notice.token) {
                $0.limit = nil
                $0.limitEnd = nil
                $0.noticeState = .answered
                if answer == .timedOut {
                    $0.timeUp?.wasMissed = true
                }
            }
        case .dismissed:
            clock.updateNotice(token: notice.token) { $0.noticeState = .answered }
        }
    }

    /// Closes the notice showing (or waiting to show) without an answer.
    private func endPresentation() {
        guard presentation != nil else { return }
        presentation = nil
        presenter?.dismiss()
    }
}
