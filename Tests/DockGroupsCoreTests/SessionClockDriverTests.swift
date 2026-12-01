import AppKit
import Combine
import Foundation
import Testing
@testable import DockGroupsCore

/// A fake awake clock.
@MainActor
private final class AwakeClock {
    let base = SuspendingClock().now
    var offset: Duration = .zero
    var wall = Date(timeIntervalSince1970: 1_800_000_000)
    var now: SuspendingClock.Instant { base.advanced(by: offset) }

    func advance(_ duration: Duration) {
        offset += duration
        wall = wall.addingTimeInterval(TimeInterval(duration.components.seconds))
    }
}

/// Records the waits instead of waiting; `fire` runs one as if its time came.
@MainActor
private final class FakeScheduler: SessionClockScheduling {
    final class Wait {
        let delay: Duration
        let tolerance: Duration
        let action: @MainActor () -> Void
        var isCancelled = false

        init(delay: Duration, tolerance: Duration, action: @escaping @MainActor () -> Void) {
            self.delay = delay
            self.tolerance = tolerance
            self.action = action
        }
    }

    private(set) var waits: [Wait] = []

    var pending: [Wait] { waits.filter { !$0.isCancelled } }

    func schedule(after delay: Duration, tolerance: Duration, _ action: @escaping @MainActor () -> Void) -> AnyCancellable {
        let wait = Wait(delay: delay, tolerance: tolerance, action: action)
        waits.append(wait)
        return AnyCancellable { wait.isCancelled = true }
    }

    func pending(after delay: Duration) -> [Wait] {
        pending.filter { $0.delay == delay }
    }

    /// Runs the pending wait of `delay` (the newest one).
    func fire(_ delay: Duration) {
        guard let wait = pending(after: delay).last else {
            Issue.record("no pending wait of \(delay)")
            return
        }
        wait.isCancelled = true
        wait.action()
    }
}

@MainActor
private final class Settings {
    var showsTime = false
    var keepsTimes = false
}

private let english = Locale(identifier: "en_US")
@MainActor private var checkpoint: Duration { SessionClock.checkpointInterval }

@MainActor
private struct Rig {
    let awake = AwakeClock()
    let settings = Settings()
    let scheduler = FakeScheduler()
    let session = ContextSession()
    let clock: SessionClock
    let driver: SessionClockDriver
    var labels: [MenuBarClockLabel] { recorded.labels }
    private let recorded = Recorded()
    let writing = DockGroup(name: "Writing", emoji: "🖋")
    let mail = DockGroup(name: "Mail", emoji: "📬")

    final class Recorded {
        var labels: [MenuBarClockLabel] = []
    }

    init(showsTime: Bool = false, keepsTimes: Bool = false) {
        settings.showsTime = showsTime
        settings.keepsTimes = keepsTimes
        let awake = awake
        let settings = settings
        clock = SessionClock(
            persistence: nil,
            isRecordingEnabled: { settings.keepsTimes },
            awakeNow: { awake.now },
            wallNow: { awake.wall },
            calendar: {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                return calendar
            }
        )
        let groups = [writing, mail]
        driver = SessionClockDriver(
            clock: clock,
            session: session,
            showsTime: { settings.showsTime },
            emoji: { id in groups.first { $0.id == id }?.emoji },
            scheduler: scheduler,
            locale: { english }
        )
        let recorded = recorded
        driver.onLabelChange = { recorded.labels.append($0) }
    }

    func start(_ group: DockGroup) {
        session.didStart(group.id, at: awake.wall, by: .userAction)
        driver.sessionChanged()
    }

    func finish(_ group: DockGroup, showing next: DockGroup? = nil) {
        session.didFinish(group.id, showing: next?.id)
        driver.sessionChanged()
    }
}

// MARK: - Label text

@Suite("Session clock: menu bar label")
struct MenuBarClockLabelTests {
    @Test func noCurrentGroupShowsTheAppIcon() {
        #expect(MenuBarClockLabel.make(emoji: nil, elapsed: .seconds(90), showsTime: true, locale: english) == .appIcon)
        #expect(MenuBarClockLabel.appIcon.title == nil)
    }

