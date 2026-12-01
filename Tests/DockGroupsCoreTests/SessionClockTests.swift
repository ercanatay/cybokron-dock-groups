import Foundation
import os
import Testing
@testable import DockGroupsCore

/// Fake clocks for the session clock: awake time and wall time move independently, as they do
/// across sleep and clock changes.
@MainActor
private final class Clocks {
    let base = SuspendingClock().now
    var awake: Duration = .zero
    var wall: Date
    var calendar: Calendar

    init(wall: Date, timeZone: String = "UTC") {
        self.wall = wall
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
        self.calendar = calendar
    }

    /// Both clocks advance together (the Mac is awake and the clock is right).
    func advance(_ seconds: TimeInterval) {
        awake += .milliseconds(Int64(seconds * 1000))
        wall = wall.addingTimeInterval(seconds)
    }
}

/// Counts saves and deletes; stores in memory.
private final class MemoryTimesPersistence: SessionTimesPersisting {
    struct State {
        var times: SessionTimes?
        var saves = 0
        var deletes = 0
        var loads = 0
    }

    let state = OSAllocatedUnfairLock(initialState: State())

    init(_ times: SessionTimes? = nil) {
        state.withLock { $0.times = times }
    }

    var saves: Int { state.withLock { $0.saves } }
    var loads: Int { state.withLock { $0.loads } }
    var times: SessionTimes? { state.withLock { $0.times } }

    func loadTimes() throws -> SessionTimes {
        state.withLock {
            $0.loads += 1
            return $0.times ?? SessionTimes()
        }
    }

    func saveTimes(_ times: SessionTimes) throws {
        state.withLock {
            $0.saves += 1
            $0.times = times
        }
    }

    func deleteTimes() throws {
        state.withLock {
            $0.deletes += 1
            $0.times = nil
        }
    }

    func preserveUnreadableTimes() throws -> URL? { nil }
}

@MainActor
private final class Switch {
    var isOn: Bool
    init(_ isOn: Bool) { self.isOn = isOn }
}

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)) ?? .distantPast
}

private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}

@Suite("Session clock: sessions and counting")
@MainActor
struct SessionClockTests {
    private let work = UUID()
    private let design = UUID()

    private func makeClock(
        _ clocks: Clocks,
        persistence: SessionTimesPersisting? = MemoryTimesPersistence(),
        recording: Switch? = nil,
        groups: Set<DockGroup.ID>? = nil
    ) -> SessionClock {
        let recording = recording ?? Switch(true)
        return SessionClock(
            persistence: persistence,
            isRecordingEnabled: { recording.isOn },
            existingGroups: { groups },
            awakeNow: { clocks.base.advanced(by: clocks.awake) },
            wallNow: { clocks.wall },
            calendar: { clocks.calendar }
        )
    }

    private func seconds(_ clock: SessionClock, _ group: DockGroup.ID, on day: String) -> Int? {
        clock.times.days[day]?[group]?.seconds
    }

    private func isUnknown(_ clock: SessionClock, _ group: DockGroup.ID, on day: String) -> Bool {
        clock.times.days[day]?[group]?.isUnknown == true
    }

    // MARK: Elapsed

    @Test func elapsedRunsFromStartToFinish() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        #expect(clock.elapsed() == nil)

        let token = UUID()
        clock.begin(work, token: token)
        clocks.advance(600)
        #expect(clock.elapsed() == .seconds(600))
        #expect(clock.session?.token == token)
        #expect(clock.session?.groupID == work)
        #expect(clock.session?.startedWall == date(2026, 12, 1, 9, in: utc))

