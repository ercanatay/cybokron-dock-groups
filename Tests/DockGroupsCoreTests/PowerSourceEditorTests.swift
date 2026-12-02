import Foundation
import Testing
@testable import DockGroupsCore

/// The power source trigger in the editor and on its rows (`docs/design/power-source-trigger.md`
/// slice 2), and end to end from the watcher through the coordinator.
@Suite("Triggers: power source editor and wiring")
@MainActor
struct PowerSourceEditorTests {
    private let work = TriggerRig.work
    private static let onBattery = TriggerEvent.condition(.powerSource(.battery), edge: .starts)
    private static let onAdapter = TriggerEvent.condition(.powerSource(.adapter), edge: .starts)
    private static let en = Locale(identifier: "en_US")

    // MARK: - What the editor offers

    @Test func bothEventsAreOfferedOnlyWithABattery() {
        let withBattery = TriggerDraft.When.offered(hasInternalBattery: true)
        let without = TriggerDraft.When.offered(hasInternalBattery: false)
        #expect(withBattery.contains(.change(.onBattery)) && withBattery.contains(.change(.onAdapter)))
        #expect(!without.contains(.change(.onBattery)) && !without.contains(.change(.onAdapter)))
        #expect(without.allSatisfy { $0.change?.isAboutPower != true })
        // Nothing else differs, and the order is kept.
        #expect(without == withBattery.filter { $0.change?.isAboutPower != true })
        #expect(withBattery == TriggerDraft.When.offered)
        #expect(Set(withBattery).count == withBattery.count)
    }

    @Test func powerChangesAreStartsAndNeitherDisplaysNorLocation() {
        for change in [TriggerDraft.Change.onBattery, .onAdapter] {
            #expect(change.edge == .starts)
            #expect(change.isAboutPower)
            #expect(!change.isAboutDisplays)
            #expect(!change.needsLocation)
        }
        #expect(TriggerDraft.Change.allCases.filter(\.isAboutPower) == [.onBattery, .onAdapter])
    }

    // MARK: - Choosing and saving

    @Test func choosingAnEventMakesItsTriggerAndItReadsBack() throws {
        let calendar = TriggerTime.calendar()
        for (change, event) in [(TriggerDraft.Change.onBattery, Self.onBattery), (.onAdapter, Self.onAdapter)] {
            var draft = TriggerDraft(calendar: calendar)
            draft.setChange(change)
            #expect(draft.event == event)
            #expect(draft.allowedActions == TriggerAction.allCases)
            #expect(draft.canFinishWhenEventEnds, "a Start on a power source can finish when it ends")
            #expect(!draft.canCatchUp)
            draft.finishesWhenEventEnds = true
            draft.delayText = "120"
            #expect(draft.isValid)
            let trigger = draft.trigger(groupID: work.id)
            #expect(trigger.event == event)
            #expect(trigger.action == .start && trigger.runMode == .notice)
            #expect(trigger.delaySeconds == 120 && trigger.finishesWhenEventEnds)
            #expect(trigger.canRun && trigger.problem == nil)
            // Saved and read back, then opened in the editor again: the same trigger.
            let read = try JSONDecoder().decode(GroupTrigger.self, from: JSONEncoder().encode(trigger))
            #expect(read == trigger)
            let reopened = try #require(TriggerDraft(editing: read, calendar: calendar))
            #expect(reopened.when == .change(change))
            #expect(reopened.trigger(groupID: work.id, replacing: read) == read)
            #expect(TriggerDraft.canEdit(read, hasInternalBattery: true, calendar: calendar))
            #expect(!TriggerDraft.canEdit(read, hasInternalBattery: false, calendar: calendar), "no battery: off or remove only")
        }
    }

    @Test func everyActionAndRunModeCanBeChosen() {
        var draft = TriggerDraft(calendar: TriggerTime.calendar())
        draft.setChange(.onAdapter)
        for action in TriggerAction.allCases {
            draft.setAction(action)
            #expect(draft.action == action)
            #expect(draft.isValid)
        }
        draft.setAction(.showPopup)
        #expect(draft.allowedRunModes == [.immediately])
        draft.setAction(.openAll)
        #expect(draft.runMode == .notice)
        // Finish when it ends is for a Start only.
        #expect(!draft.canFinishWhenEventEnds)
    }

    // MARK: - Rows

    @Test func rowSummariesNameThePowerSource() {
        let calendar = TriggerTime.calendar()
        #expect(TriggerDescriptions.event(Self.onBattery, appName: "", calendar: calendar, locale: Self.en) == "When on battery power")
        #expect(TriggerDescriptions.event(Self.onAdapter, appName: "", calendar: calendar, locale: Self.en) == "When on the power adapter")
        let rule = GroupTrigger(groupID: work.id, event: Self.onBattery, action: .start)
        #expect(TriggerDescriptions.summary(rule, appName: "", calendar: calendar, locale: Self.en).hasPrefix("When on battery power"))
    }