    @Test func anEmptyEmojiShowsTheAppIcon() {
        #expect(MenuBarClockLabel.make(emoji: " ", elapsed: nil, showsTime: false, locale: english) == .appIcon)
        #expect(MenuBarClockLabel.make(emoji: "", elapsed: .zero, showsTime: true, locale: english) == .appIcon)
    }

    @Test func emojiOnlyByDefault() {
        let label = MenuBarClockLabel.make(emoji: "🖋", elapsed: .seconds(720), showsTime: false, locale: english)
        #expect(label == .emoji("🖋"))
        #expect(label.title == "🖋")
    }

    @Test func emojiWithoutSessionHasNoTime() {
        #expect(MenuBarClockLabel.make(emoji: "🖋", elapsed: nil, showsTime: true, locale: english) == .emoji("🖋"))
    }

    @Test func emojiAndTimeWhenOn() {
        let label = MenuBarClockLabel.make(emoji: "🖋", elapsed: .seconds(12 * 60 + 30), showsTime: true, locale: english)
        #expect(label == .emojiAndTime(emoji: "🖋", time: "12m"))
        #expect(label.title == "🖋 12m")
    }

    @Test(arguments: [
        (0, "0m"),
        (59, "0m"),
        (60, "1m"),
        (119, "1m"),
        (59 * 60 + 59, "59m"),
        (3600, "1h"),
        (3900, "1h 5m"),
        (3959, "1h 5m"),
        (10 * 3600, "10h"),
    ])
    func elapsedIsWholeMinutesWithoutSeconds(seconds: Int, text: String) {
        #expect(MenuBarClockLabel.elapsedText(.seconds(seconds), locale: english) == text)
    }

    @Test func elapsedTextNeverHasSeconds() {
        for seconds in [1, 7, 45, 61, 3601, 3661] {
            let text = MenuBarClockLabel.elapsedText(.seconds(seconds), locale: english)
            #expect(!text.contains("s"), "\(seconds): \(text)")
        }
    }

    @Test func elapsedTextFollowsTheLocale() {
        #expect(MenuBarClockLabel.elapsedText(.seconds(3900), locale: Locale(identifier: "de_DE")) == "1h 5min")
        #expect(MenuBarClockLabel.elapsedText(.seconds(3900), locale: Locale(identifier: "ja_JP")) == "1時間5分")
    }

    @Test func negativeElapsedReadsZero() {
        #expect(MenuBarClockLabel.elapsedText(.seconds(-30), locale: english) == "0m")
    }

    @Test func titleNeverHasTheGroupName() {
        let label = MenuBarClockLabel.make(emoji: "🖋", elapsed: .seconds(60), showsTime: true, locale: english)
        #expect(label.title?.contains("Writing") == false)
    }

    @Test(arguments: [
        (0.0, 60.0),
        (0.5, 59.5),
        (59.0, 1.0),
        (60.0, 60.0),
        (61.0, 59.0),
        (3599.25, 0.75),
    ])
    func nextRefreshIsTheNextWholeMinute(elapsed: Double, delay: Double) {
        let next = MenuBarClockLabel.delayUntilNextMinute(after: .milliseconds(Int64(elapsed * 1000)))
        #expect(next == .milliseconds(Int64(delay * 1000)))
    }
}

// MARK: - Driver

@Suite("Session clock: driver")
@MainActor
struct SessionClockDriverTests {
    @Test func noGroupShowsTheAppIconAndNoTimerRuns() {
        let rig = Rig(showsTime: true, keepsTimes: true)
        rig.driver.sessionChanged()
        #expect(rig.driver.label == .appIcon)
        #expect(rig.scheduler.waits.isEmpty)
    }

    @Test func startBeginsASessionAndShowsTheEmoji() {
        let rig = Rig()
        rig.start(rig.writing)
        #expect(rig.clock.session?.groupID == rig.writing.id)
        #expect(rig.clock.session?.token == rig.session.sessionToken)
        #expect(rig.driver.label == .emoji("🖋"))
        #expect(rig.labels == [.emoji("🖋")])
    }