        clock.end()
        #expect(clock.session == nil)
        #expect(clock.elapsed() == nil)
        #expect(seconds(clock, work, on: "2026-12-01") == 600)
    }

    @Test func elapsedIgnoresTheWallClockAndSleep() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(300)
        clocks.wall = clocks.wall.addingTimeInterval(-7200) // clock moved back two hours
        #expect(clock.elapsed() == .seconds(300))
        clocks.wall = clocks.wall.addingTimeInterval(36_000) // ten hours asleep: awake time stands still
        #expect(clock.elapsed() == .seconds(300))
    }

    @Test func followsTheContextSessionToken() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        let context = ContextSession()
        clock.sync(with: context)
        #expect(clock.session == nil)

        context.didStart(design, at: clocks.wall, by: .userAction)
        clock.sync(with: context)
        let first = clock.session
        #expect(first?.groupID == design && first?.token == context.sessionToken)

        // Nothing changed (a repeated Start within 3 s doesn't reach didStart): same session.
        clocks.advance(60)
        clock.sync(with: context)
        #expect(clock.session == first)

        // Starting the same group later is a new session; the old one's time is recorded.
        clocks.advance(60)
        context.didStart(design, at: clocks.wall, by: .link)
        clock.sync(with: context)
        #expect(clock.session?.token != first?.token)
        #expect(clock.elapsed() == .zero)
        #expect(seconds(clock, design, on: "2026-12-01") == 120)

        // Another group's Start ends it too.
        context.didStart(work, at: clocks.wall, by: .focus)
        clock.sync(with: context)
        #expect(clock.session?.groupID == work)

        // Finish shows Design again: it's current but has no session; nothing is counted for it.
        clocks.advance(30)
        context.didFinish(work, showing: design)
        #expect(context.current == design && context.sessionToken == nil)
        clock.sync(with: context)
        #expect(clock.session == nil)
        clocks.advance(600)
        clock.sync(with: context)
        #expect(seconds(clock, design, on: "2026-12-01") == 120)
        #expect(seconds(clock, work, on: "2026-12-01") == 30, "Work's 30 s after the sync that began it")
    }

    @Test func pruningTheCurrentGroupEndsItsSession() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        let context = ContextSession()
        context.didStart(work, at: clocks.wall, by: .userAction)
        clock.sync(with: context)
        clocks.advance(90)
        context.prune(keeping: [])
        #expect(context.sessionToken == nil)
        clock.sync(with: context)
        #expect(clock.session == nil)
        #expect(seconds(clock, work, on: "2026-12-01") == 90)
    }

    @Test func aLimitCountsFromTheStart() throws {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.setLimit(.seconds(60))
        #expect(clock.session == nil, "no session, no limit")

        clock.begin(work, token: UUID())
        let started = try #require(clock.session?.startedAwake)
        clocks.advance(600)
        clock.setLimit(.seconds(3000))
        #expect(clock.session?.limit == .seconds(3000))
        #expect(clock.session?.limitEnd == started.advanced(by: .seconds(3000)))
        #expect(clock.session?.noticeState == SessionNoticeState.none)

        clock.setLimit(nil)
        #expect(clock.session?.limit == nil && clock.session?.limitEnd == nil)

        // A new Start begins without a limit.
        clock.setLimit(.seconds(60))
        clock.begin(work, token: UUID())
        #expect(clock.session?.limit == nil)
    }

    // MARK: Segments

    @Test func sleepIsNotCounted() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clock.systemWillSleep()
        #expect(!clock.isCounting)
        clocks.wall = clocks.wall.addingTimeInterval(7200) // asleep: only the wall clock moves
        clock.systemDidWake()
        #expect(clock.isCounting)
        clocks.advance(300)
        clock.end()
        #expect(seconds(clock, work, on: "2026-12-01") == 900)
        #expect(!isUnknown(clock, work, on: "2026-12-01"))
        #expect(clock.elapsed() == nil)
    }

    @Test func aWakeWithoutASleepNoticeCountsOnlyWithinOneDay() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clocks.wall = clocks.wall.addingTimeInterval(3600) // slept without a willSleep
        clock.systemDidWake()
        #expect(clock.lastOutcome == .counted(seconds: 600))

        // Again, but the sleep runs past midnight: where the awake time fell isn't known.
        clocks.advance(600)
        clocks.wall = date(2026, 12, 2, 8, in: utc)
        clock.systemDidWake()
        #expect(clock.lastOutcome == .unknown)
        #expect(seconds(clock, work, on: "2026-12-01") == 600)
        #expect(isUnknown(clock, work, on: "2026-12-01"))
        #expect(isUnknown(clock, work, on: "2026-12-02"))
        #expect(seconds(clock, work, on: "2026-12-02") == 0)
    }

    @Test func aClockMovedBackIsUnknownNeverNegative() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(1200)
        clocks.wall = clocks.wall.addingTimeInterval(-3600)
        clock.end()
        #expect(clock.lastOutcome == .unknown)
        #expect(seconds(clock, work, on: "2026-12-01") == 0)
        #expect(isUnknown(clock, work, on: "2026-12-01"))
        #expect(clock.times.days.values.flatMap(\.values).allSatisfy { $0.seconds >= 0 })
    }

    @Test func aClockMovedForwardIsUnknownNeverInflated() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clocks.wall = clocks.wall.addingTimeInterval(3600)
        clock.end()
        #expect(clock.lastOutcome == .unknown)
        #expect(seconds(clock, work, on: "2026-12-01") == 0)
    }

    @Test func aSmallDifferenceIsTolerated() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clocks.wall = clocks.wall.addingTimeInterval(-59)
        clock.checkpoint()
        #expect(clock.lastOutcome == .counted(seconds: 600))
        clocks.advance(600)
        clocks.wall = clocks.wall.addingTimeInterval(59)
        clock.end()
        #expect(clock.lastOutcome == .counted(seconds: 600))
        #expect(seconds(clock, work, on: "2026-12-01") == 1200)
    }

    @Test func aSystemClockChangeMakesItsSegmentUnknown() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clock.systemClockChanged()
        #expect(clock.lastOutcome == .unknown)
        #expect(clock.isCounting, "the next segment opens at once")
        clocks.advance(300)
        clock.end()
        #expect(seconds(clock, work, on: "2026-12-01") == 300)
        #expect(isUnknown(clock, work, on: "2026-12-01"))
    }

    @Test func aTimeZoneChangeClosesTheSegment() {
        // 23:00 in Istanbul (UTC+3) is 20:00 UTC; after flying to New York it's 15:00 the same day.
        var istanbul = Calendar(identifier: .gregorian)
        istanbul.timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .gmt
        let clocks = Clocks(wall: date(2026, 12, 1, 23, in: istanbul), timeZone: "Europe/Istanbul")
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(1800)
        clocks.calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        clock.timeZoneChanged()
        #expect(clock.lastOutcome == .counted(seconds: 1800))
        #expect(seconds(clock, work, on: "2026-12-01") == 1800, "the closed segment keeps its own zone")

        // 15:30 in New York: still 1 December there.
        clocks.advance(600)
        clock.end()
        #expect(seconds(clock, work, on: "2026-12-01") == 2400)
        #expect(clock.times.days.keys.sorted() == ["2026-12-01"])
    }

    @Test func midnightSplitsTheTime() {
        let clocks = Clocks(wall: date(2026, 12, 1, 23, 50, in: utc))
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        clocks.advance(601) // the day change notice comes a second after midnight
        clock.calendarDayChanged()
        #expect(clock.lastOutcome == .split(before: 600, after: 1))
        clocks.advance(299)
        clock.end()
        #expect(seconds(clock, work, on: "2026-12-01") == 600)
        #expect(seconds(clock, work, on: "2026-12-02") == 300)
        #expect(!isUnknown(clock, work, on: "2026-12-01") && !isUnknown(clock, work, on: "2026-12-02"))
    }

    @Test func theCheckpointClosesAndReopens() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let persistence = MemoryTimesPersistence()
        let clock = makeClock(clocks, persistence: persistence)
        #expect(SessionClock.checkpointInterval == .seconds(900))
        clock.begin(work, token: UUID())
        clocks.advance(900)
        clock.checkpoint()
        #expect(clock.isCounting)
        #expect(persistence.times?.days["2026-12-01"]?[work]?.seconds == 900, "saved at the checkpoint")
        clocks.advance(900)
        clock.checkpoint()
        #expect(persistence.times?.days["2026-12-01"]?[work]?.seconds == 1800)
    }

    /// A whole local day in 15-minute checkpoints; the day's total is its real length.
    private func wholeDay(year: Int, month: Int, day: Int, timeZone: String) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
        let start = date(year, month, day, in: calendar)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let clocks = Clocks(wall: start, timeZone: timeZone)
        let clock = makeClock(clocks)
        clock.begin(work, token: UUID())
        while clocks.wall < end {
            clocks.advance(min(900, end.timeIntervalSince(clocks.wall)))
            if clocks.wall < end { clock.checkpoint() }
        }
        clock.calendarDayChanged()
        clock.end()
        let key = SessionTimes.day(of: start, calendar: calendar)
        #expect(!clock.times.days.values.contains { $0[work]?.isUnknown == true })
        return clock.times.days[key]?[work]?.seconds
    }

    @Test func daylightSavingDaysTotalTheirRealLength() {
        #expect(wholeDay(year: 2026, month: 3, day: 29, timeZone: "Europe/Berlin") == 23 * 3600)
        #expect(wholeDay(year: 2026, month: 10, day: 25, timeZone: "Europe/Berlin") == 25 * 3600)
        #expect(wholeDay(year: 2026, month: 3, day: 8, timeZone: "America/New_York") == 23 * 3600)
        #expect(wholeDay(year: 2026, month: 11, day: 1, timeZone: "America/New_York") == 25 * 3600)
        #expect(wholeDay(year: 2026, month: 12, day: 1, timeZone: "Europe/Istanbul") == 24 * 3600)
    }

    @Test func overTheDailyLimitNothingIsAddedAndItIsUnknown() {
        let clocks = Clocks(wall: date(2026, 12, 1, 1, in: utc))
        let persistence = MemoryTimesPersistence(SessionTimes(days: ["2026-12-01": [design: .init(seconds: 89_000)]]))
        let clock = makeClock(clocks, persistence: persistence)
        clock.begin(work, token: UUID())
        clocks.advance(1200)
        clock.end()
        #expect(clock.lastOutcome == .unknown)
        #expect(seconds(clock, work, on: "2026-12-01") == 0)
        #expect(isUnknown(clock, work, on: "2026-12-01"))
        #expect(seconds(clock, design, on: "2026-12-01") == 89_000)
    }

    // MARK: Off means off

    @Test func whileOffNothingIsReadCountedOrWritten() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let fileURL = directory.url.appending(path: JSONFileSessionTimesPersistence.fileName)
        let clocks = Clocks(wall: date(2026, 12, 1, 23, in: utc))
        let clock = makeClock(clocks, persistence: JSONFileSessionTimesPersistence(directory: directory.url), recording: Switch(false))
        clock.begin(work, token: UUID())
        #expect(!clock.isCounting)
        clocks.advance(600)
        clock.systemWillSleep()
        clocks.wall = clocks.wall.addingTimeInterval(7200)
        clock.systemDidWake()
        clock.calendarDayChanged()
        clock.systemClockChanged()
        clock.timeZoneChanged()
        clock.checkpoint()
        clocks.advance(600)
        clock.end()
        #expect(clock.timesStatus == .notLoaded)
        #expect(clock.times.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        #expect(clock.elapsed() == nil)
    }

    @Test func whileOffAnExistingFileIsLeftAlone() throws {
        let persistence = MemoryTimesPersistence(SessionTimes(days: ["2020-01-01": [work: .init(seconds: 10)]]))
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence, recording: Switch(false))
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clock.end()
        #expect(persistence.loads == 0 && persistence.saves == 0)
        #expect(persistence.times?.days.keys.sorted() == ["2020-01-01"], "not pruned while off")
    }

    @Test func turningOffDropsTheOpenSegment() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let recording = Switch(true)
        let persistence = MemoryTimesPersistence()
        let clock = makeClock(clocks, persistence: persistence, recording: recording)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        recording.isOn = false
        clock.recordingSettingChanged()
        #expect(!clock.isCounting)
        clocks.advance(600)
        clock.end()
        #expect(persistence.saves == 0)
        #expect(seconds(clock, work, on: "2026-12-01") == nil)

        // Turned on during a session: counting starts then.
        clock.begin(work, token: UUID())
        clocks.advance(600)
        recording.isOn = true
        clock.recordingSettingChanged()
        clocks.advance(120)
        clock.end()
        #expect(seconds(clock, work, on: "2026-12-01") == 120)
    }

    // MARK: File and pruning

    @Test func loadingAtLaunchPrunesOldFutureAndDeletedGroups() {
        let archived = UUID()
        let deleted = UUID()
        let persistence = MemoryTimesPersistence(SessionTimes(days: [
            "2026-09-02": [work: .init(seconds: 1)],  // 91st day back: gone
            "2026-09-03": [work: .init(seconds: 2)],  // 90th day back, today included: kept
            "2026-12-01": [work: .init(seconds: 3), archived: .init(seconds: 4), deleted: .init(seconds: 5)],
            "2026-12-02": [work: .init(seconds: 6)],  // tomorrow: kept
            "2026-12-03": [work: .init(seconds: 7)],  // later: gone
        ]))
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence, groups: [work, archived])
        #expect(clock.timesStatus == .loaded)
        #expect(clock.times.days.keys.sorted() == ["2026-09-03", "2026-12-01", "2026-12-02"])
        #expect(clock.times.days["2026-12-01"]?.keys.contains(deleted) == false)
        #expect(clock.times.days["2026-12-01"]?[archived]?.seconds == 4)
        #expect(persistence.saves == 1, "the pruned times are written at launch")
        #expect(persistence.times == clock.times)
    }

    @Test func atMostNinetyDaysAreKept() {
        var days: [String: [DockGroup.ID: SessionTimes.Entry]] = [:]
        let today = date(2026, 12, 1, 12, in: utc)
        for offset in -95...1 {
            let day = utc.date(byAdding: .day, value: offset, to: today) ?? today
            days[SessionTimes.day(of: day, calendar: utc)] = [work: .init(seconds: 60)]
        }
        var times = SessionTimes(days: days)
        let pruned = times.prune(today: today, calendar: utc)
        #expect(pruned)
        #expect(times.days.count == SessionTimes.retentionDays)
        #expect(times.days.keys.max() == "2026-12-02")
        #expect(times.days.keys.min() == "2026-09-04")
    }

    @Test func aNewerFileIsNeitherUsedNorOverwritten() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let persistence = JSONFileSessionTimesPersistence(directory: directory.url)
        let newer = Data(#"{"formatVersion": 2, "days": {"2026-12-01": {"\#(work.uuidString)": {"seconds": 60}}}}"#.utf8)
        try newer.write(to: persistence.fileURL)
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence)
        #expect(clock.timesStatus == .newerVersion(2))
        #expect(clock.times.isEmpty)
        clock.begin(work, token: UUID())
        #expect(!clock.isCounting)
        clocks.advance(600)
        clock.end()
        #expect(try Data(contentsOf: persistence.fileURL) == newer)
        #expect(throws: SessionTimesPersistenceError.unsupportedFormatVersion(2)) { try persistence.loadTimes() }
    }

    @Test func anUnreadableFileIsMovedAsideAndCountingStartsOver() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let persistence = JSONFileSessionTimesPersistence(directory: directory.url)
        try Data("{ broken".utf8).write(to: persistence.fileURL)
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence)
        #expect(clock.timesStatus == .loaded)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.url.path)
        #expect(names.contains { $0.hasPrefix("session-times.unreadable-") })

        clock.begin(work, token: UUID())
        clocks.advance(600)
        clock.end()
        #expect(try persistence.loadTimes().days["2026-12-01"]?[work]?.seconds == 600)
    }

    @Test func theFileHasTheDocumentedShape() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let persistence = JSONFileSessionTimesPersistence(directory: directory.url)
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence)
        clock.begin(work, token: UUID())
        clocks.advance(3000)
        clock.end()
        clock.begin(design, token: UUID())
        clocks.advance(60)
        clocks.wall = clocks.wall.addingTimeInterval(-3600)
        clock.end()

        let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: persistence.fileURL)) as? [String: Any])
        #expect(Set(object.keys) == ["formatVersion", "days"])
        #expect(object["formatVersion"] as? Int == 1)
        let days = try #require(object["days"] as? [String: [String: [String: Any]]])
        #expect(days["2026-12-01"]?[work.uuidString]?["seconds"] as? Int == 3000)
        #expect(days["2026-12-01"]?[work.uuidString]?["unknown"] == nil, "unknown is written only when true")
        #expect(days["2026-12-01"]?[design.uuidString]?["unknown"] as? Bool == true)
        #expect(days["2026-12-01"]?[design.uuidString]?["seconds"] as? Int == 0)
    }

    // MARK: Clear History

    @Test func clearHistoryDeletesTheFileAndTheOpenSegment() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let persistence = JSONFileSessionTimesPersistence(directory: directory.url)
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence)
        clock.begin(work, token: UUID())
        clocks.advance(900)
        clock.checkpoint()
        #expect(FileManager.default.fileExists(atPath: persistence.fileURL.path))
        clocks.advance(600)

        let usage = UsageStore(persistence: JSONFileUsagePersistence(directory: directory.url), saveDelay: .zero, sessionClock: clock)
        usage.clearHistory()
        #expect(!FileManager.default.fileExists(atPath: persistence.fileURL.path))
        #expect(clock.times.isEmpty)
        #expect(clock.session != nil, "the session itself goes on")

        // The next segment starts fresh: the 600 s before Clear History aren't counted.
        clocks.advance(120)
        clock.end()
        #expect(try persistence.loadTimes().days["2026-12-01"]?[work]?.seconds == 120)
    }

    @Test func clearHistoryWhileOffDeletesTheFileAndWritesNothing() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let persistence = JSONFileSessionTimesPersistence(directory: directory.url)
        try persistence.saveTimes(SessionTimes(days: ["2026-12-01": [work: .init(seconds: 60)]]))
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence, recording: Switch(false))
        let usage = UsageStore(persistence: JSONFileUsagePersistence(directory: directory.url), saveDelay: .zero, sessionClock: clock)
        usage.clearHistory()
        clock.begin(work, token: UUID())
        clocks.advance(60)
        clock.end()
        #expect(!FileManager.default.fileExists(atPath: persistence.fileURL.path))
    }
}

