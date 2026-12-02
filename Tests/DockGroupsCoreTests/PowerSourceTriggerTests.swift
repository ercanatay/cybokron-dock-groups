import Foundation
import Testing
@testable import DockGroupsCore

/// A power source IOKit would report, for `PowerSourceWatcher`: its reading and battery are set by
/// the test, and `post()` stands for `kIOPSNotifyPowerSource`.
@MainActor
final class FakePowerSourceMonitor: PowerSourceMonitoring {
    var hasInternalBattery = true
    var reading: PowerReading = .adapter
    var registrationStatus: UInt32 = 0
    private(set) var reads = 0
    private(set) var starts = 0
    private(set) var stops = 0
    private var onChange: (@MainActor () -> Void)?

    var isRegistered: Bool { onChange != nil }

    func currentReading() -> PowerReading {
        reads += 1
        return reading
    }

    func start(onChange: @escaping @MainActor () -> Void) -> UInt32 {
        starts += 1
        guard registrationStatus == 0 else { return registrationStatus }
        self.onChange = onChange
        return 0
    }

    func stop() {
        stops += 1
        onChange = nil
    }

    /// The power source changed to `reading` (or only a notification, without it).
    func post(_ reading: PowerReading? = nil) {
        if let reading { self.reading = reading }
        onChange?()
    }
}

@Suite("Triggers: power source")
@MainActor
struct PowerSourceTriggerTests {
    private let work = TriggerRig.work
    private let design = TriggerRig.design
    private static let group = UUID(uuidString: "0C0D1E00-0000-4000-8000-0000000000B0")!
    private static let id = UUID(uuidString: "7A1660E0-0000-4000-8000-0000000000B1")!

    private static let onBattery = TriggerEvent.condition(.powerSource(.battery), edge: .starts)
    private static let onAdapter = TriggerEvent.condition(.powerSource(.adapter), edge: .starts)

    // MARK: - Helpers