    @Test func emojiOnlyRunsNoTimer() {
        let rig = Rig()
        rig.start(rig.writing)
        rig.awake.advance(.seconds(3600))
        rig.driver.refreshLabel()
        #expect(rig.scheduler.waits.isEmpty, "with the default label and time per group off, nothing waits")
    }

    @Test func finishEndsTheSessionAndShowsTheAppIcon() {
        let rig = Rig(showsTime: true)
        rig.start(rig.writing)
        rig.finish(rig.writing)
        #expect(rig.clock.session == nil)
        #expect(rig.driver.label == .appIcon)
        #expect(!rig.driver.isLabelRefreshScheduled)
    }

    @Test func finishShowingThePreviousGroupShowsItsEmojiWithoutTime() {
        let rig = Rig(showsTime: true)
        rig.start(rig.mail)
        rig.start(rig.writing)
        rig.finish(rig.writing, showing: rig.mail)
        #expect(rig.clock.session == nil)
        #expect(rig.driver.label == .emoji("📬"))
        #expect(!rig.driver.isLabelRefreshScheduled)
    }

    @Test func anotherStartBeginsANewSession() {
        let rig = Rig(showsTime: true)
        rig.start(rig.writing)
        let first = rig.clock.session?.token
        rig.awake.advance(.seconds(600))
        rig.start(rig.mail)
        #expect(rig.clock.session?.token != first)
        #expect(rig.clock.session?.groupID == rig.mail.id)
        #expect(rig.driver.label == .emojiAndTime(emoji: "📬", time: "0m"))
    }

    @Test func aRemovedCurrentGroupEndsTheSession() {
        let rig = Rig()
        rig.start(rig.writing)
        rig.session.prune(keeping: [rig.mail.id])
        rig.driver.sessionChanged()
        #expect(rig.clock.session == nil)
        #expect(rig.driver.label == .appIcon)
    }

    @Test func timeIsShownAndRefreshedEveryMinute() {
        let rig = Rig(showsTime: true)
        rig.start(rig.writing)
        #expect(rig.driver.label == .emojiAndTime(emoji: "🖋", time: "0m"))
        let first = rig.scheduler.pending
        #expect(first.count == 1)
        #expect(first.first?.delay == .seconds(60))
        #expect(first.first?.tolerance == SessionClockDriver.labelRefreshTolerance)

        rig.awake.advance(.seconds(60))
        rig.scheduler.fire(.seconds(60))
        #expect(rig.driver.label == .emojiAndTime(emoji: "🖋", time: "1m"))

        // A refresh that comes a little late waits only for the rest of the minute.
        rig.awake.advance(.seconds(62))
        rig.scheduler.fire(.seconds(60))
        #expect(rig.driver.label == .emojiAndTime(emoji: "🖋", time: "2m"))
        #expect(rig.scheduler.pending.map(\.delay) == [.seconds(58)])

        rig.awake.advance(.seconds(3780))
        rig.scheduler.fire(.seconds(58))
        #expect(rig.driver.label == .emojiAndTime(emoji: "🖋", time: "1h 5m"))
        #expect(rig.scheduler.pending.count == 1, "one wait at a time")
    }

    @Test func turningTheTimeOnAndOffStartsAndStopsTheMinuteRefresh() {
        let rig = Rig()
        rig.start(rig.writing)
        rig.awake.advance(.seconds(30))
        #expect(!rig.driver.isLabelRefreshScheduled)

        rig.settings.showsTime = true
        rig.driver.preferencesChanged()
        #expect(rig.driver.label == .emojiAndTime(emoji: "🖋", time: "0m"))
        #expect(rig.scheduler.pending.map(\.delay) == [.seconds(30)])

        rig.settings.showsTime = false
        rig.driver.preferencesChanged()
        #expect(rig.driver.label == .emoji("🖋"))
        #expect(rig.scheduler.pending.isEmpty)
    }