@Suite("Session clock: the times file")
struct SessionTimesCodingTests {
    private let work = UUID()
    private let design = UUID()

    private func decode(_ json: String) throws -> SessionTimes {
        try JSONDecoder().decode(SessionTimes.self, from: Data(json.utf8))
    }

    @Test func badValuesAreDroppedNotClamped() throws {
        let times = try decode("""
        {"formatVersion": 1, "extra": true, "days": {
            "2026-12-01": {
                "\(work.uuidString)": {"seconds": 3000, "unknown": true, "name": "Writing"},
                "\(design.uuidString)": {"seconds": -5},
                "\(UUID().uuidString)": {"seconds": 1.5},
                "\(UUID().uuidString)": {"seconds": "60"},
                "\(UUID().uuidString)": {"seconds": 90001},
                "\(UUID().uuidString)": {"unknown": true},
                "\(UUID().uuidString)": 60,
                "Writing": {"seconds": 60}
            },
            "2026-12-02": {"\(work.uuidString)": {"seconds": 90000, "unknown": "yes"}},
            "2026-02-30": {"\(work.uuidString)": {"seconds": 60}},
            "26-12-01": {"\(work.uuidString)": {"seconds": 60}},
            "2026-12-03": 7,
            "2026-12-04": {"\(work.uuidString)": {"seconds": 50000}, "\(design.uuidString)": {"seconds": 50000}}
        }}
        """)
        #expect(times.days.keys.sorted() == ["2026-12-01", "2026-12-02"])
        #expect(times.days["2026-12-01"] == [work: .init(seconds: 3000, isUnknown: true)])
        #expect(times.days["2026-12-02"] == [work: .init(seconds: 90000)])

        let written = String(decoding: try JSONEncoder().encode(times), as: UTF8.self)
        #expect(!written.contains("extra") && !written.contains("name") && !written.contains("Writing"))
    }