    private func encoded(_ trigger: GroupTrigger) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(trigger), as: UTF8.self)
    }

    private func decode(_ json: String) throws -> GroupTrigger {
        try JSONDecoder().decode(GroupTrigger.self, from: Data(json.utf8))
    }

    private func saved(event: String, edge: String = "starts") -> String {
        #"{"id":"7A1660E0-0000-4000-8000-0000000000B1","groupID":"0C0D1E00-0000-4000-8000-0000000000B0","enabled":true,"event":{"kind":"condition","condition":"# + event + #","edge":""# + edge + #""},"action":"start","runMode":"notice"}"#
    }

    /// The triggers' firings for each signal in turn, evaluated as the coordinator does.
    private func firings(_ rules: [GroupTrigger], _ signals: [TriggerSignal]) -> [[TriggerFiring]] {
        var state = TriggerState()
        var environment = TriggerEnvironment()
        let groups = Set(rules.map(\.groupID))
        return signals.map { signal in
            let evaluation = TriggerEvaluator.evaluate(signal, rules: rules, state: state, environment: environment, activeGroups: groups, now: TriggerTime.date(2026, 10, 28, 9, 0), calendar: TriggerTime.calendar())
            state = evaluation.state
            environment = evaluation.environment
            return evaluation.firings
        }
    }

    /// Starts `watcher` and lets its settle wait begin.
    private func started(_ watcher: PowerSourceWatcher, _ sleeper: FakeSleeper) async {
        watcher.start()
        await settle { sleeper.sleepingCount > 0 }
    }

    /// Ends every settle wait (as 30 seconds without a notification would) and lets the reading go out.
    private func settleWaits(_ sleeper: FakeSleeper) async {
        await Task.yield()
        sleeper.wakeAll()
        for _ in 0..<20 { await Task.yield() }
    }

    // MARK: - Model and triggers.json

    @Test func bothEventsRoundTripAsTheSpecShowsThem() throws {
        for (event, source) in [(Self.onBattery, "battery"), (Self.onAdapter, "adapter")] {
            let trigger = GroupTrigger(id: Self.id, groupID: Self.group, event: event, action: .start, finishesWhenEventEnds: true)
            let text = try encoded(trigger)
            #expect(text.contains(#""condition":{"kind":"powerSource","source":""# + source + #""}"#))
            #expect(text.contains(#""edge":"starts""#))
            let read = try decode(text)
            #expect(read == trigger)
            #expect(read.canRun && read.finishesWhenEventEnds)
            #expect(read.event.allowedActions == TriggerAction.allCases)
            #expect(read.event.kindName == "powerSource")
            #expect(read.event.isEdge && !read.event.needsLocation)
        }
    }

    @Test func onlyTheStartIsAnEventTheEndIsKeptButCantRun() throws {
        let trigger = try decode(saved(event: #"{"kind":"powerSource","source":"battery"}"#, edge: "ends"))
        #expect(trigger.event == .condition(.powerSource(.battery), edge: .ends))
        #expect(!trigger.event.isValid && !trigger.isRunnable && !trigger.canRun)
        #expect(trigger.problem == "Can't run: fix or remove it.")
        // Written back as read.
        #expect(try encoded(trigger).contains(#""edge":"ends""#))
        #expect(try decode(encoded(trigger)) == trigger)
        #expect(TriggerCondition.powerSource(.adapter).allows(.starts))
        #expect(!TriggerCondition.powerSource(.adapter).allows(.ends))
        #expect(TriggerCondition.ethernet.allows(.ends))
    }

    @Test(arguments: [
        #"{"kind":"powerSource","source":"ups"}"#,
        #"{"kind":"powerSource","source":"Battery"}"#,
        #"{"kind":"powerSource"}"#,
        #"{"kind":"powerSource","source":1}"#,
        #"{"kind":"powerSource","source":null}"#,
        #"{"kind":"powerSource","source":["battery"]}"#,
    ])
    func anUnknownSourceIsUnsupportedKeptAndNeverRuns(condition: String) throws {
        let json = saved(event: condition)
        let trigger = try decode(json)
        guard case .unsupported(let raw) = trigger.event else {
            Issue.record("not unsupported: \(trigger.event)")
            return
        }
        let rawCondition = try JSONDecoder().decode(JSONValue.self, from: Data(condition.utf8))
        #expect(raw["condition"] == rawCondition)
        #expect(!trigger.canRun && trigger.isEnabled)
        #expect(trigger.problem == "Made by a newer version of Cybokron Dock Groups: it doesn't run here.")
        // Written back unchanged.
        let first = try encoded(trigger)
        #expect(try decode(first) == trigger)
        #expect(try encoded(decode(first)) == first)
        let writtenEvent = try JSONDecoder().decode(JSONValue.self, from: Data(first.utf8))["event"]
        let readEvent = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))["event"]
        #expect(writtenEvent == readEvent)
    }

    @Test func extraFieldsInThePowerConditionAreIgnored() throws {
        let trigger = try decode(saved(event: #"{"kind":"powerSource","source":"adapter","percent":20}"#))
        #expect(trigger.event == Self.onAdapter)
        #expect(trigger.canRun)
        #expect(!(try encoded(trigger)).contains("percent"))
    }

    @Test func theFileKeepsUnknownSourcesAndOtherTriggersUnchanged() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let url = directory.url.appending(path: "triggers.json")
        let unknownID = "7A1660E0-0000-4000-8000-0000000000B2"
        let file = #"""
        {"formatVersion": 1, "triggers": [
          {"id": "7A1660E0-0000-4000-8000-0000000000B1", "groupID": "0C0D1E00-0000-4000-8000-0000000000B0", "enabled": true,
           "event": {"kind": "condition", "condition": {"kind": "powerSource", "source": "battery"}, "edge": "starts"},
           "action": "start", "runMode": "notice", "finishesWhenEventEnds": true, "delaySeconds": 120},
          {"id": "\#(unknownID)", "groupID": "0C0D1E00-0000-4000-8000-0000000000B0", "enabled": true,
           "event": {"kind": "condition", "condition": {"kind": "powerSource", "source": "lowPowerMode"}, "edge": "starts"},
           "action": "openAll", "runMode": "notice"},
          {"id": "7A1660E0-0000-4000-8000-0000000000B3", "groupID": "0C0D1E00-0000-4000-8000-0000000000B0", "enabled": true,
           "event": {"kind": "condition", "condition": {"kind": "ethernet"}, "edge": "ends"},
           "action": "finish", "runMode": "immediately"},
          {"id": "7A1660E0-0000-4000-8000-0000000000B4", "groupID": "0C0D1E00-0000-4000-8000-0000000000B0", "enabled": false,
           "event": {"kind": "login"}, "action": "openAll", "runMode": "notice"}
        ]}
        """#
        try Data(file.utf8).write(to: url)
        let persistence = JSONFileTriggerPersistence(fileURL: url)
        let triggers = try persistence.loadTriggers()
        #expect(triggers.count == 4)
        #expect(triggers[0].event == Self.onBattery && triggers[0].canRun && triggers[0].delaySeconds == 120 && triggers[0].finishesWhenEventEnds)
        #expect(triggers[1].event.isUnsupported && !triggers[1].canRun)
        #expect(triggers[2].event == .condition(.ethernet, edge: .ends) && triggers[2].canRun)
        #expect(triggers[3].event == .login && !triggers[3].isEnabled)

        try persistence.saveTriggers(triggers)
        let written = try String(contentsOf: url, encoding: .utf8)
        #expect(written.contains(#""formatVersion" : 1"#))
        #expect(written.contains("lowPowerMode"))
        #expect(try persistence.loadTriggers() == triggers)
    }

    @Test func aSummaryAndASymbolNameNothingPrivate() {
        let trigger = GroupTrigger(groupID: Self.group, event: Self.onBattery, action: .start)
        #expect(trigger.event.kindName == "powerSource")
        // Its own words come with the editor (slice 2).
        #expect(TriggerDescriptions.event(trigger.event, appName: "", calendar: TriggerTime.calendar(), locale: Locale(identifier: "en_US")) == "A trigger made by a newer version")
        // The editor doesn't offer it yet.
        #expect(TriggerDraft(editing: trigger, calendar: TriggerTime.calendar()) == nil)
    }

    // MARK: - Readings

    @Test func providingTypesMapToReadings() {
        #expect(PowerReading(providingType: "AC Power") == .adapter)
        #expect(PowerReading(providingType: "Battery Power") == .battery)
        #expect(PowerReading(providingType: "UPS Power") == .unknown)
        #expect(PowerReading(providingType: nil) == .unknown)
        #expect(PowerReading(providingType: "") == .unknown)
        #expect(PowerReading(providingType: "ac power") == .unknown)
        #expect([PowerReading.unknown, .battery, .adapter].map(\.diagnosticsDescription) == ["unknown", "battery", "adapter"])
    }

    @Test func aPowerReadingConcernsOnlyPowerConditions() {
        #expect(TriggerCondition.powerSource(.battery).reading(in: .power(.battery)) == .value(1))
        #expect(TriggerCondition.powerSource(.battery).reading(in: .power(.adapter)) == .value(0))
        #expect(TriggerCondition.powerSource(.adapter).reading(in: .power(.adapter)) == .value(1))
        #expect(TriggerCondition.powerSource(.adapter).reading(in: .power(.unknown)) == .unknown)
        #expect(TriggerCondition.powerSource(.adapter).reading(in: .network(NetworkReading(usesEthernet: true))) == .notConcerned)
        #expect(TriggerCondition.ethernet.reading(in: .power(.adapter)) == .notConcerned)
        #expect(TriggerCondition.display(.anyExternal).reading(in: .power(.battery)) == .notConcerned)
    }

    // MARK: - Edges

    @Test func switchingFiresTheMatchingEventOnly() {
        let battery = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        let adapter = GroupTrigger.on(Self.onAdapter, group: design, action: .openAll)
        let result = firings([battery, adapter], [.power(.adapter), .power(.battery), .power(.adapter)])
        // The first reading is a baseline.
        #expect(result[0].isEmpty)
        #expect(result[1].map(\.triggerID) == [battery.id])
        #expect(result[2].map(\.triggerID) == [adapter.id])
    }

    @Test func theSameReadingAgainFiresNothing() {
        let battery = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        let result = firings([battery], [.power(.adapter), .power(.adapter), .power(.battery), .power(.battery), .power(.battery)])
        #expect(result.map(\.count) == [0, 0, 1, 0, 0])
    }

    @Test func unknownMakesNoEdgeAndKeepsTheLastKnownReading() {
        let battery = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        let adapter = GroupTrigger.on(Self.onAdapter, group: design, action: .start)
        // Unknown first: still no baseline. Unknown between two equal readings: no edge.
        var result = firings([battery, adapter], [.power(.unknown), .power(.adapter), .power(.unknown), .power(.adapter)])
        #expect(result.allSatisfy { $0.isEmpty })
        // Unknown between two different readings: one edge, at the known reading.
        result = firings([battery, adapter], [.power(.adapter), .power(.unknown), .power(.battery)])
        #expect(result[1].isEmpty)
        #expect(result[2].map(\.triggerID) == [battery.id])
    }

    @Test func finishWhenItEndsFinishesOnTheOtherSource() {
        let battery = GroupTrigger.on(Self.onBattery, group: work, action: .start, finishesWhenEventEnds: true)
        let result = firings([battery], [.power(.adapter), .power(.battery), .power(.adapter)])
        #expect(result[1].map(\.action) == [.start])
        #expect(result[2].map(\.action) == [.finish])
        #expect(result[2].first?.isFinishWhenEnded == true)
    }

    @Test func powerReadingsDontLookAtTimes() {
        // A power reading isn't a clock signal: schedules aren't evaluated with it.
        let schedule = GroupTrigger.on(.schedule(TriggerSchedule(hour: 8, minute: 30, weekdays: TriggerSchedule.everyDay)), group: work, action: .openAll)
        #expect(firings([schedule], [.power(.battery)]).allSatisfy { $0.isEmpty })
    }

    // MARK: - Sources needed

    @Test func onlyAMacWithABatteryNeedsThePowerSource() {
        let battery = GroupTrigger.on(Self.onBattery, group: work)
        let active: Set<DockGroup.ID> = [work.id]
        #expect(TriggerSourceNeeds.of(rules: [battery], activeGroups: active, hasInternalBattery: true) == .power)
        #expect(TriggerSourceNeeds.of(rules: [battery], activeGroups: active, hasInternalBattery: false).isEmpty)
        #expect(TriggerSourceNeeds.of(rules: [battery], activeGroups: active).isEmpty, "no battery unless told")
        var off = battery
        off.isEnabled = false
        #expect(TriggerSourceNeeds.of(rules: [off], activeGroups: active, hasInternalBattery: true).isEmpty)
        #expect(TriggerSourceNeeds.of(rules: [battery], activeGroups: [], hasInternalBattery: true).isEmpty)
        let ends = GroupTrigger(groupID: work.id, event: .condition(.powerSource(.battery), edge: .ends), action: .start)
        #expect(TriggerSourceNeeds.of(rules: [ends], activeGroups: active, hasInternalBattery: true).isEmpty)
        let ethernet = GroupTrigger.on(.condition(.ethernet, edge: .starts), group: work)
        #expect(TriggerSourceNeeds.of(rules: [ethernet, battery], activeGroups: active, hasInternalBattery: true) == [.ethernet, .power])
    }

    // MARK: - The watcher

    @Test func theWatcherReadsOnceAfterTheSettleAndTheFirstIsABaseline() async {
        let monitor = FakePowerSourceMonitor()
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        #expect(watcher.status == .idle)
        await started(watcher, sleeper)
        #expect(watcher.isWatching && monitor.isRegistered)
        #expect(watcher.status == .waiting)
        #expect(sleeper.requested == [30])
        #expect(monitor.reads == 0, "nothing read before the settle")
        await settleWaits(sleeper)
        #expect(sent == [.power(.adapter)])
        #expect(watcher.status == .settled(.adapter))
        // No notification: nothing more is read (no polling).
        await settleWaits(sleeper)
        #expect(monitor.reads == 1)
        #expect(sent.count == 1)
    }

    @Test func notificationsRestartTheSettleAndReadOnce() async {
        let monitor = FakePowerSourceMonitor()
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        await started(watcher, sleeper)
        await settleWaits(sleeper)
        // Notifications at 0, 10 and 25 seconds: every one restarts the wait, one read after the last.
        monitor.post(.battery)
        monitor.post()
        monitor.post()
        await settle { sleeper.sleepingCount == 3 }
        #expect(sleeper.requested == [30, 30, 30, 30])
        await settleWaits(sleeper)
        #expect(monitor.reads == 2)
        #expect(sent == [.power(.adapter), .power(.battery)])
    }

    @Test func unpluggingAndPluggingBackWithinTheSettleFiresNothing() async {
        let battery = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        let adapter = GroupTrigger.on(Self.onAdapter, group: design, action: .start)
        let monitor = FakePowerSourceMonitor()
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        await started(watcher, sleeper)
        await settleWaits(sleeper)
        // Unplugged, then plugged back before 30 seconds passed.
        monitor.post(.battery)
        monitor.post(.adapter)
        await settleWaits(sleeper)
        #expect(sent == [.power(.adapter), .power(.adapter)])
        #expect(firings([battery, adapter], sent).allSatisfy { $0.isEmpty })
        // A flapping cable that ends on the battery: one reading, one edge.
        monitor.post(.battery)
        monitor.post(.adapter)
        monitor.post(.battery)
        await settleWaits(sleeper)
        #expect(sent.last == .power(.battery))
        #expect(firings([battery, adapter], sent).map { $0.map(\.triggerID) } == [[], [], [battery.id]])
    }

    @Test func unknownAndUPSReadingsSendNothingAndTheStatusSaysWhy() async {
        let monitor = FakePowerSourceMonitor()
        monitor.reading = PowerReading(providingType: "UPS Power")
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        await started(watcher, sleeper)
        await settleWaits(sleeper)
        #expect(sent.isEmpty)
        #expect(watcher.status == .settled(.unknown))
        #expect(watcher.status.isUnreadable)
        #expect(watcher.status.diagnosticsDescription == "unknown")
        monitor.post(.adapter)
        await settleWaits(sleeper)
        #expect(sent == [.power(.adapter)])
        #expect(!watcher.status.isUnreadable)
        // A battery that's no longer found: unknown, never "adapter".
        monitor.hasInternalBattery = false
        monitor.post(.adapter)
        await settleWaits(sleeper)
        #expect(sent == [.power(.adapter)])
        #expect(watcher.status == .settled(.unknown))
    }

    @Test func aMacWithoutABatteryWatchesNothing() async {
        let monitor = FakePowerSourceMonitor()
        monitor.hasInternalBattery = false
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        watcher.start()
        await settleWaits(sleeper)
        #expect(!watcher.isWatching && !monitor.isRegistered)
        #expect(monitor.starts == 0 && monitor.reads == 0)
        #expect(sleeper.requested.isEmpty)
        #expect(watcher.status == .noBattery)
        #expect(watcher.status.diagnosticsDescription == "no internal battery")
        #expect(!watcher.status.isUnreadable)
        #expect(sent.isEmpty)
    }

    @Test func aFailedRegistrationWatchesNothingAndPollsNothing() async {
        let monitor = FakePowerSourceMonitor()
        monitor.registrationStatus = 1_000_000
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        watcher.start()
        await settleWaits(sleeper)
        #expect(!watcher.isWatching)
        #expect(watcher.status == .notWatched(status: 1_000_000))
        #expect(watcher.status.isUnreadable)
        #expect(watcher.status.diagnosticsDescription == "not watched (status 1000000)")
        #expect(monitor.reads == 0 && sleeper.requested.isEmpty && sent.isEmpty)
    }

    @Test func sleepCancelsTheWaitAndNotificationsWhileAsleepAreIgnored() async {
        let monitor = FakePowerSourceMonitor()
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        await started(watcher, sleeper)
        await settleWaits(sleeper)
        monitor.post(.battery)
        await settle { sleeper.sleepingCount == 1 }
        watcher.willSleep()
        await settleWaits(sleeper)
        #expect(sent == [.power(.adapter)], "the wait was cancelled by the sleep")
        // A dark wake's notifications: ignored.
        let requested = sleeper.requested.count
        monitor.post(.adapter)
        monitor.post(.battery)
        await settleWaits(sleeper)
        #expect(sleeper.requested.count == requested)
        #expect(monitor.reads == 1)
        #expect(sent == [.power(.adapter)])
    }

    @Test func theWakeReadsOnceAfterTheSettleAndComparesWithBeforeTheSleep() async {
        let battery = GroupTrigger.on(Self.onBattery, group: work, action: .start)
        let monitor = FakePowerSourceMonitor()
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        await started(watcher, sleeper)
        await settleWaits(sleeper)
        // Asleep on the adapter, unplugged and plugged back meanwhile: nothing after the wake.
        watcher.willSleep()
        monitor.post(.battery)
        monitor.post(.adapter)
        watcher.didWake()
        await settle { sleeper.sleepingCount == 1 }
        #expect(monitor.reads == 1, "nothing read before the wake settled")
        await settleWaits(sleeper)
        #expect(monitor.reads == 2)
        #expect(firings([battery], sent).allSatisfy { $0.isEmpty })
        // Asleep on the adapter, woken on the battery: one edge, 30 seconds after the wake.
        watcher.willSleep()
        monitor.post(.battery)
        watcher.didWake()
        await settle { sleeper.sleepingCount == 1 }
        #expect(sleeper.requested.last == 30)
        await settleWaits(sleeper)
        #expect(monitor.reads == 3)
        #expect(sent == [.power(.adapter), .power(.adapter), .power(.battery)])
        #expect(firings([battery], sent).map(\.count) == [0, 0, 1])
    }

    @Test func stoppingForgetsEverything() async {
        let monitor = FakePowerSourceMonitor()
        let sleeper = FakeSleeper()
        var sent: [TriggerSignal] = []
        let watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper) { sent.append($0) }
        await started(watcher, sleeper)
        watcher.stop()
        #expect(!watcher.isWatching && !monitor.isRegistered && monitor.stops == 1)
        #expect(watcher.status == .idle)
        await settleWaits(sleeper)
        #expect(sent.isEmpty && monitor.reads == 0)
        // Stopped twice, or a wake while stopped: nothing.
        watcher.stop()
        watcher.didWake()
        await settleWaits(sleeper)
        #expect(monitor.stops == 1 && sent.isEmpty)
    }

    // MARK: - Delays (P3)

    /// Lets the settle (2 s) end — not the delays — until the firing waits for its delay.
    private func accept(_ rig: TriggerRig) async {
        let settleSeconds = Int(TriggerCoordinator.settleInterval.components.seconds)
        var tries = 0
        while rig.coordinator.delayedUntil.isEmpty, !rig.coordinator.isIdle, tries < 1_000 {
            rig.sleeper.wake(upTo: settleSeconds)
            await Task.yield()
            tries += 1
        }
    }

    /// Moves the clock on by `seconds` and ends the sleeps that long, then waits until nothing is left.
    private func pass(_ seconds: Int, _ rig: TriggerRig) async {
        rig.clock.advance(TimeInterval(seconds))
        var tries = 0
        while !rig.coordinator.isIdle, tries < 1_000 {
            rig.sleeper.wake(upTo: seconds)
            await Task.yield()
            tries += 1
        }
    }

    private func delayed(_ event: TriggerEvent, _ seconds: Int, finishes: Bool = false) -> GroupTrigger {
        var trigger = GroupTrigger.on(event, group: work, action: .start, finishesWhenEventEnds: finishes)
        trigger.delaySeconds = seconds
        return trigger
    }

    @Test func aWaitingPowerTriggerIsCancelledWhenThePowerSourceChangesBack() async {
        let trigger = delayed(Self.onBattery, 300)
        let rig = TriggerRig([trigger])
        rig.coordinator.receive(.power(.adapter))
        rig.coordinator.receive(.power(.battery))
        await accept(rig)
        #expect(rig.coordinator.delayedUntil[trigger.id] != nil)
        // Plugged back in at 100 s: cancelled at once, nothing at 300 s.
        rig.clock.advance(100)
        rig.coordinator.receive(.power(.adapter))
        #expect(rig.coordinator.delayedUntil.isEmpty)
        #expect(rig.outcome(trigger) == .skipped(.cancelledBeforeRun))
        await pass(300, rig)
        #expect(rig.handler.calls.isEmpty)
    }

    @Test func anUnknownReadingDoesntCancelAWaitingPowerTrigger() async {
        let trigger = delayed(Self.onBattery, 300)
        let rig = TriggerRig([trigger])
        rig.coordinator.receive(.power(.adapter))
        rig.coordinator.receive(.power(.battery))
        await accept(rig)
        rig.coordinator.receive(.power(.unknown))
        rig.coordinator.receive(.power(.battery))
        #expect(rig.coordinator.delayedUntil[trigger.id] != nil)
        await pass(300, rig)
        #expect(rig.handler.calls == ["start:Work:automation"])
        #expect(rig.outcome(trigger) == .ran(.start))
    }

    @Test func aPowerSourceStillHeldWhenTheDelayEndsRuns() async {
        let trigger = delayed(Self.onAdapter, 60)
        let rig = TriggerRig([trigger])
        rig.coordinator.receive(.power(.battery))
        rig.coordinator.receive(.power(.adapter))
        await accept(rig)
        await pass(60, rig)
        #expect(rig.handler.calls == ["start:Work:automation"])
    }

    @Test func otherConditionsArentLookedAtWhenTheirDelayEnds() async {
        // P3 is for power sources only in 0.23.0: an Ethernet trigger keeps today's behavior.
        let trigger = delayed(.condition(.ethernet, edge: .starts), 60)
        let rig = TriggerRig([trigger])
        rig.coordinator.receive(.network(NetworkReading(usesEthernet: false)))
        rig.coordinator.receive(.network(NetworkReading(usesEthernet: true)))
        await accept(rig)
        rig.coordinator.receive(.network(NetworkReading(usesEthernet: false)))
        #expect(rig.coordinator.delayedUntil[trigger.id] != nil)
        await pass(60, rig)
        #expect(rig.handler.calls == ["start:Work:automation"])
    }
}