    @Test func sleepStopsTheTimersAndWakeStartsThemAgain() {
        let rig = Rig(showsTime: true, keepsTimes: true)
        rig.start(rig.writing)
        #expect(rig.driver.isLabelRefreshScheduled)
        #expect(rig.driver.isCheckpointScheduled)

        rig.driver.systemWillSleep()
        #expect(rig.scheduler.pending.isEmpty)
        #expect(!rig.clock.isCounting)

        rig.driver.systemDidWake()
        #expect(rig.clock.isCounting)
        #expect(rig.driver.isLabelRefreshScheduled)
        #expect(rig.driver.isCheckpointScheduled)
    }

    @Test func checkpointWaitsOnlyWhileCounting() {
        let off = Rig(showsTime: false, keepsTimes: false)
        off.start(off.writing)
        #expect(!off.clock.isCounting)
        #expect(!off.driver.isCheckpointScheduled)

        let on = Rig(keepsTimes: true)
        on.start(on.writing)
        #expect(on.clock.isCounting)
        #expect(on.scheduler.pending(after: checkpoint).count == 1)
        #expect(on.scheduler.pending(after: checkpoint).first?.tolerance == SessionClockDriver.checkpointTolerance)

        on.finish(on.writing)
        #expect(!on.driver.isCheckpointScheduled)
    }

    @Test func checkpointEveryFifteenMinutesRecordsAndWaitsAgain() {
        let rig = Rig(keepsTimes: true)
        rig.start(rig.writing)
        #expect(checkpoint == .seconds(900))
        rig.awake.advance(.seconds(900))
        rig.scheduler.fire(checkpoint)
        #expect(rig.clock.lastOutcome == .counted(seconds: 900))
        #expect(rig.scheduler.pending(after: checkpoint).count == 1)

        rig.awake.advance(.seconds(900))
        rig.scheduler.fire(checkpoint)
        #expect(rig.clock.times.days.values.first?[rig.writing.id]?.seconds == 1800)
    }

    @Test func turningTimePerGroupOnOrOffStartsOrStopsTheCheckpoint() {
        let rig = Rig()
        rig.start(rig.writing)
        #expect(!rig.driver.isCheckpointScheduled)
        rig.settings.keepsTimes = true
        rig.driver.preferencesChanged()
        #expect(rig.clock.isCounting)
        #expect(rig.driver.isCheckpointScheduled)
        rig.settings.keepsTimes = false
        rig.driver.preferencesChanged()
        #expect(!rig.clock.isCounting)
        #expect(!rig.driver.isCheckpointScheduled)
    }

    @Test func dayClockAndTimeZoneChangesCloseTheSegment() {
        let rig = Rig(keepsTimes: true)
        rig.start(rig.writing)
        rig.awake.advance(.seconds(120))
        rig.driver.calendarDayChanged()
        #expect(rig.clock.lastOutcome == .counted(seconds: 120))
        #expect(rig.driver.isCheckpointScheduled)

        rig.awake.advance(.seconds(60))
        rig.driver.timeZoneChanged()
        #expect(rig.clock.lastOutcome == .counted(seconds: 60))

        rig.awake.advance(.seconds(60))
        rig.driver.systemClockChanged()
        #expect(rig.clock.lastOutcome == .unknown)
        #expect(rig.clock.isCounting)
    }

    @Test func stopEndsTheSessionAndTheTimers() {
        let rig = Rig(showsTime: true, keepsTimes: true)
        rig.start(rig.writing)
        rig.awake.advance(.seconds(300))
        rig.driver.stop()
        #expect(rig.clock.session == nil)
        #expect(rig.clock.lastOutcome == .counted(seconds: 300))
        #expect(rig.scheduler.pending.isEmpty)
    }

    @Test func noTimeLimitIsEverSet() {
        let rig = Rig(showsTime: true, keepsTimes: true)
        rig.start(rig.writing)
        rig.awake.advance(.seconds(7200))
        rig.driver.refreshLabel()
        rig.driver.systemWillSleep()
        rig.driver.systemDidWake()
        #expect(rig.clock.session?.limit == nil)
        #expect(rig.clock.session?.limitEnd == nil)
    }