    @Test func malformedDaysAreEmpty() throws {
        #expect(try decode("{}").isEmpty)
        #expect(try decode(#"{"days": []}"#).isEmpty)
        #expect(try decode(#"{"days": "x"}"#).isEmpty)
        #expect(throws: (any Error).self) { try decode("[]") }
    }

    @Test func roundTrips() throws {
        let times = SessionTimes(days: [
            "2026-12-01": [work: .init(seconds: 3000), design: .init(seconds: 1260, isUnknown: true)],
            "2026-11-30": [work: .init(seconds: 0, isUnknown: true)],
        ])
        #expect(try JSONDecoder().decode(SessionTimes.self, from: JSONEncoder().encode(times)) == times)
    }

    @Test func addingRespectsBothDailyLimits() {
        var times = SessionTimes()
        let full = times.add(90_000, to: work, on: "2026-12-01")
        #expect(full)
        let over = times.add(1, to: work, on: "2026-12-01")
        #expect(!over)
        #expect(times.days["2026-12-01"]?[work] == .init(seconds: 90_000, isUnknown: true))
        let otherGroup = times.add(1, to: design, on: "2026-12-01")
        #expect(!otherGroup, "the day's sum over all groups")
        #expect(times.days["2026-12-01"]?[design] == .init(seconds: 0, isUnknown: true))
        let negative = times.add(-1, to: work, on: "2026-12-02")
        #expect(!negative)
        let badDay = times.add(1, to: work, on: "not a day")
        #expect(!badDay)
        #expect(times.days.keys.sorted() == ["2026-12-01"])
    }

