import Foundation
import OSLog

/// Why a limit's notice couldn't be shown when it was due (session-clock.md §5.2).
public enum SessionNoticeDeferral: Hashable, Sendable {
    case screenLocked
    case displaysAsleep
    case sessionInactive
}

/// Where a session's time-limit notice stands (session-clock.md §3.3).
public enum SessionNoticeState: Hashable, Sendable {
    /// No limit, or the limit isn't reached yet.
    case none
    case due
    case shown
    case deferred(SessionNoticeDeferral)
    case answered
}

/// When a session's limit was reached and what became of its notice; the menu's "Time was up at
/// 10:50" line, kept until the session ends or a new limit is chosen (session-clock.md §3.3, §5.2).
public struct SessionTimeUp: Hashable, Sendable {
    /// The wall time the limit was reached.
    public let at: Date
    /// Why the notice waited (it's then shown once later, marked late).
    public internal(set) var deferral: SessionNoticeDeferral?
    /// The notice closed after `SessionLimitNotice.answerTimeout` without an answer.
    public internal(set) var wasMissed = false
    /// No notice could be shown at all.
    public internal(set) var couldNotShow = false

    public init(at: Date, deferral: SessionNoticeDeferral? = nil) {
        self.at = at
        self.deferral = deferral
    }
}

/// One clock session: a group's Start until its Finish, another Start, its removal or quitting the
/// app (session-clock.md §2.1). Memory only.
public struct ClockSession: Hashable, Sendable {
    /// `ContextSession.sessionToken` of the Start that began it; a stale notice or click compares it.
    public let token: UUID
    public let groupID: DockGroup.ID
    /// Elapsed time and the limit are measured from here, on `SuspendingClock`: it doesn't advance
    /// while the Mac sleeps, and wall clock or time zone changes don't move it.
    public let startedAwake: SuspendingClock.Instant
    /// Only for day attribution and a "started at" text.
    public let startedWall: Date
    /// `nil`: no time limit.
    public internal(set) var limit: Duration?
    /// `startedAwake + limit`.
    public internal(set) var limitEnd: SuspendingClock.Instant?
    public internal(set) var noticeState: SessionNoticeState
    /// Set once the limit is reached; `nil` before, and after a new limit or 5 More Minutes.
    public internal(set) var timeUp: SessionTimeUp?

    public init(token: UUID, groupID: DockGroup.ID, startedAwake: SuspendingClock.Instant, startedWall: Date) {
        self.token = token
        self.groupID = groupID
        self.startedAwake = startedAwake
        self.startedWall = startedWall
        limit = nil
        limitEnd = nil
        noticeState = .none
    }
}

/// The session clock's core (design session-clock.md §2): the current group's clock session, its
/// elapsed awake time and, only while time per group is on (`PopupPreferences.keepsSessionTimes`),
/// the counting of that time into `session-times.json`.
///
/// Time is counted in segments. A segment closes — and, while a session lasts, the next one opens —
/// at the session's end, at sleep (the next opens at wake), at the local day change, at a system
/// clock or time zone change and at the checkpoint (`checkpointInterval`); the app reports those
/// events. A closed segment adds its awake seconds only when the wall clock agrees with them
/// (§2.3); otherwise it adds nothing and marks the day's entry unknown. Time is never estimated,
/// moved to another day or made negative.
///
/// While time per group is off nothing is counted and the file is neither read nor written.
///
/// It publishes changes of the recorded times, so the group window's totals follow them.
@MainActor
public final class SessionClock: ObservableObject {
    /// A crash loses at most this much of the open segment (D10).
    public static let checkpointInterval: Duration = .seconds(15 * 60)
    /// How far wall and awake time of a segment may differ and still be counted (D10).
    public static let wallTolerance: TimeInterval = 60

    public enum TimesStatus: Hashable, Sendable {
        /// Not read yet (time per group has been off since launch).
        case notLoaded
        case loaded
        /// Written by a newer version: neither used nor overwritten; nothing is counted.
        case newerVersion(Int)
        /// Unreadable and couldn't be moved aside: not overwritten; nothing is counted.
        case unusable
    }

    /// How a closed segment was handled; for tests and the log.
    public enum SegmentOutcome: Hashable, Sendable {
        case counted(seconds: Int)
        /// Split at local midnight between two days.
        case split(before: Int, after: Int)
        case unknown
        /// Time per group was off or its file can't be used: nothing recorded.
        case notRecorded
    }

