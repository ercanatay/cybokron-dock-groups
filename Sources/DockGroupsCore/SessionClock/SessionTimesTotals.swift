import Foundation

/// A group's counted time over some days, as the group window shows it (design session-clock.md
/// §2.2, §5.1): the known seconds and whether some time on one of those days couldn't be counted.
public struct SessionTimesTotal: Hashable, Sendable {
    /// The counted seconds; never an estimate.
    public var seconds: Int
    /// Some time on one of the days was left out (`SessionTimes.Entry.isUnknown`).
    public var isUnknown: Bool
    /// Whether any of the days has an entry for the group; without one the total reads "—".
    public var hasData: Bool

    public init(seconds: Int = 0, isUnknown: Bool = false, hasData: Bool = false) {
        self.seconds = seconds
        self.isUnknown = isUnknown
        self.hasData = hasData
    }

    /// No time per group, no group, or no entry on those days.
    public static let none = SessionTimesTotal()

    /// What a total shows when there is none.
    public static let noDataText = "—"
    /// Appended to a total with time that couldn't be counted.
    public static let unknownMarker = "*"

    /// "1h 5m", "0m*" (some time unknown) or "—" (no entry): whole minutes in the locale's
    /// abbreviated hours and minutes, by Foundation, never seconds.
    public func text(locale: Locale) -> String {
        guard hasData else { return Self.noDataText }
        let time = MenuBarClockLabel.elapsedText(.seconds(max(seconds, 0)), locale: locale)
        return isUnknown ? time + Self.unknownMarker : time
    }

    mutating func add(_ entry: SessionTimes.Entry) {
        seconds += entry.seconds
        isUnknown = isUnknown || entry.isUnknown
        hasData = true
    }
}

/// A group's Today and This Week totals from `SessionTimes` (the group window's time per group).
/// Days are local calendar days, keyed as `SessionTimes` keys them; the week starts on the
/// calendar's first weekday (the user's locale) and runs up to today — days after today are never
/// added, even when the file has one (a clock moved back).
public struct SessionTimesTotals: Hashable, Sendable {
    public var today: SessionTimesTotal
    public var thisWeek: SessionTimesTotal

    public init(today: SessionTimesTotal = .none, thisWeek: SessionTimesTotal = .none) {
        self.today = today
        self.thisWeek = thisWeek
    }

    /// The totals of `group` on `now`'s day and in its week. `times` is `nil` while time per group
    /// is off (or its file can't be used): both totals are then empty.
    public static func make(_ times: SessionTimes?, group: DockGroup.ID?, now: Date, calendar: Calendar) -> SessionTimesTotals {
        guard let times, let group else { return SessionTimesTotals() }
        var totals = SessionTimesTotals()
        for day in weekDays(upTo: now, calendar: calendar) {
            guard let entry = times.days[day]?[group] else { continue }
            totals.thisWeek.add(entry)
            if day == SessionTimes.day(of: now, calendar: calendar) {
                totals.today.add(entry)
            }
        }
        return totals
    }

    /// The day keys from the start of `now`'s week (the calendar's first weekday) to `now`'s day,
    /// oldest first. Days are counted by calendar day, so a 23- or 25-hour DST day is one day.
    static func weekDays(upTo now: Date, calendar: Calendar) -> [String] {
        let today = calendar.startOfDay(for: now)
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        var days: [String] = []
        // A week has at most seven days; the bound also guards against a calendar that never
        // reaches today.
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  calendar.startOfDay(for: day) <= today
            else { break }
            days.append(SessionTimes.day(of: day, calendar: calendar))
        }
        let todayKey = SessionTimes.day(of: now, calendar: calendar)
        if !days.contains(todayKey) {
            days.append(todayKey)
        }
        return days
    }
}

/// What turning time per group on or off asks for (session-clock.md §4): the first time it's
/// turned on, a one-time explanation comes first (Turn On / Cancel; Cancel leaves it off); after
/// the user has once turned it on with it, it turns on right away. Turning it off never asks.
public enum SessionTimesToggle: Hashable, Sendable {
    /// Set `keepsSessionTimes` to this value now.
    case apply(Bool)
    /// Show the explanation; only its Turn On calls `PopupPreferences.turnOnSessionTimes()`.
    case explainFirst

    public static func request(turningOn isOn: Bool, preferences: PopupPreferences) -> SessionTimesToggle {
        guard isOn else { return .apply(false) }
        return preferences.hasExplainedSessionTimes ? .apply(true) : .explainFirst
    }
}

extension PopupPreferences {
    /// The explanation's Turn On: time per group is on, and the explanation isn't shown again.
    public mutating func turnOnSessionTimes() {
        keepsSessionTimes = true
        hasExplainedSessionTimes = true
    }
}
