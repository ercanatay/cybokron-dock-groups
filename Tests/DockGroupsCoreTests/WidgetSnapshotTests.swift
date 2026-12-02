import Combine
import Foundation
import Testing
@testable import DockGroupsCore
import DockGroupsWidgetModel

/// Records the waits instead of waiting; `fire` runs the newest pending one of a delay.
@MainActor
private final class WidgetScheduler: SessionClockScheduling {
    final class Wait {
        let delay: Duration
        let action: @MainActor () -> Void
        var isCancelled = false

        init(delay: Duration, action: @escaping @MainActor () -> Void) {
            self.delay = delay
            self.action = action
        }
    }

    private(set) var waits: [Wait] = []

    func schedule(after delay: Duration, tolerance: Duration, _ action: @escaping @MainActor () -> Void) -> AnyCancellable {
        let wait = Wait(delay: delay, action: action)
        waits.append(wait)
        return AnyCancellable { wait.isCancelled = true }
    }

    func pending(_ delay: Duration) -> [Wait] {
        waits.filter { !$0.isCancelled && $0.delay == delay }
    }

    func fire(_ delay: Duration) {
        guard let wait = pending(delay).last else {
            Issue.record("no pending wait of \(delay)")
            return
        }
        wait.isCancelled = true
        wait.action()
    }
}

@MainActor
private final class WallClock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
}

/// Counts the writer's `filesChanged` calls (the app reloads the widgets there).
@MainActor
private final class ReloadCounter {
    var count = 0
}

@MainActor
private struct Rig {
    let directory: TemporaryDirectory
    let fileURL: URL
    let scheduler = WidgetScheduler()
    let clock = WallClock()
    let reloads = ReloadCounter()
    let writer: WidgetSnapshotWriter

    init(available: Bool = true) throws {
        directory = try TemporaryDirectory()
        fileURL = directory.url.appending(path: "Group Container", directoryHint: .isDirectory)
            .appending(path: WidgetSnapshotLocation.fileName, directoryHint: .notDirectory)
        let clock = clock
        let reloads = reloads
        writer = WidgetSnapshotWriter(
            bundleIdentifier: WidgetSnapshotWriter.mainAppBundleIdentifier,
            fileURL: available ? fileURL : nil,
            scheduler: scheduler,
            now: { clock.now },
            filesChanged: { reloads.count += 1 }
        )!
    }

    var fileExists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    func read() -> WidgetSnapshotReader.Result {
        WidgetSnapshotReader.read(from: fileURL, now: clock.now)
    }

    func snapshot() -> WidgetSnapshot? {
        if case .usable(let snapshot) = read() { return snapshot }
        return nil
    }

    func contents() throws -> Data { try Data(contentsOf: fileURL) }
}

private let debounce = WidgetSnapshotWriter.debounceDelay
private let heartbeat = WidgetSnapshotWriter.heartbeatInterval

private func groups(_ count: Int) -> [DockGroup] {
    (0..<count).map { DockGroup(name: "Group \($0)", emoji: "🧪") }
}

@MainActor
struct WidgetSnapshotTests {
    // MARK: Model