    @Test func anEndOrAnUnknownSourceCantRunNorBeEdited() throws {
        let calendar = TriggerTime.calendar()
        let ends = GroupTrigger(groupID: work.id, event: .condition(.powerSource(.battery), edge: .ends), action: .start)
        #expect(!ends.isRunnable && !ends.canRun)
        #expect(ends.problem == "Can't run: fix or remove it.")
        #expect(TriggerDraft(editing: ends, calendar: calendar) == nil)
        #expect(!TriggerDraft.canEdit(ends, hasInternalBattery: true, calendar: calendar))

        let json = #"{"id":"7A1660E0-0000-4000-8000-0000000000C1","groupID":"\#(work.id.uuidString)","enabled":true,"event":{"kind":"condition","condition":{"kind":"powerSource","source":"ups"},"edge":"starts"},"action":"start","runMode":"notice"}"#
        let unknown = try JSONDecoder().decode(GroupTrigger.self, from: Data(json.utf8))
        #expect(unknown.event.isUnsupported && !unknown.canRun)
        #expect(unknown.problem == "Made by a newer version of Cybokron Dock Groups: it doesn't run here.")
        #expect(!TriggerDraft.canEdit(unknown, hasInternalBattery: true, calendar: calendar))
    }

    @Test func theRowStatusSaysWhyItWaits() {
        let noBattery = "This Mac has no battery: this trigger doesn't run here."
        let unknown = "Waiting: the power source can't be read."
        #expect(TriggerDescriptions.powerSourceStatus(hasInternalBattery: false, status: .idle) == noBattery)
        #expect(TriggerDescriptions.powerSourceStatus(hasInternalBattery: true, status: .noBattery) == noBattery)
        #expect(TriggerDescriptions.powerSourceStatus(hasInternalBattery: true, status: .settled(.unknown)) == unknown)
        #expect(TriggerDescriptions.powerSourceStatus(hasInternalBattery: true, status: .notWatched(status: 3)) == unknown)
        for status in [PowerSourceStatus.idle, .waiting, .settled(.battery), .settled(.adapter)] {
            #expect(TriggerDescriptions.powerSourceStatus(hasInternalBattery: true, status: status) == nil)
        }
    }

    @Test func theWatcherTellsWhenItsStatusChanges() async {
        let monitor = FakePowerSourceMonitor()
        monitor.reading = .unknown
        let sleeper = FakeSleeper()
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { _ in }
        var told = 0
        watcher.onStatusChange = { told += 1 }
        watcher.start()
        #expect(told == 1, "idle → waiting")
        await settle { sleeper.sleepingCount > 0 }
        sleeper.wakeAll()
        await settle { watcher.status == .settled(.unknown) }
        #expect(told == 2)
        watcher.stop()
        #expect(told == 3)
        watcher.stop()
        #expect(told == 3, "unchanged: not told")
    }

    // MARK: - End to end: watcher → coordinator

    /// A watcher on `monitor` sending to `rig`'s coordinator, started with `initial` as its
    /// baseline (nothing fires for it).
    private func wired(_ rig: TriggerRig, _ monitor: FakePowerSourceMonitor, initial: PowerReading) async -> (PowerSourceWatcher, FakeSleeper) {
        monitor.reading = initial
        let sleeper = FakeSleeper()
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { [weak rig] in rig?.coordinator.receive($0) }
        watcher.start()
        await settleReading(sleeper, watcher, initial)
        return (watcher, sleeper)
    }

    /// The power source changes to `reading`, and 30 seconds pass without another change.
    private func plug(_ monitor: FakePowerSourceMonitor, _ reading: PowerReading, _ sleeper: FakeSleeper, _ watcher: PowerSourceWatcher) async {
        monitor.post(reading)
        await settleReading(sleeper, watcher, reading)
    }

    private func settleReading(_ sleeper: FakeSleeper, _ watcher: PowerSourceWatcher, _ reading: PowerReading) async {
        await settle { sleeper.sleepingCount > 0 }
        #expect(sleeper.requested.last == 30)
        sleeper.wakeAll()
        await settle { watcher.status == .settled(reading) }
    }

    @Test(arguments: [
        (TriggerAction.start, TriggerRunMode.notice, "start:Work:automation"),
        (.openAll, .notice, "openAll:Work"),
        (.showPopup, .immediately, "popup:Work"),
    ])
    func batteryToAdapterRunsTheAction(action: TriggerAction, runMode: TriggerRunMode, call: String) async {
        let onAdapter = GroupTrigger.on(Self.onAdapter, group: work, action: action, runMode: runMode)
        let onBattery = GroupTrigger.on(Self.onBattery, group: work, action: action, runMode: runMode)
        let rig = TriggerRig([onAdapter, onBattery])
        let monitor = FakePowerSourceMonitor()
        let (watcher, sleeper) = await wired(rig, monitor, initial: .battery)
        await rig.settleDown()
        #expect(rig.handler.calls.isEmpty, "the first reading is a baseline")

        await plug(monitor, .adapter, sleeper, watcher)
        await rig.settleDown()
        #expect(rig.handler.calls == [call])
        #expect(rig.outcome(onAdapter) == .ran(action))
        #expect(rig.outcome(onBattery) == nil)
        // A notice for Start and Open All; Show the Popup is its own notice.
        #expect(rig.presenter.shown.count == (runMode == .notice ? 1 : 0))
        // Nothing a trigger does quits or closes: Start runs as automation, nothing finishes.
        #expect(!rig.handler.calls.contains { $0.hasPrefix("finish") })
        watcher.stop()
    }

