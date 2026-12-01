import Foundation

/// Time per group (session clock, surface c): the counted awake Start→Finish time of each group per
/// local calendar day, kept in `session-times.json` for at most 90 days (design session-clock.md
/// §2.2). Groups are keyed by their ID, never by name.
///
/// Every value is checked when it's read and before it's written: day keys must be `yyyy-MM-dd`,
/// group keys UUIDs, seconds whole numbers in `0 … maximumSeconds`, and a day's sum over all groups
/// at most `maximumSeconds` too. A value that breaks a rule is dropped, never clamped; unknown fields
/// are ignored and not written back.
public struct SessionTimes: Hashable, Sendable {
    public static let currentFormatVersion = 1
    /// How many local calendar days are kept (D5).
    public static let retentionDays = 90
    /// The most seconds a group — and all groups together — can have on one day: 25 hours, the
    /// longest DST day (D10).
    public static let maximumSeconds = 90_000

    /// One group's time on one day.
    public struct Entry: Hashable, Sendable {
        /// Counted seconds, `0 … maximumSeconds`.
        public var seconds: Int
        /// Some of the group's time that day couldn't be attributed safely and was left out.
        public var isUnknown: Bool

        public init(seconds: Int = 0, isUnknown: Bool = false) {
            self.seconds = seconds
            self.isUnknown = isUnknown
        }
    }

    /// Day (`yyyy-MM-dd`, local calendar) → group → time.
    public private(set) var days: [String: [DockGroup.ID: Entry]]

    public init(days: [String: [DockGroup.ID: Entry]] = [:]) {
        self.days = Self.sanitized(days)
    }

    public var isEmpty: Bool { days.isEmpty }

    /// How many days have an entry; for Diagnostics, which reports counts only.
    public var dayCount: Int { days.count }

    /// How many different groups have an entry on any day; for Diagnostics.
    public var groupCount: Int { Set(days.values.flatMap(\.keys)).count }

    /// Adds `seconds` to `group` on `day`. When that would break a day's limit (the group's or the
    /// day's sum), nothing is added and the entry is marked unknown instead (fail closed).
    /// - Returns: Whether the seconds were added.
    @discardableResult
    public mutating func add(_ seconds: Int, to group: DockGroup.ID, on day: String) -> Bool {
        guard Self.validDay(day) != nil, seconds >= 0 else { return false }
        guard seconds > 0 else { return true }
        var entries = days[day] ?? [:]
        var entry = entries[group] ?? Entry()
        let daySum = entries.values.reduce(0) { $0 + $1.seconds }
        if entry.seconds + seconds > Self.maximumSeconds || daySum + seconds > Self.maximumSeconds {
            entry.isUnknown = true
            entries[group] = entry
            days[day] = entries
            return false
        }
        entry.seconds += seconds
        entries[group] = entry
        days[day] = entries
        return true
    }

    /// Marks `group`'s time on `day` as partly unknown.
    public mutating func markUnknown(_ group: DockGroup.ID, on day: String) {
        guard Self.validDay(day) != nil else { return }
        var entries = days[day] ?? [:]
        var entry = entries[group] ?? Entry()
        entry.isUnknown = true
        entries[group] = entry
        days[day] = entries
    }

    /// Removes days before the retention window (the last `retentionDays` local days, `today`
    /// included) and days more than one day after `today`, keeps at most `retentionDays` days (the
    /// latest), and — when `existingGroups` is given — removes groups that aren't in it.
    /// - Returns: Whether anything was removed.
    @discardableResult
    public mutating func prune(today: Date, calendar: Calendar, keeping existingGroups: Set<DockGroup.ID>? = nil) -> Bool {
        let before = days
        let todayStart = calendar.startOfDay(for: today)
        if let first = calendar.date(byAdding: .day, value: -(Self.retentionDays - 1), to: todayStart),
           let last = calendar.date(byAdding: .day, value: 1, to: todayStart) {
            let firstKey = Self.day(of: first, calendar: calendar)
            let lastKey = Self.day(of: last, calendar: calendar)
            days = days.filter { $0.key >= firstKey && $0.key <= lastKey }
        }
        if days.count > Self.retentionDays {
            let kept = Set(days.keys.sorted(by: >).prefix(Self.retentionDays))
            days = days.filter { kept.contains($0.key) }
        }
        if let existingGroups {
            days = days.compactMapValues { entries in
                let kept = entries.filter { existingGroups.contains($0.key) }
                return kept.isEmpty ? nil : kept
            }
        }
        return days != before
    }