    @Test func aMissingFileIsEmptyAndDeletingTwiceIsFine() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let persistence = JSONFileSessionTimesPersistence(directory: directory.url)
        #expect(try persistence.loadTimes().isEmpty)
        try persistence.deleteTimes()
        #expect(try persistence.preserveUnreadableTimes() == nil)
        #expect(JSONFileSessionTimesPersistence.defaultFileURL.lastPathComponent == "session-times.json")
        #expect(JSONFileSessionTimesPersistence.defaultFileURL.deletingLastPathComponent() == JSONFileSupport.directoryURL)
    }
}

@Suite("Session clock: time per group preference")
struct KeepsSessionTimesPreferenceTests {
    private func decode(_ json: String) throws -> PopupPreferences {
        try JSONDecoder().decode(PopupPreferences.self, from: Data(json.utf8))
    }

    @Test func offByDefaultAndOnlyAnExplicitTrueTurnsItOn() throws {
        #expect(!PopupPreferences().keepsSessionTimes)
        #expect(try !decode("{}").keepsSessionTimes)
        for value in ["1", #""true""#, "null", "{}", "[true]", "false", "0"] {
            #expect(try !decode(#"{"keepsSessionTimes": \#(value)}"#).keepsSessionTimes, "\(value)")
        }
        #expect(try decode(#"{"keepsSessionTimes": true}"#).keepsSessionTimes)
    }

    @Test func writtenOnlyWhileOn() throws {
        let off = String(decoding: try JSONEncoder().encode(PopupPreferences()), as: UTF8.self)
        #expect(!off.contains("keepsSessionTimes"))
        let on = try JSONEncoder().encode(PopupPreferences(keepsSessionTimes: true))
        #expect(String(decoding: on, as: UTF8.self).contains(#""keepsSessionTimes":true"#))
    }

    @Test func standaloneSnapshotsHaveItOff() {
        let configuration = AgentConfiguration(group: DockGroup(name: "G"), preferences: PopupPreferences(keepsSessionTimes: true))
        #expect(!configuration.preferences.keepsSessionTimes)
    }

    @Test func backupsNeitherCarryNorRestoreIt() throws {
        let backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences(keepsSessionTimes: true))
        #expect(!backup.preferences.keepsSessionTimes)
        #expect(!String(decoding: try backup.encoded(), as: UTF8.self).contains("keepsSessionTimes"))