    /// The current clock session; `nil` when no group is current or the current one has no session
    /// (it was shown again by Finish).
    public private(set) var session: ClockSession?
    /// The time per group as last loaded or recorded.
    @Published public private(set) var times = SessionTimes()
    @Published public private(set) var timesStatus: TimesStatus = .notLoaded
    /// The last closed segment's outcome.
    public private(set) var lastOutcome: SegmentOutcome?

    /// Whether a segment is open (time per group on, a session, the Mac awake).
    public var isCounting: Bool { openSegment != nil }

    private struct Segment {
        let awakeStart: SuspendingClock.Instant
        let wallStart: Date
        let dayKey: String
        let timeZone: TimeZone
        /// The Mac woke while the segment was open, without a sleep notice before.
        var spansWake = false
        /// The system clock was changed while the segment was open.
        var sawClockChange = false
    }

    private var openSegment: Segment?
    private var isAsleep = false
    private let persistence: SessionTimesPersisting?
    private let isRecordingEnabled: @MainActor () -> Bool
    private let existingGroups: @MainActor () -> Set<DockGroup.ID>?
    private let awakeNow: @MainActor () -> SuspendingClock.Instant
    private let wallNow: @MainActor () -> Date
    private let calendar: @MainActor () -> Calendar
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "SessionClock")

    /// - Parameters:
    ///   - persistence: Where time per group is kept; without one nothing is loaded or saved.
    ///   - isRecordingEnabled: Whether time per group is on (`keepsSessionTimes`); asked at every
    ///     segment.
    ///   - existingGroups: The active and archived groups' IDs; others are removed from the totals
    ///     before a save. `nil` keeps every group.
    ///   - awakeNow: The awake clock; tests pass their own.
    ///   - wallNow: The wall clock; tests pass their own.
    ///   - calendar: The local calendar with the current time zone, asked at every segment.
    public init(
        persistence: SessionTimesPersisting?,
        isRecordingEnabled: @escaping @MainActor () -> Bool,
        existingGroups: @escaping @MainActor () -> Set<DockGroup.ID>? = { nil },
        awakeNow: @escaping @MainActor () -> SuspendingClock.Instant = { SuspendingClock().now },
        wallNow: @escaping @MainActor () -> Date = Date.init,
        calendar: @escaping @MainActor () -> Calendar = { Calendar.current }
    ) {
        self.persistence = persistence
        self.isRecordingEnabled = isRecordingEnabled
        self.existingGroups = existingGroups
        self.awakeNow = awakeNow
        self.wallNow = wallNow
        self.calendar = calendar
        // Pruned at launch, but only while on: while off the file is never written.
        if isRecordingEnabled() {
            ensureLoaded()
        }
    }

    // MARK: Sessions

    /// The current session's awake time since its Start; `nil` without a session.
    public func elapsed() -> Duration? {
        guard let session else { return nil }
        let elapsed = session.startedAwake.duration(to: awakeNow())
        return max(elapsed, .zero)
    }

    /// Follows `context`: a new `sessionToken` begins a session for its current group (ending the
    /// previous one), no token ends it, the same token changes nothing.
    public func sync(with context: ContextSession) {
        guard context.sessionToken != session?.token else { return }
        if let token = context.sessionToken, let current = context.current {
            begin(current, token: token)
        } else {
            end()
        }
    }

    /// A Start of `groupID`: the running session (if any) ends and its time is recorded; a new one
    /// begins with no limit.
    public func begin(_ groupID: DockGroup.ID, token: UUID) {
        end()
        session = ClockSession(token: token, groupID: groupID, startedAwake: awakeNow(), startedWall: wallNow())
        openSegmentIfRecording()
    }

    /// Finish, the group's removal, another Start or quitting: the session ends and its time is
    /// recorded.
    public func end() {
        closeSegment()
        session = nil
    }

    /// Sets the current session's limit, counted from its start; `nil` removes it. A new limit
    /// has no notice yet.
    public func setLimit(_ limit: Duration?) {
        guard var session else { return }
        if let limit, limit > .zero {
            session.limit = limit
            session.limitEnd = session.startedAwake.advanced(by: limit)
        } else {
            session.limit = nil
            session.limitEnd = nil
        }
        session.noticeState = .none
        session.timeUp = nil
        self.session = session
    }

    /// The awake time left until the current session's limit; negative once it's passed, `nil`
    /// without a limit.
    public func remaining() -> Duration? {
        guard let session, let end = session.limitEnd else { return nil }
        return awakeNow().duration(to: end)
    }

    /// 5 More Minutes: the limit ends `extra` of awake time from now, with a notice of its own.
    func extendLimit(by extra: Duration, token: UUID) {
        guard var session, session.token == token else { return }
        let end = awakeNow().advanced(by: extra)
        session.limitEnd = end
        session.limit = session.startedAwake.duration(to: end)
        session.noticeState = .none
        session.timeUp = nil
        self.session = session
    }

    /// Changes the notice part of the session `token` began, if it's still the current one.
    func updateNotice(token: UUID, _ change: (inout ClockSession) -> Void) {
        guard var session, session.token == token else { return }
        change(&session)
        self.session = session
    }

    // MARK: Events that close a segment

    /// `NSWorkspace.willSleepNotification`: the segment closes; the next opens at wake.
    public func systemWillSleep() {
        closeSegment()
        isAsleep = true
    }

    /// `NSWorkspace.didWakeNotification`. A segment still open (no sleep notice came) spans the
    /// sleep: it's counted only when it stays within one day.
    public func systemDidWake() {
        openSegment?.spansWake = true
        closeSegment()
        isAsleep = false
        openSegmentIfRecording()
    }

    /// `NSCalendarDayChanged`.
    public func calendarDayChanged() {
        closeSegment()
        openSegmentIfRecording()
    }

    /// `NSSystemClockDidChange`: the open segment's time can't be known.
    public func systemClockChanged() {
        openSegment?.sawClockChange = true
        closeSegment()
        openSegmentIfRecording()
    }

    /// `NSSystemTimeZoneDidChange`: each segment uses one time zone.
    public func timeZoneChanged() {
        closeSegment()
        openSegmentIfRecording()
    }

    /// Every `checkpointInterval` while counting.
    public func checkpoint() {
        closeSegment()
        openSegmentIfRecording()
    }

    // MARK: Settings

    /// Call after `keepsSessionTimes` changed. Off: the open segment is dropped, not saved; the
    /// file stays. On: the file is read (so its totals can show) and counting starts now.
    public func recordingSettingChanged() {
        // The group window's totals show only while on.
        objectWillChange.send()
        if isRecordingEnabled() {
            ensureLoaded()
            if openSegment == nil {
                openSegmentIfRecording()
            }
        } else {
            openSegment = nil
        }
    }

    /// Clear History (Settings → Most Used) and Clear Time History (Settings → Switching): deletes
    /// the file and drops the open segment; counting (while on) starts over now. Nothing else —
    /// the Most Used history isn't this type's.
    public func clearTimes() {
        openSegment = nil
        times = SessionTimes()
        if let persistence {
            do {
                try persistence.deleteTimes()
            } catch {
                logger.error("Deleting the session times failed: \(String(describing: error), privacy: .public)")
            }
        }
        timesStatus = .notLoaded
        if isRecordingEnabled() {
            ensureLoaded()
        }
        openSegmentIfRecording()
    }

    // MARK: Totals

    /// The times the group window's totals are made from: `nil` while time per group is off or its
    /// file can't be used (a newer version). Never reads the file: it was read when time per group
    /// was turned on, or at launch while on. The open segment's time is included while wall and
    /// awake time agree and it's still the same day, so the totals don't lag up to a checkpoint;
    /// what's saved follows the rules of `closeSegment` as always.
    public func displayedTimes() -> SessionTimes? {
        guard isRecordingEnabled(), timesStatus == .loaded else { return nil }
        var shown = times
        if let segment = openSegment, let session {
            let awake = max(Self.seconds(segment.awakeStart.duration(to: awakeNow())), 0)
            let wallEnd = wallNow()
            let wall = wallEnd.timeIntervalSince(segment.wallStart)
            var calendar = calendar()
            calendar.timeZone = segment.timeZone
            if !segment.sawClockChange, !segment.spansWake,
               abs(wall - awake) <= Self.wallTolerance,
               SessionTimes.day(of: wallEnd, calendar: calendar) == segment.dayKey {
                shown.add(Int(awake.rounded(.down)), to: session.groupID, on: segment.dayKey)
            }
        }
        return shown
    }

    // MARK: Segments

    private func openSegmentIfRecording() {
        guard session != nil, !isAsleep, isRecordingEnabled(), ensureLoaded() else { return }
        let calendar = calendar()
        let wall = wallNow()
        openSegment = Segment(
            awakeStart: awakeNow(),
            wallStart: wall,
            dayKey: SessionTimes.day(of: wall, calendar: calendar),
            timeZone: calendar.timeZone
        )
    }

    private func closeSegment() {
        guard let segment = openSegment else { return }
        openSegment = nil
        guard let session, isRecordingEnabled(), ensureLoaded() else {
            lastOutcome = .notRecorded
            return
        }
        let outcome = record(segment, of: session.groupID)
        lastOutcome = outcome
        switch outcome {
        case .counted(let seconds):
            logger.debug("Closed segment: counted \(seconds, privacy: .public) s")
        case .split(let before, let after):
            logger.debug("Closed segment: counted \(before + after, privacy: .public) s over two days")
        case .unknown:
            logger.notice("Segment unknown: wall and awake time disagree or the clock changed")
        case .notRecorded:
            break
        }
        save()
    }

    /// Applies §2.3's rules to a closed segment and adds its seconds or marks the days unknown.
    private func record(_ segment: Segment, of group: DockGroup.ID) -> SegmentOutcome {
        let awakeEnd = awakeNow()
        let wallEnd = wallNow()
        let awake = max(Self.seconds(segment.awakeStart.duration(to: awakeEnd)), 0)
        let wall = wallEnd.timeIntervalSince(segment.wallStart)
        var calendar = calendar()
        calendar.timeZone = segment.timeZone
        let endDay = SessionTimes.day(of: wallEnd, calendar: calendar)

        let agrees = !segment.sawClockChange
            && wall >= awake - Self.wallTolerance
            && (wall <= awake + Self.wallTolerance || segment.spansWake)
        if agrees, endDay == segment.dayKey {
            let seconds = Int(awake.rounded(.down))
            return times.add(seconds, to: group, on: segment.dayKey) ? .counted(seconds: seconds) : .unknown
        }
        // The day change arrives just after midnight, and a checkpoint can fall after it: when wall
        // and awake time agree (no sleep inside), the time on each side of midnight is known.
        let midnight = calendar.startOfDay(for: wallEnd)
        if agrees, !segment.spansWake,
           let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: segment.wallStart)),
           nextDay == midnight, segment.wallStart < midnight {
            let before = Int(min(max(midnight.timeIntervalSince(segment.wallStart), 0), awake).rounded(.down))
            let after = max(Int(awake.rounded(.down)) - before, 0)
            let addedBefore = times.add(before, to: group, on: segment.dayKey)
            let addedAfter = times.add(after, to: group, on: endDay)
            return addedBefore && addedAfter ? .split(before: before, after: after) : .unknown
        }
        times.markUnknown(group, on: endDay)
        if endDay != segment.dayKey {
            times.markUnknown(group, on: segment.dayKey)
        }
        return .unknown
    }

    /// Loads the file once; `true` when time can be recorded (not a newer version).
    @discardableResult
    private func ensureLoaded() -> Bool {
        switch timesStatus {
        case .loaded: return true
        case .newerVersion, .unusable: return false
        case .notLoaded: break
        }
        guard let persistence else {
            timesStatus = .loaded
            return true
        }
        do {
            times = try persistence.loadTimes()
            timesStatus = .loaded
        } catch SessionTimesPersistenceError.unsupportedFormatVersion(let version) {
            logger.error("The session times were saved by a newer version (format \(version, privacy: .public)); recording is off")
            times = SessionTimes()
            timesStatus = .newerVersion(version)
            return false
        } catch {
            logger.error("Loading the session times failed: \(String(describing: error), privacy: .public)")
            do {
                if let backupURL = try persistence.preserveUnreadableTimes() {
                    logger.notice("Kept the unreadable session times at \(backupURL.path, privacy: .private)")
                }
            } catch {
                logger.error("Preserving the unreadable session times failed: \(String(describing: error), privacy: .public)")
                // Never overwrite a file that couldn't be moved aside.
                times = SessionTimes()
                timesStatus = .unusable
                return false
            }
            times = SessionTimes()
            timesStatus = .loaded
        }
        if times.prune(today: wallNow(), calendar: calendar(), keeping: existingGroups()) {
            save()
        }
        return true
    }

    /// Prunes and writes the times.
    private func save() {
        guard timesStatus == .loaded, let persistence else { return }
        times.prune(today: wallNow(), calendar: calendar(), keeping: existingGroups())
        do {
            try persistence.saveTimes(times)
        } catch {
            logger.error("Saving the session times failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