    @Test func roundTripsThroughTheFile() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        let work = DockGroup(name: "Work", emoji: "💼")
        let play = DockGroup(name: "Play", emoji: "")
        rig.writer.start(groups: [work, play], isEnabled: true)
        let snapshot = try #require(rig.snapshot())
        #expect(snapshot.formatVersion == 1)
        #expect(snapshot.writtenAt == rig.clock.now)
        #expect(snapshot.activeGroupID == nil)
        #expect(snapshot.groups == [
            WidgetSnapshot.Group(id: work.id, name: "Work", emoji: "💼"),
            WidgetSnapshot.Group(id: play.id, name: "Play", emoji: nil),
        ])
        #expect(snapshot.totalGroups == 2)
        #expect(rig.writer.status == .on(groupCount: 2))
    }

    @Test func holdsOnlyTheListedFields() throws {
        let group = DockGroup(id: UUID(uuidString: "6F1C0000-0000-0000-0000-000000000001")!, name: "Work", emoji: "💼",
                              apps: [AppReference(bundleIdentifier: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app")])
        let snapshot = WidgetSnapshot(groups: [group], activeGroupID: group.id, writtenAt: Date(timeIntervalSince1970: 1_800_000_000.7))
        let json = String(decoding: try snapshot.encoded(), as: UTF8.self)
        #expect(json == #"{"activeGroupID":"6F1C0000-0000-0000-0000-000000000001","formatVersion":1,"groups":[{"emoji":"💼","id":"6F1C0000-0000-0000-0000-000000000001","name":"Work"}],"totalGroups":1,"writtenAt":1800000000}"#)
        #expect(!json.contains("Safari"))
    }

    @Test func listsAtMost24GroupsWithTheTrueCount() {
        let all = groups(30)
        let snapshot = WidgetSnapshot(groups: all, activeGroupID: all[27].id, writtenAt: Date())
        #expect(snapshot.groups.count == WidgetSnapshot.maximumGroupCount)
        #expect(snapshot.groups.map(\.id) == all.prefix(24).map(\.id))
        #expect(snapshot.totalGroups == 30)
        #expect(snapshot.activeGroupID == all[27].id)
    }

    @Test func cutsNamesAndEmojiAndDropsAnUnknownCurrentGroup() {
        let group = DockGroup(name: String(repeating: "n", count: 100), emoji: "👩‍💻🎉")
        let snapshot = WidgetSnapshot(groups: [group], activeGroupID: UUID(), writtenAt: Date())
        #expect(snapshot.groups[0].name.count == WidgetSnapshot.maximumNameLength)
        #expect(snapshot.groups[0].emoji == "👩‍💻")
        #expect(snapshot.activeGroupID == nil)
    }

    // MARK: Writer

    @Test func refusesASnapshotOver64KB() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        rig.writer.start(groups: groups(2), isEnabled: true)
        #expect(rig.fileExists)
        // 64 characters each, but every character carries many combining marks.
        let heavy = String(repeating: "a" + String(repeating: "\u{0301}", count: 40), count: 64)
        rig.writer.update(groups: (0..<24).map { _ in DockGroup(name: heavy) }, activeGroupID: nil)
        rig.scheduler.fire(debounce)
        #expect(rig.writer.lastProblem == .tooLarge)
        #expect(!rig.fileExists, "the older file is removed rather than left showing")
        #expect(rig.writer.status == .on(groupCount: 0))
    }

    @Test func debouncesChangesByOneSecond() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        let list = groups(3)
        rig.writer.start(groups: list, isEnabled: true)
        rig.writer.update(groups: Array(list.prefix(2)), activeGroupID: nil)
        rig.writer.update(groups: Array(list.prefix(1)), activeGroupID: nil)
        #expect(rig.scheduler.pending(debounce).count == 1, "each change restarts the wait")
        #expect(rig.snapshot()?.groups.count == 3, "nothing written before the second has passed")
        rig.scheduler.fire(debounce)
        #expect(rig.snapshot()?.groups.count == 1)
        #expect(!rig.writer.isWritePending)
    }

    @Test func unchangedContentIsNotWritten() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        let list = groups(2)
        rig.writer.start(groups: list, isEnabled: true)
        let first = try rig.contents()
        rig.clock.now += 60
        rig.writer.update(groups: list, activeGroupID: nil)
        rig.scheduler.fire(debounce)
        #expect(try rig.contents() == first, "writtenAt alone doesn't make a write")
        rig.writer.update(groups: list, activeGroupID: list[1].id)
        rig.scheduler.fire(debounce)
        #expect(rig.snapshot()?.activeGroupID == list[1].id)
        #expect(rig.snapshot()?.writtenAt == rig.clock.now)
    }

    @Test func clearsTheCurrentGroupAtLaunchAndQuit() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        let list = groups(2)
        // A file left by a crash still names a current group.
        let left = WidgetSnapshot(groups: list, activeGroupID: list[0].id, writtenAt: rig.clock.now)
        try FileManager.default.createDirectory(at: rig.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try left.encoded().write(to: rig.fileURL)
        rig.writer.start(groups: list, isEnabled: true)
        #expect(rig.snapshot()?.activeGroupID == nil)

        rig.writer.update(groups: list, activeGroupID: list[1].id)
        rig.scheduler.fire(debounce)
        #expect(rig.snapshot()?.activeGroupID == list[1].id)
        rig.writer.update(groups: list, activeGroupID: list[0].id)
        rig.writer.stop()
        #expect(rig.snapshot()?.activeGroupID == nil, "written at once, without the debounce")
        #expect(!rig.writer.isWritePending && !rig.writer.isHeartbeatScheduled)
        rig.writer.update(groups: [], activeGroupID: nil)
        #expect(!rig.writer.isWritePending, "nothing is written after quitting")
        #expect(rig.snapshot()?.groups.count == 2)
    }

    @Test func refreshesWrittenAtEverySixHours() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        rig.writer.start(groups: groups(1), isEnabled: true)
        #expect(rig.scheduler.pending(heartbeat).count == 1)
        rig.clock.now += 6 * 60 * 60
        rig.scheduler.fire(heartbeat)
        #expect(rig.snapshot()?.writtenAt == rig.clock.now)
        #expect(rig.scheduler.pending(heartbeat).count == 1, "the next refresh is waiting")
        #expect(heartbeat == .seconds(21_600))
    }

    @Test func offRemovesTheFileAndWritesNothing() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        let list = groups(2)
        rig.writer.start(groups: list, isEnabled: true)
        #expect(rig.fileExists)
        rig.writer.setEnabled(false)
        #expect(!rig.fileExists)
        #expect(rig.writer.status == .off)
        #expect(!rig.writer.isHeartbeatScheduled)
        rig.writer.update(groups: list, activeGroupID: list[0].id)
        #expect(!rig.writer.isWritePending)
        rig.writer.stop()
        #expect(!rig.fileExists)

        let again = try Rig()
        defer { again.directory.remove() }
        again.writer.setEnabled(true) // before start: ignored
        again.writer.start(groups: list, isEnabled: false)
        #expect(!again.fileExists)
        again.writer.setEnabled(true)
        #expect(again.snapshot()?.groups.count == 2, "turning it on writes at once")
    }

    @Test func offAtLaunchRemovesAFileLeftBehind() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        try FileManager.default.createDirectory(at: rig.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: rig.fileURL)
        rig.writer.start(groups: groups(1), isEnabled: false)
        #expect(!rig.fileExists)
    }

    @Test func withoutAContainerNothingIsWritten() throws {
        let rig = try Rig(available: false)
        defer { rig.directory.remove() }
        rig.writer.start(groups: groups(2), isEnabled: true)
        rig.writer.update(groups: groups(1), activeGroupID: nil)
        #expect(!rig.writer.isWritePending && !rig.writer.isHeartbeatScheduled)
        rig.writer.stop()
        #expect(rig.writer.status == .unavailable)
        #expect(rig.scheduler.waits.isEmpty)
        #expect(!rig.fileExists)
        #expect(WidgetSnapshotReader.read(from: nil) == .unavailable)
    }

    @Test func theLocationNeedsTheAppGroupEntitlement() {
        let container = URL(filePath: "/tmp/container", directoryHint: .isDirectory)
        var asked: [String] = []
        let missing = WidgetSnapshotLocation.fileURL(isEntitled: { _ in false }, containerURL: { asked.append($0); return container })
        #expect(missing == nil)
        #expect(asked.isEmpty, "the container isn't looked up without the entitlement")
        let url = WidgetSnapshotLocation.fileURL(isEntitled: { $0 == "GJ3Y762WQ9.com.cybokron.dockgroups" }, containerURL: { _ in container })
        #expect(url?.path == "/tmp/container/widget-snapshot.json")
        #expect(WidgetSnapshotLocation.fileURL(isEntitled: { _ in true }, containerURL: { _ in nil }) == nil)
        // The test runner has no app group in its signature.
        #expect(WidgetSnapshotLocation.current() == nil)
    }

    @Test func onlyTheMainAppWrites() {
        let agent = AgentIdentity.bundleIdentifier(for: UUID())
        for identifier in [agent, nil, "", "com.cybokron.dockgroups.cli", "com.cybokron.dockgroups.core-tests"] {
            #expect(WidgetSnapshotWriter(bundleIdentifier: identifier, fileURL: URL(filePath: "/tmp/x.json")) == nil, "\(identifier ?? "nil")")
        }
        #expect(WidgetSnapshotWriter(bundleIdentifier: "com.cybokron.dockgroups", fileURL: nil) != nil)
    }

    // MARK: Reading (fail closed)

    @Test func staleAfter24HoursOrMoreThan5MinutesAhead() throws {
        let written = Date(timeIntervalSince1970: 1_800_000_000)
        let data = try WidgetSnapshot(groups: groups(1), activeGroupID: nil, writtenAt: written).encoded()
        func result(after seconds: TimeInterval) -> WidgetSnapshotReader.Result {
            WidgetSnapshotReader.decode(data, now: written.addingTimeInterval(seconds))
        }
        #expect(result(after: 24 * 60 * 60).isUsable)
        #expect(result(after: 24 * 60 * 60 + 1) == .stale)
        #expect(result(after: -5 * 60).isUsable)
        #expect(result(after: -5 * 60 - 1) == .stale)
    }

    @Test func unusableFiles() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let id = UUID().uuidString
        let cases: [String] = [
            "",
            "not json",
            "[]",
            #"{"writtenAt":1800000000,"groups":[]}"#,
            #"{"formatVersion":2,"writtenAt":1800000000,"groups":[]}"#,
            #"{"formatVersion":0,"writtenAt":1800000000,"groups":[]}"#,
            #"{"formatVersion":"1","writtenAt":1800000000,"groups":[]}"#,
            #"{"formatVersion":1,"groups":[{"id":"\#(id)","name":"A"}]}"#,
            #"{"formatVersion":1,"writtenAt":1800000000}"#,
            #"{"formatVersion":1,"writtenAt":1800000000,"groups":{}}"#,
        ]
        for json in cases {
            #expect(WidgetSnapshotReader.decode(Data(json.utf8), now: now) == .unusable, "\(json)")
        }
        let big = Data(#"{"formatVersion":1,"writtenAt":1800000000,"groups":[],"pad":""#.utf8)
            + Data(repeating: UInt8(ascii: "x"), count: WidgetSnapshot.maximumFileSize) + Data(#""}"#.utf8)
        #expect(WidgetSnapshotReader.decode(big, now: now) == .unusable)

        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let url = directory.url.appending(path: "widget-snapshot.json")
        #expect(WidgetSnapshotReader.read(from: url, now: now) == .missing)
        try big.write(to: url)
        #expect(WidgetSnapshotReader.read(from: url, now: now) == .unusable)
    }

    @Test func dropsRowsThatArentUUIDsAndIgnoresUnknownFields() throws {
        let good = UUID()
        let json = #"""
        {"formatVersion":1,"writtenAt":1800000000,"future":true,"activeGroupID":"nope","totalGroups":5,
         "groups":[{"id":"\#(good.uuidString)","name":"Work","emoji":"💼🎉","extra":1},
                   {"id":"../../quit","name":"Bad"},{"id":42,"name":"Number"},{"name":"No id"},
                   {"id":"\#(UUID().uuidString)","name":""},"string row",
                   {"id":"\#(UUID().uuidString)","name":"No emoji","emoji":7}]}
        """#
        let result = WidgetSnapshotReader.decode(Data(json.utf8), now: Date(timeIntervalSince1970: 1_800_000_000))
        guard case .usable(let snapshot) = result else {
            Issue.record("expected usable, got \(result)")
            return
        }
        #expect(snapshot.groups.map(\.name) == ["Work", "No emoji"])
        #expect(snapshot.groups[0].id == good && snapshot.groups[0].emoji == "💼")
        #expect(snapshot.groups[1].emoji == nil)
        #expect(snapshot.activeGroupID == nil)
        #expect(snapshot.totalGroups == 5)
    }

    // MARK: Setting (W1)

    @Test func theSettingIsOnUnlessExplicitlyFalse() throws {
        func decode(_ json: String) throws -> PopupPreferences {
            try JSONDecoder().decode(PopupPreferences.self, from: Data(json.utf8))
        }
        #expect(PopupPreferences().showGroupsInWidgets)
        #expect(try decode("{}").showGroupsInWidgets)
        for value in ["0", "\"false\"", "null", "{}"] {
            #expect(try decode(#"{"showGroupsInWidgets": \#(value)}"#).showGroupsInWidgets, "\(value)")
        }
        #expect(try !decode(#"{"showGroupsInWidgets": false}"#).showGroupsInWidgets)
        let on = String(decoding: try JSONEncoder().encode(PopupPreferences()), as: UTF8.self)
        #expect(!on.contains("showGroupsInWidgets"), "the default isn't written")
        let off = String(decoding: try JSONEncoder().encode(PopupPreferences(showGroupsInWidgets: false)), as: UTF8.self)
        #expect(off.contains(#""showGroupsInWidgets":false"#))
    }

    @Test func backupsDontCarryTheSetting() throws {
        let backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences(showGroupsInWidgets: false))
        #expect(!String(decoding: try backup.encoded(), as: UTF8.self).contains("showGroupsInWidgets"))
        var object = try #require(try JSONSerialization.jsonObject(with: try backup.encoded()) as? [String: Any])
        var preferences = try #require(object["preferences"] as? [String: Any])
        preferences["showGroupsInWidgets"] = false
        object["preferences"] = preferences
        let crafted = try JSONSerialization.data(withJSONObject: object)
        #expect(try SettingsBackup.decode(from: crafted).preferences.showGroupsInWidgets)
        let configuration = AgentConfiguration(group: DockGroup(name: "G"), preferences: PopupPreferences(showGroupsInWidgets: false))
        #expect(configuration.preferences.showGroupsInWidgets)
    }

    @Test func restoringABackupKeepsThisMacsSetting() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let groups = GroupStore(persistence: JSONFileGroupPersistence(fileURL: directory.url.appending(path: "groups.json")), saveDelay: .zero)
        let preferences = PreferencesStore(persistence: JSONFilePreferencesPersistence(fileURL: directory.url.appending(path: "preferences.json")), saveDelay: .zero)
        preferences.update { $0.showGroupsInWidgets = false }
        try SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences()).restore(to: groups, preferences: preferences)
        #expect(!preferences.preferences.showGroupsInWidgets)

        preferences.update { $0.showGroupsInWidgets = true }
        var backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences())
        backup.preferences.showGroupsInWidgets = false // set behind the initializer's back
        try backup.restore(to: groups, preferences: preferences)
        #expect(preferences.preferences.showGroupsInWidgets)
    }

    // MARK: Reloading the widgets

    @Test func widgetsReloadAfterEachWriteOnly() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        let list = groups(2)
        rig.writer.start(groups: list, isEnabled: true)
        #expect(rig.reloads.count == 1, "the launch write")
        rig.writer.update(groups: list, activeGroupID: nil)
        rig.scheduler.fire(debounce)
        #expect(rig.reloads.count == 1, "unchanged content: no write, no reload")
        rig.writer.update(groups: list, activeGroupID: list[0].id)
        #expect(rig.reloads.count == 1, "nothing before the debounce")
        rig.scheduler.fire(debounce)
        #expect(rig.reloads.count == 2)
        rig.scheduler.fire(heartbeat)
        #expect(rig.reloads.count == 3, "the six-hour refresh rewrites and reloads")
        rig.writer.stop()
        #expect(rig.reloads.count == 4, "quitting clears the current group")
    }

    @Test func widgetsReloadWhenTheFileIsRemovedOnly() throws {
        let rig = try Rig()
        defer { rig.directory.remove() }
        rig.writer.start(groups: groups(1), isEnabled: true)
        rig.writer.setEnabled(false)
        #expect(!rig.fileExists)
        #expect(rig.reloads.count == 2, "the widget stops showing the names at once")
        rig.writer.stop()
        #expect(rig.reloads.count == 2)

        let off = try Rig()
        defer { off.directory.remove() }
        off.writer.start(groups: groups(1), isEnabled: false)
        #expect(off.reloads.count == 0, "no file was there to remove")
    }

    @Test func noReloadWithoutAContainerOrAfterAFailedWrite() throws {
        let unavailable = try Rig(available: false)
        defer { unavailable.directory.remove() }
        unavailable.writer.start(groups: groups(2), isEnabled: true)
        unavailable.writer.setEnabled(false)
        unavailable.writer.setEnabled(true)
        #expect(unavailable.reloads.count == 0)

        let blocked = try Rig()
        defer { blocked.directory.remove() }
        // A file where the container folder should be: the write fails.
        try Data("x".utf8).write(to: blocked.fileURL.deletingLastPathComponent())
        blocked.writer.start(groups: groups(1), isEnabled: true)
        #expect(blocked.writer.lastProblem == .writeFailed)
        #expect(blocked.reloads.count == 0)
    }

    // MARK: Location

    @Test func onlyTheGroupsOwnTeamMayUseIt() {
        let group = WidgetSnapshotLocation.appGroupIdentifier
        #expect(WidgetSnapshotLocation.isSignedByTeam(of: group, teamIdentifier: "GJ3Y762WQ9"))
        #expect(!WidgetSnapshotLocation.isSignedByTeam(of: group, teamIdentifier: nil), "ad hoc")
        #expect(!WidgetSnapshotLocation.isSignedByTeam(of: group, teamIdentifier: ""))
        #expect(!WidgetSnapshotLocation.isSignedByTeam(of: group, teamIdentifier: "ABCDE12345"))
        #expect(!WidgetSnapshotLocation.isSignedByTeam(of: group, teamIdentifier: "GJ3Y762WQ"), "a prefix of the team isn't the team")
        #expect(!WidgetSnapshotLocation.isSignedByTeam(of: "group.com.cybokron.dockgroups", teamIdentifier: "GJ3Y762WQ9"))
    }

    // MARK: What the widget shows

    @Test func fallbacksShowOnlyOpenDockGroups() {
        for result: WidgetSnapshotReader.Result in [.unavailable, .missing, .stale, .unusable] {
            for size in WidgetDisplay.Size.allCases {
                #expect(WidgetDisplay(result, size: size) == .openApp, "\(result) \(size)")
            }
        }
        let empty = WidgetSnapshot(writtenAt: Date(), activeGroupID: nil, groups: [], totalGroups: 0)
        #expect(WidgetDisplay(.usable(empty), size: .medium) == .noGroups)
        let dropped = WidgetSnapshot(writtenAt: Date(), activeGroupID: nil, groups: [], totalGroups: 3)
        #expect(WidgetDisplay(.usable(dropped), size: .large) == .openApp, "every row was unreadable")
    }

    @Test func smallShowsTheCurrentGroupOrTheFirst() {
        let list = groups(3)
        let none = WidgetSnapshot(groups: list, activeGroupID: nil, writtenAt: Date())
        #expect(WidgetDisplay(.usable(none), size: .small)
            == .groups([WidgetDisplay.Row(id: list[0].id, name: "Group 0", emoji: "🧪", isCurrent: false)], moreCount: 0))
        let current = WidgetSnapshot(groups: list, activeGroupID: list[2].id, writtenAt: Date())
        #expect(WidgetDisplay(.usable(current), size: .small)
            == .groups([WidgetDisplay.Row(id: list[2].id, name: "Group 2", emoji: "🧪", isCurrent: true)], moreCount: 0))
    }

    @Test func mediumShowsFourAndLargeTenThenTheRest() {
        let list = groups(30)
        let snapshot = WidgetSnapshot(groups: list, activeGroupID: list[1].id, writtenAt: Date())
        guard case .groups(let medium, let mediumMore) = WidgetDisplay(.usable(snapshot), size: .medium),
              case .groups(let large, let largeMore) = WidgetDisplay(.usable(snapshot), size: .large)
        else {
            Issue.record("expected groups")
            return
        }
        #expect(medium.map(\.id) == list.prefix(4).map(\.id))
        #expect(medium.map(\.isCurrent) == [false, true, false, false])
        #expect(mediumMore == 0, "only the large widget says how many more")
        #expect(large.map(\.id) == list.prefix(10).map(\.id))
        #expect(largeMore == 20, "counted from all groups, not only the 24 in the file")

        let few = WidgetSnapshot(groups: groups(3), activeGroupID: nil, writtenAt: Date())
        guard case .groups(let all, let none) = WidgetDisplay(.usable(few), size: .large) else {
            Issue.record("expected groups")
            return
        }
        #expect(all.count == 3 && none == 0)
        #expect(WidgetDisplay.Size.allCases.map(\.limit) == [1, 4, 10])
    }

    // MARK: Diagnostics

    @Test func diagnosticsLineHasCountsOnly() {
        func line(_ preferences: PopupPreferences, _ count: Int) -> String {
            let info = DiagnosticsInfo(
                app: .init(version: "1.0", build: "1", path: "/Applications/Cybokron Dock Groups.app"),
                system: .init(macOSVersion: "15", hardwareModel: "Mac", architecture: "arm64"),
                isAccessibilityTrusted: true,
                isStatusItemShown: true,
                preferences: preferences,
                updates: .init(lastCheckDate: nil, lastResult: "none"),
                groups: [],
                widgetGroupCount: count,
                recentErrors: []
            )
            return DiagnosticsReport.describeWidgetData(in: info)
        }
        #expect(line(PopupPreferences(), 7) == "Widget data: on (7 groups)")
        #expect(line(PopupPreferences(), 1) == "Widget data: on (1 group)")
        #expect(line(PopupPreferences(showGroupsInWidgets: false), 7) == "Widget data: off (0 groups)")
        let info = DiagnosticsInfo(
            app: .init(version: "1.0", build: "1", path: "/Applications/Cybokron Dock Groups.app"),
            system: .init(macOSVersion: "15", hardwareModel: "Mac", architecture: "arm64"),
            isAccessibilityTrusted: true,
            isStatusItemShown: true,
            preferences: PopupPreferences(),
            updates: .init(lastCheckDate: nil, lastResult: "none"),
            groups: [],
            widgetGroupCount: 3,
            recentErrors: []
        )
        #expect(DiagnosticsReport.text(for: info).contains("\nWidget data: on (3 groups)\n"))
    }
}

private extension WidgetSnapshotReader.Result {
    var isUsable: Bool {
        if case .usable = self { return true }
        return false
    }
}