        var object = try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any] ?? [:]
        var preferences = object["preferences"] as? [String: Any] ?? [:]
        preferences["keepsSessionTimes"] = true
        object["preferences"] = preferences
        let crafted = try JSONSerialization.data(withJSONObject: object)
        #expect(try !SettingsBackup.decode(from: crafted).preferences.keepsSessionTimes)
    }

    @MainActor @Test func restoringABackupTurnsItOff() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let groups = GroupStore(persistence: JSONFileGroupPersistence(fileURL: directory.url.appending(path: "groups.json")), saveDelay: .zero)
        let preferences = PreferencesStore(persistence: JSONFilePreferencesPersistence(fileURL: directory.url.appending(path: "preferences.json")), saveDelay: .zero)
        preferences.update { $0.keepsSessionTimes = true }

        var backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences())
        backup.preferences.keepsSessionTimes = true // set behind the initializer's back
        try backup.restore(to: groups, preferences: preferences)

        #expect(!preferences.preferences.keepsSessionTimes)
    }

    @MainActor @Test func theContextSessionTokenIsNewForEveryStart() {
        let session = ContextSession()
        let work = UUID()
        let design = UUID()
        #expect(session.sessionToken == nil)
        session.didStart(work, at: Date(), by: .userAction)
        let first = session.sessionToken
        #expect(first != nil)
        session.didStart(work, at: Date(), by: .userAction)
        #expect(session.sessionToken != first)
        session.didStart(design, at: Date(), by: .link)
        session.didFinish(design, showing: work)
        #expect(session.current == work && session.sessionToken == nil)
    }
}

// MARK: - Time per group: totals, Settings and "off means off"

private func calendar(_ timeZone: String, firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
    calendar.firstWeekday = firstWeekday
    return calendar
}

private let english = Locale(identifier: "en_US")

@Suite("Session clock: Today and This Week totals")
struct SessionTimesTotalsTests {
    private let work = UUID()
    private let design = UUID()

    @Test func todayAndThisWeekAddTheDaysOfTheLocalWeek() {
        let monday = calendar("UTC", firstWeekday: 2)
        // Thursday 2026-12-03; the week (Monday first) is 11-30 … 12-06.
        let now = date(2026, 12, 3, 15, in: monday)
        let times = SessionTimes(days: [
            "2026-11-29": [work: .init(seconds: 7200)],   // Sunday before: last week
            "2026-11-30": [work: .init(seconds: 600)],
            "2026-12-02": [work: .init(seconds: 1200), design: .init(seconds: 999)],
            "2026-12-03": [work: .init(seconds: 3900)],
            "2026-12-04": [work: .init(seconds: 60)],     // tomorrow (clock moved back): not added
        ])
        let totals = SessionTimesTotals.make(times, group: work, now: now, calendar: monday)
        #expect(totals.today == SessionTimesTotal(seconds: 3900, isUnknown: false, hasData: true))
        #expect(totals.thisWeek == SessionTimesTotal(seconds: 5700, isUnknown: false, hasData: true))
        #expect(totals.today.text(locale: english) == "1h 5m")
        #expect(totals.thisWeek.text(locale: english) == "1h 35m")
    }

    @Test func theWeekStartsOnTheCalendarsFirstWeekday() {
        let times = SessionTimes(days: ["2026-11-29": [work: .init(seconds: 600)], "2026-12-01": [work: .init(seconds: 60)]])
        // Sunday 2026-11-29 belongs to this week only when the week starts on Sunday.
        let sunday = calendar("UTC", firstWeekday: 1)
        let monday = calendar("UTC", firstWeekday: 2)
        #expect(SessionTimesTotals.make(times, group: work, now: date(2026, 12, 1, 9, in: sunday), calendar: sunday).thisWeek.seconds == 660)
        #expect(SessionTimesTotals.make(times, group: work, now: date(2026, 12, 1, 9, in: monday), calendar: monday).thisWeek.seconds == 60)
        #expect(SessionTimesTotals.weekDays(upTo: date(2026, 11, 29, 9, in: sunday), calendar: sunday) == ["2026-11-29"])
        #expect(SessionTimesTotals.weekDays(upTo: date(2026, 11, 29, 9, in: monday), calendar: monday).count == 7)
    }

    @Test func dayBoundariesAreLocalMidnights() {
        let berlin = calendar("Europe/Berlin")
        let times = SessionTimes(days: ["2026-12-01": [work: .init(seconds: 60)], "2026-12-02": [work: .init(seconds: 120)]])
        // 23:59:59 and 00:00:00 local time fall on different days.
        let late = date(2026, 12, 1, 23, 59, 59, in: berlin)
        let early = date(2026, 12, 2, 0, 0, 0, in: berlin)
        #expect(SessionTimesTotals.make(times, group: work, now: late, calendar: berlin).today.seconds == 60)
        #expect(SessionTimesTotals.make(times, group: work, now: early, calendar: berlin).today.seconds == 120)
        #expect(SessionTimesTotals.make(times, group: work, now: early, calendar: berlin).thisWeek.seconds == 180)
    }