    @Test func notificationsReachTheClock() async {
        let rig = Rig(keepsTimes: true)
        let center = NotificationCenter()
        let workspace = NotificationCenter()
        rig.driver.start(center: center, workspaceCenter: workspace)

        rig.session.didStart(rig.writing.id, at: rig.awake.wall, by: .link)
        #expect(await eventually("Start reaches the clock") { rig.clock.session?.groupID == rig.writing.id })
        #expect(rig.driver.label == .emoji("🖋"))

        rig.awake.advance(.seconds(30))
        workspace.post(name: SessionClockDriver.willSleepNotification, object: nil)
        #expect(rig.clock.lastOutcome == .counted(seconds: 30))
        #expect(!rig.clock.isCounting)
        workspace.post(name: SessionClockDriver.didWakeNotification, object: nil)
        #expect(rig.clock.isCounting)

        rig.awake.advance(.seconds(40))
        center.post(name: .NSCalendarDayChanged, object: nil)
        #expect(rig.clock.lastOutcome == .counted(seconds: 40))
        rig.awake.advance(.seconds(50))
        center.post(name: .NSSystemTimeZoneDidChange, object: nil)
        #expect(rig.clock.lastOutcome == .counted(seconds: 50))
        rig.awake.advance(.seconds(10))
        center.post(name: .NSSystemClockDidChange, object: nil)
        #expect(rig.clock.lastOutcome == .unknown)

        rig.session.didFinish(rig.writing.id, showing: nil)
        #expect(await eventually("Finish reaches the clock") { rig.clock.session == nil })
        #expect(rig.driver.label == .appIcon)

        rig.driver.stop()
        rig.awake.advance(.seconds(10))
        rig.session.didStart(rig.mail.id, at: rig.awake.wall, by: .userAction)
        center.post(name: .NSCalendarDayChanged, object: nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.clock.session == nil, "after stop nothing is followed")
    }

    @Test func workspaceNotificationNamesMatchAppKit() {
        #expect(SessionClockDriver.willSleepNotification == NSWorkspace.willSleepNotification)
        #expect(SessionClockDriver.didWakeNotification == NSWorkspace.didWakeNotification)
    }
}

// MARK: - Preference and diagnostics

@Suite("Session clock: menu bar time preference and diagnostics")
struct SessionClockMenuBarPreferenceTests {
    private func decode(_ json: String) throws -> PopupPreferences {
        try JSONDecoder().decode(PopupPreferences.self, from: Data(json.utf8))
    }

    @Test func offByDefaultAndOnlyTrueTurnsItOn() throws {
        #expect(!PopupPreferences().showsSessionTimeInMenuBar)
        #expect(try !decode("{}").showsSessionTimeInMenuBar)
        for value in ["false", "1", "\"true\"", "null", "{}", "[]"] {
            #expect(try !decode(#"{"showsSessionTimeInMenuBar": \#(value)}"#).showsSessionTimeInMenuBar, "\(value)")
        }
        #expect(try decode(#"{"showsSessionTimeInMenuBar": true}"#).showsSessionTimeInMenuBar)
    }

    @Test func writtenOnlyWhileOn() throws {
        let off = String(decoding: try JSONEncoder().encode(PopupPreferences()), as: UTF8.self)
        #expect(!off.contains("showsSessionTimeInMenuBar"))
        let on = String(decoding: try JSONEncoder().encode(PopupPreferences(showsSessionTimeInMenuBar: true)), as: UTF8.self)
        #expect(on.contains(#""showsSessionTimeInMenuBar":true"#))
    }