    /// `yyyy-MM-dd` of `date` in `calendar` (the format of `SuggestionState.lastActiveDay`).
    public static func day(of date: Date, calendar: Calendar) -> String {
        SuggestionState.day(of: date, calendar: calendar)
    }

    /// `value` when it's a real `yyyy-MM-dd` date (in the Gregorian calendar), `nil` otherwise.
    static func validDay(_ value: String) -> String? {
        guard SuggestionState.validDay(value) != nil else { return nil }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: calendar) else { return nil }
        return value
    }

    /// Only valid days and in-range entries; a day whose sum is over the limit goes as a whole.
    private static func sanitized(_ days: [String: [DockGroup.ID: Entry]]) -> [String: [DockGroup.ID: Entry]] {
        days.reduce(into: [:]) { result, element in
            guard validDay(element.key) != nil else { return }
            let entries = element.value.filter { (0...maximumSeconds).contains($0.value.seconds) }
            guard !entries.isEmpty, entries.values.reduce(0, { $0 + $1.seconds }) <= maximumSeconds else { return }
            result[element.key] = entries
        }
    }
}

// MARK: - Codable

extension SessionTimes: Codable {
    private enum CodingKeys: String, CodingKey {
        case formatVersion, days
    }

    /// Lenient: a missing or malformed `days` is empty, and each bad day, group or entry is dropped
    /// on its own (security rule 5).
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = container.decodeLeniently([String: LenientDay].self, forKey: .days) ?? [:]
        var days: [String: [DockGroup.ID: Entry]] = [:]
        for (day, groups) in raw {
            var entries: [DockGroup.ID: Entry] = [:]
            for (key, value) in groups.entries {
                guard let id = UUID(uuidString: key), let entry = value.entry else { continue }
                entries[id] = entry
            }
            days[day] = entries
        }
        self.init(days: days)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.currentFormatVersion, forKey: .formatVersion)
        let encoded = days.mapValues { entries in
            Dictionary(uniqueKeysWithValues: entries.map { ($0.key.uuidString, StoredEntry(seconds: $0.value.seconds, unknown: $0.value.isUnknown ? true : nil)) })
        }
        try container.encode(encoded, forKey: .days)
    }

    private struct StoredEntry: Encodable {
        var seconds: Int
        var unknown: Bool?
    }

    /// A day as read: empty when it isn't an object.
    private struct LenientDay: Decodable {
        var entries: [String: LenientEntry]

        init(from decoder: Decoder) throws {
            entries = (try? [String: LenientEntry](from: decoder)) ?? [:]
        }
    }

    /// An entry as read: `nil` when `seconds` is missing, not a whole number or out of range.
    private struct LenientEntry: Decodable {
        var entry: Entry?

        private enum CodingKeys: String, CodingKey { case seconds, unknown }

        init(from decoder: Decoder) throws {
            guard let container = try? decoder.container(keyedBy: CodingKeys.self),
                  let seconds = container.decodeLeniently(Int.self, forKey: .seconds),
                  (0...SessionTimes.maximumSeconds).contains(seconds)
            else {
                entry = nil
                return
            }
            entry = Entry(seconds: seconds, isUnknown: container.decodeLeniently(Bool.self, forKey: .unknown) == true)
        }
    }
}