    @Test func unpluggingAndPluggingBackWithinTheSettleRunsNothing() async {
        let trigger = GroupTrigger.on(Self.onBattery, group: work, action: .openAll)
        let rig = TriggerRig([trigger])
        let monitor = FakePowerSourceMonitor()
        let (watcher, sleeper) = await wired(rig, monitor, initial: .adapter)
        monitor.post(.battery)
        await settle { sleeper.requested.count == 2 }
        monitor.post(.adapter)
        await settle { sleeper.requested.count == 3 }
        sleeper.wakeAll()
        await settle { monitor.reads == 2 }
        await rig.settleDown()
        #expect(rig.handler.calls.isEmpty)
        #expect(monitor.reads == 2, "one baseline, one read after the last notification")
        watcher.stop()
    }

    /// Lets the coordinator's settle end — not the delays — until the firing waits for its delay.
    private func accept(_ rig: TriggerRig) async {
        let settleSeconds = Int(TriggerCoordinator.settleInterval.components.seconds)
        var tries = 0
        while rig.coordinator.delayedUntil.isEmpty, !rig.coordinator.isIdle, tries < 1_000 {
            rig.sleeper.wake(upTo: settleSeconds)
            await Task.yield()
            tries += 1
        }
    }

    private func pass(_ seconds: Int, _ rig: TriggerRig) async {
        rig.clock.advance(TimeInterval(seconds))
        var tries = 0
        while !rig.coordinator.isIdle, tries < 1_000 {
            rig.sleeper.wake(upTo: seconds)
            await Task.yield()
            tries += 1
        }
    }

    @Test func theDelayIsWaitedBeforeTheAction() async {
        var trigger = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        trigger.delaySeconds = 120
        let rig = TriggerRig([trigger])
        let monitor = FakePowerSourceMonitor()
        let (watcher, sleeper) = await wired(rig, monitor, initial: .adapter)
        await plug(monitor, .battery, sleeper, watcher)
        await accept(rig)
        let due = rig.coordinator.delayedUntil[trigger.id]
        #expect(due == rig.clock.now.addingTimeInterval(120))
        #expect(rig.handler.calls.isEmpty, "nothing before the delay ends")
        await pass(120, rig)
        #expect(rig.handler.calls == ["start:Work:automation"])
        watcher.stop()
    }

    @Test func pluggingBackDuringTheDelayCancelsIt() async {
        var trigger = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        trigger.delaySeconds = 300
        let rig = TriggerRig([trigger])
        let monitor = FakePowerSourceMonitor()
        let (watcher, sleeper) = await wired(rig, monitor, initial: .adapter)
        await plug(monitor, .battery, sleeper, watcher)
        await accept(rig)
        #expect(rig.coordinator.delayedUntil[trigger.id] != nil)
        rig.clock.advance(100)
        await plug(monitor, .adapter, sleeper, watcher)
        #expect(rig.coordinator.delayedUntil.isEmpty)
        #expect(rig.outcome(trigger) == .skipped(.cancelledBeforeRun))
        await pass(300, rig)
        #expect(rig.handler.calls.isEmpty)
        watcher.stop()
    }

    // MARK: - Other triggers unchanged

    @Test func otherEventsAreOfferedAndReadAsBefore() throws {
        let calendar = TriggerTime.calendar()
        let others = TriggerDraft.When.offered(hasInternalBattery: false)
        #expect(others.count == TriggerDraft.When.offered.count - 2)
        for when in others {
            var draft = TriggerDraft(calendar: calendar)
            draft.setWhen(when)
            if case .application = when { continue }
            let trigger = draft.trigger(groupID: work.id)
            let reopened = try #require(TriggerDraft(editing: trigger, calendar: calendar))
            #expect(reopened.when == when)
            // Without a battery every other event can still be edited.
            #expect(TriggerDraft.canEdit(trigger, hasInternalBattery: false, calendar: calendar))
        }
        let ethernet = GroupTrigger(groupID: work.id, event: .condition(.ethernet, edge: .starts), action: .start)
        #expect(TriggerDraft.canEdit(ethernet, hasInternalBattery: false, calendar: calendar))
        #expect(TriggerSourceNeeds.of(rules: [ethernet], activeGroups: [work.id], hasInternalBattery: true) == .ethernet)
    }
}