    @Test(arguments: [
        // Spring forward (a 23-hour Sunday) and fall back (a 25-hour Sunday) in Berlin and New York.
        ("Europe/Berlin", 2026, 3, 29),
        ("Europe/Berlin", 2026, 10, 25),
        ("America/New_York", 2026, 3, 8),
        ("America/New_York", 2026, 11, 1),
    ])
    func dstWeeksHaveSevenDays(zone: String, year: Int, month: Int, day: Int) {
        let local = calendar(zone, firstWeekday: 2)
        let sundayEvening = date(year, month, day, 22, in: local)
        let days = SessionTimesTotals.weekDays(upTo: sundayEvening, calendar: local)
        #expect(days.count == 7)
        #expect(Set(days).count == 7)
        #expect(days.last == String(format: "%04d-%02d-%02d", year, month, day))
        var entries: [String: [DockGroup.ID: SessionTimes.Entry]] = [:]
        for key in days { entries[key] = [work: .init(seconds: 3600)] }
        let totals = SessionTimesTotals.make(SessionTimes(days: entries), group: work, now: sundayEvening, calendar: local)
        #expect(totals.thisWeek.seconds == 7 * 3600)
        #expect(totals.today.seconds == 3600)
    }

    @Test func unknownTimeIsMarked() {
        let utcMonday = calendar("UTC")
        let now = date(2026, 12, 3, 9, in: utcMonday)
        let times = SessionTimes(days: [
            "2026-12-01": [work: .init(seconds: 0, isUnknown: true)],
            "2026-12-03": [work: .init(seconds: 1800)],
        ])
        let totals = SessionTimesTotals.make(times, group: work, now: now, calendar: utcMonday)
        #expect(!totals.today.isUnknown)
        #expect(totals.today.text(locale: english) == "30m")
        #expect(totals.thisWeek.isUnknown)
        #expect(totals.thisWeek.text(locale: english) == "30m*")
        // Only unknown time today: the known part (none) and the marker, not "—".
        let onlyUnknown = SessionTimesTotals.make(times, group: work, now: date(2026, 12, 1, 9, in: utcMonday), calendar: utcMonday)
        #expect(onlyUnknown.today.text(locale: english) == "0m*")
    }

    @Test func noDataReadsADash() {
        let utcMonday = calendar("UTC")
        let now = date(2026, 12, 3, 9, in: utcMonday)
        let times = SessionTimes(days: ["2026-12-03": [design: .init(seconds: 600)]])
        for totals in [
            SessionTimesTotals.make(times, group: work, now: now, calendar: utcMonday),
            SessionTimesTotals.make(nil, group: work, now: now, calendar: utcMonday),
            SessionTimesTotals.make(times, group: nil, now: now, calendar: utcMonday),
        ] {
            #expect(totals.today.text(locale: english) == "—")
            #expect(totals.thisWeek.text(locale: english) == "—")
        }
    }

    @Test func totalsHaveNoSeconds() {
        let total = SessionTimesTotal(seconds: 59, hasData: true)
        #expect(total.text(locale: english) == "0m")
        #expect(SessionTimesTotal(seconds: 3599, hasData: true).text(locale: english) == "59m")
        #expect(SessionTimesTotal(seconds: 90_000, hasData: true).text(locale: english) == "25h")
    }
}

@Suite("Session clock: Keep Time per Group setting")
@MainActor
struct KeepTimePerGroupSettingTests {
    private let work = UUID()

    private func makeClock(_ clocks: Clocks, persistence: MemoryTimesPersistence, recording: Switch) -> SessionClock {
        SessionClock(
            persistence: persistence,
            isRecordingEnabled: { recording.isOn },
            awakeNow: { clocks.base.advanced(by: clocks.awake) },
            wallNow: { clocks.wall },
            calendar: { clocks.calendar }
        )
    }

    @Test func offByDefaultAndExplainedOnce() {
        var preferences = PopupPreferences()
        #expect(!preferences.keepsSessionTimes)
        #expect(!preferences.hasExplainedSessionTimes)
        #expect(SessionTimesToggle.request(turningOn: true, preferences: preferences) == .explainFirst)
        #expect(SessionTimesToggle.request(turningOn: false, preferences: preferences) == .apply(false))

        // Cancel changes nothing: the explanation comes again.
        #expect(SessionTimesToggle.request(turningOn: true, preferences: preferences) == .explainFirst)

        preferences.turnOnSessionTimes()
        #expect(preferences.keepsSessionTimes && preferences.hasExplainedSessionTimes)
        #expect(SessionTimesToggle.request(turningOn: false, preferences: preferences) == .apply(false))
        preferences.keepsSessionTimes = false
        #expect(SessionTimesToggle.request(turningOn: true, preferences: preferences) == .apply(true), "explained only once")
    }

    @Test func theExplanationFlagIsReadLenientlyAndWrittenOnlyWhenTrue() throws {
        func decode(_ json: String) throws -> PopupPreferences {
            try JSONDecoder().decode(PopupPreferences.self, from: Data(json.utf8))
        }
        #expect(try !decode("{}").hasExplainedSessionTimes)
        for value in ["1", #""true""#, "null", "{}", "false"] {
            #expect(try !decode(#"{"sessionTimesExplained": \#(value)}"#).hasExplainedSessionTimes, "\(value)")
        }
        #expect(try decode(#"{"sessionTimesExplained": true}"#).hasExplainedSessionTimes)
        #expect(try !decode(#"{"sessionTimesExplained": true}"#).keepsSessionTimes, "explained isn't on")
        let off = String(decoding: try JSONEncoder().encode(PopupPreferences()), as: UTF8.self)
        #expect(!off.contains("sessionTimesExplained"))
        let on = String(decoding: try JSONEncoder().encode(PopupPreferences(hasExplainedSessionTimes: true)), as: UTF8.self)
        #expect(on.contains(#""sessionTimesExplained":true"#))
    }