    @Test func offInBackupsAndAgents() throws {
        let configuration = AgentConfiguration(group: DockGroup(name: "G"), preferences: PopupPreferences(showsSessionTimeInMenuBar: true))
        #expect(!configuration.preferences.showsSessionTimeInMenuBar)
        let backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences(showsSessionTimeInMenuBar: true))
        #expect(!backup.preferences.showsSessionTimeInMenuBar)
        #expect(!String(decoding: try backup.encoded(), as: UTF8.self).contains("showsSessionTimeInMenuBar"))
    }

    @Test func craftedBackupCantTurnItOn() throws {
        let data = try SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences()).encoded()
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var preferences = try #require(object["preferences"] as? [String: Any])
        preferences["showsSessionTimeInMenuBar"] = true
        object["preferences"] = preferences
        let crafted = try JSONSerialization.data(withJSONObject: object)
        #expect(try !SettingsBackup.decode(from: crafted).preferences.showsSessionTimeInMenuBar)
    }

    private func info(preferences: PopupPreferences, days: Int = 0, groups: Int = 0, names: [DockGroup] = []) -> DiagnosticsInfo {
        DiagnosticsInfo(
            app: .init(version: "1.0", build: "1", path: "/Applications/Cybokron Dock Groups.app"),
            system: .init(macOSVersion: "15", hardwareModel: "Mac", architecture: "arm64"),
            isAccessibilityTrusted: true,
            isStatusItemShown: true,
            preferences: preferences,
            updates: .init(lastCheckDate: nil, lastResult: "none"),
            groups: names,
            sessionTimesDayCount: days,
            sessionTimesGroupCount: groups,
            recentErrors: []
        )
    }

    @Test func diagnosticsLineByDefault() {
        let text = DiagnosticsReport.text(for: info(preferences: PopupPreferences()), homeDirectory: "/Users/jane")
        #expect(text.contains("\nSession times: off, 0 days, 0 groups, label emoji\n"))
    }

    @Test func diagnosticsLineWithTimesAndTimeLabel() {
        let preferences = PopupPreferences(keepsSessionTimes: true, showsSessionTimeInMenuBar: true)
        let text = DiagnosticsReport.text(for: info(preferences: preferences, days: 12, groups: 4), homeDirectory: "/Users/jane")
        #expect(text.contains("\nSession times: on, 12 days, 4 groups, label emoji+time\n"))
        let one = DiagnosticsReport.describeSessionTimes(in: info(preferences: preferences, days: 1, groups: 1))
        #expect(one == "Session times: on, 1 day, 1 group, label emoji+time")
    }

    @Test func diagnosticsLineHasNoNamesOrIDs() {
        let group = DockGroup(name: "Secret Project", emoji: "🖋")
        let line = DiagnosticsReport.describeSessionTimes(in: info(preferences: PopupPreferences(keepsSessionTimes: true), days: 3, groups: 1, names: [group]))
        #expect(!line.contains("Secret"))
        #expect(!line.contains(group.id.uuidString))
        #expect(!line.contains("🖋"))
    }

    @Test func timesCountDaysAndDistinctGroups() {
        let a = UUID()
        let b = UUID()
        var times = SessionTimes()
        times.add(60, to: a, on: "2026-12-01")
        times.add(60, to: b, on: "2026-12-01")
        times.add(60, to: a, on: "2026-12-02")
        #expect(times.dayCount == 2)
        #expect(times.groupCount == 2)
        #expect(SessionTimes().dayCount == 0)
        #expect(SessionTimes().groupCount == 0)
    }
}

@Suite("Session clock: menu bar time and time per group are separate settings")
@MainActor
struct MenuBarTimeAndTimePerGroupTests {
    @Test func theLabelShowsTimeWithTimePerGroupOff() {
        let rig = Rig(showsTime: true, keepsTimes: false)
        rig.start(rig.writing)
        rig.awake.advance(.seconds(12 * 60))
        rig.driver.refreshLabel()
        #expect(rig.driver.label == .emojiAndTime(emoji: "🖋", time: "12m"))
        #expect(rig.clock.displayedTimes() == nil, "no totals while time per group is off")
    }

    @Test func turningTimePerGroupOnOrOffLeavesTheLabelAlone() {
        let rig = Rig(showsTime: false, keepsTimes: false)
        rig.start(rig.writing)
        rig.awake.advance(.seconds(5 * 60))
        rig.driver.refreshLabel()
        let label = rig.driver.label
        rig.settings.keepsTimes = true
        rig.driver.preferencesChanged()
        #expect(rig.driver.label == label)
        #expect(rig.clock.displayedTimes() != nil)
        rig.settings.keepsTimes = false
        rig.driver.preferencesChanged()
        #expect(rig.driver.label == label)
        #expect(rig.driver.label == .emoji("🖋"))
    }
}