    @Test func backupsAndAgentsHaveTimePerGroupOffAndUnexplained() throws {
        var preferences = PopupPreferences()
        preferences.turnOnSessionTimes()
        let backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: preferences)
        #expect(!backup.preferences.keepsSessionTimes && !backup.preferences.hasExplainedSessionTimes)
        let configuration = AgentConfiguration(group: DockGroup(name: "G"), preferences: preferences)
        #expect(!configuration.preferences.keepsSessionTimes && !configuration.preferences.hasExplainedSessionTimes)

        var object = try JSONSerialization.jsonObject(with: backup.encoded()) as? [String: Any] ?? [:]
        var stored = object["preferences"] as? [String: Any] ?? [:]
        stored["keepsSessionTimes"] = true
        stored["sessionTimesExplained"] = true
        object["preferences"] = stored
        let crafted = try SettingsBackup.decode(from: JSONSerialization.data(withJSONObject: object))
        #expect(!crafted.preferences.keepsSessionTimes && !crafted.preferences.hasExplainedSessionTimes)
    }

    @Test func whileOffNothingIsReadWrittenOrShown() {
        let persistence = MemoryTimesPersistence(SessionTimes(days: ["2026-12-01": [work: .init(seconds: 600)]]))
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let recording = Switch(false)
        let clock = makeClock(clocks, persistence: persistence, recording: recording)
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clock.checkpoint()
        clock.systemWillSleep()
        clock.systemDidWake()
        clock.calendarDayChanged()
        clock.recordingSettingChanged()
        #expect(clock.displayedTimes() == nil)
        #expect(SessionTimesTotals.make(clock.displayedTimes(), group: work, now: clocks.wall, calendar: clocks.calendar).today.text(locale: english) == "—")
        clock.end()
        #expect(persistence.loads == 0 && persistence.saves == 0)
        #expect(persistence.times?.days["2026-12-01"]?[work]?.seconds == 600, "the file is kept")
    }

    @Test func turningOnReadsTheFileSoItsTotalsShow() {
        let persistence = MemoryTimesPersistence(SessionTimes(days: ["2026-12-01": [work: .init(seconds: 600)]]))
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let recording = Switch(false)
        let clock = makeClock(clocks, persistence: persistence, recording: recording)
        recording.isOn = true
        clock.recordingSettingChanged()
        #expect(persistence.loads == 1)
        #expect(clock.displayedTimes()?.days["2026-12-01"]?[work]?.seconds == 600)
        recording.isOn = false
        clock.recordingSettingChanged()
        #expect(clock.displayedTimes() == nil, "not shown while off")
    }

    @Test func theRunningSessionIsPartOfTheShownTotalsWhileTheClocksAgree() {
        let persistence = MemoryTimesPersistence()
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = makeClock(clocks, persistence: persistence, recording: Switch(true))
        clock.begin(work, token: UUID())
        clocks.advance(300)
        #expect(clock.displayedTimes()?.days["2026-12-01"]?[work]?.seconds == 300)
        #expect(clock.times.isEmpty, "nothing recorded before the segment closes")
        #expect(persistence.saves == 0)
        // The wall clock moved back: the open segment isn't shown (it'll be unknown when it closes).
        clocks.wall = clocks.wall.addingTimeInterval(-3600)
        #expect(clock.displayedTimes()?.days["2026-12-01"]?[work] == nil)
    }

    @Test func aNewerFileShowsNoTotals() {
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = SessionClock(
            persistence: NewerTimesPersistence(),
            isRecordingEnabled: { true },
            awakeNow: { clocks.base.advanced(by: clocks.awake) },
            wallNow: { clocks.wall },
            calendar: { clocks.calendar }
        )
        #expect(clock.timesStatus == .newerVersion(2))
        #expect(clock.displayedTimes() == nil)
    }

    @Test func clearTimeHistoryDeletesOnlyTheTimesFile() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let timesPersistence = JSONFileSessionTimesPersistence(directory: directory.url)
        let clocks = Clocks(wall: date(2026, 12, 1, 9, in: utc))
        let clock = SessionClock(
            persistence: timesPersistence,
            isRecordingEnabled: { true },
            awakeNow: { clocks.base.advanced(by: clocks.awake) },
            wallNow: { clocks.wall },
            calendar: { clocks.calendar }
        )
        let usage = UsageStore(persistence: JSONFileUsagePersistence(directory: directory.url), saveDelay: .zero, sessionClock: clock)
        #expect(usage.recordLaunch(of: AppReference(bundleIdentifier: "com.apple.Safari", name: "Safari")))
        usage.flushPendingSave()
        clock.begin(work, token: UUID())
        clocks.advance(600)
        clock.end()
        #expect(FileManager.default.fileExists(atPath: timesPersistence.fileURL.path))
        let before = try FileManager.default.contentsOfDirectory(atPath: directory.url.path).filter { $0 != JSONFileSessionTimesPersistence.fileName }
        #expect(!before.isEmpty)

        clock.clearTimes()
        #expect(!FileManager.default.fileExists(atPath: timesPersistence.fileURL.path))
        #expect(clock.displayedTimes()?.isEmpty == true)
        #expect(!usage.stats.isEmpty, "the Most Used history is kept")
        let after = try FileManager.default.contentsOfDirectory(atPath: directory.url.path)
        #expect(after.sorted() == before.sorted())
        #expect(try JSONFileUsagePersistence(directory: directory.url).loadLaunches().isEmpty == false)
    }
}

/// A times file written by a newer version.
private struct NewerTimesPersistence: SessionTimesPersisting {
    func loadTimes() throws -> SessionTimes { throw SessionTimesPersistenceError.unsupportedFormatVersion(2) }
    func saveTimes(_ times: SessionTimes) throws { Issue.record("a newer file was overwritten") }
    func deleteTimes() throws {}
    func preserveUnreadableTimes() throws -> URL? { nil }
}
