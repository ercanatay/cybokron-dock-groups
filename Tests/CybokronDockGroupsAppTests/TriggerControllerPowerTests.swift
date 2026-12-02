import Foundation
import Testing
@testable import CybokronDockGroups
@testable import DockGroupsCore

/// The power source in the app: `TriggerController` watches it only while a power source trigger can
/// run on a Mac with a built-in battery, waits for a battery found late, and its rows say why a
/// power source trigger waits; the editor offers the two events only with a battery. A fake IOKit:
/// nothing here reads or posts the real power notifications.
@MainActor
struct TriggerControllerPowerTests {
    private static let noBattery = "This Mac has no battery: this trigger doesn't run here."
    private static let unknown = "Waiting: the power source can't be read."

    private struct Rig {
        let dir: URL
        let groups: GroupStore
        let group: DockGroup
        let store: TriggerStore
        let monitor: PowerMonitor
        let attach: AttachWatch
        let controller: TriggerController
    }

    private func rig(battery: Bool, reading: PowerReading = .adapter, triggers: (DockGroup) -> [GroupTrigger] = { _ in [] }) throws -> Rig {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dg-trigger-power-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let groups = GroupStore(persistence: JSONFileGroupPersistence(fileURL: dir.appendingPathComponent("groups.json")), saveDelay: .zero)
        let group = groups.addGroup(named: "Fixture")
        let store = TriggerStore(persistence: JSONFileTriggerPersistence(fileURL: dir.appendingPathComponent("triggers.json")), saveDelay: .zero)
        for trigger in triggers(group) { _ = store.add(trigger) }
        let state = TriggerStateStore(persistence: JSONFileTriggerStatePersistence(fileURL: dir.appendingPathComponent("state.json")), saveDelay: .zero)
        let monitor = PowerMonitor()
        monitor.hasInternalBattery = battery
        monitor.reading = reading
        let attach = AttachWatch()
        let controller = TriggerController(
            groups: groups, store: store, stateStore: state, loginItem: LoginItem(), locationAccess: LocationAccess(),
            powerMonitor: monitor, powerSleeper: QuickSleeper(), batteryAttach: attach
        )
        controller.start(handler: NoAutomation(), launchedAsLoginItem: false, launchedAt: Date())
        return Rig(dir: dir, groups: groups, group: group, store: store, monitor: monitor, attach: attach, controller: controller)
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(10)
        while !condition() {
            guard clock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }

    private static func power(_ kind: PowerSourceKind, _ group: DockGroup) -> GroupTrigger {
        GroupTrigger(groupID: group.id, event: .condition(.powerSource(kind), edge: .starts), action: .start)
    }

    // MARK: - Needs

    @Test func withABatteryAPowerTriggerStartsAndStopsTheWatch() async throws {
        let r = try rig(battery: true)
        defer { try? FileManager.default.removeItem(at: r.dir) }
        #expect(!r.controller.isWatchingPowerSource, "no power source trigger: nothing watched")
        #expect(r.monitor.starts == 0)
        #expect(!r.controller.isListeningForBattery)

        let trigger = Self.power(.battery, r.group)
        _ = r.store.add(trigger)
        #expect(await eventually { r.controller.isWatchingPowerSource })
        #expect(r.monitor.starts == 1)
        #expect(!r.attach.isListening)

        // Turned off: stopped. Back on: started again.
        _ = r.store.setEnabled(false, forTrigger: trigger.id)
        #expect(await eventually { !r.controller.isWatchingPowerSource })
        #expect(!r.monitor.isRegistered)
        _ = r.store.setEnabled(true, forTrigger: trigger.id)
        #expect(await eventually { r.controller.isWatchingPowerSource })

        // Removed: stopped.
        r.store.delete(trigger.id)
        #expect(await eventually { !r.controller.isWatchingPowerSource })
        #expect(!r.monitor.isRegistered)
        #expect(r.controller.powerSourceStatus == .idle)
    }

    @Test func aPowerTriggerAtLaunchIsWatchedAndOthersDontNeedIt() throws {
        let r = try rig(battery: true) { [Self.power(.adapter, $0), GroupTrigger(groupID: $0.id, event: .condition(.ethernet, edge: .starts), action: .start)] }
        defer { try? FileManager.default.removeItem(at: r.dir) }
        #expect(r.controller.isWatchingPowerSource)
        #expect(r.monitor.starts == 1)

        let other = try rig(battery: true) { [GroupTrigger(groupID: $0.id, event: .condition(.ethernet, edge: .starts), action: .start), GroupTrigger(groupID: $0.id, event: .login, action: .openAll)] }
        defer { try? FileManager.default.removeItem(at: other.dir) }
        #expect(!other.controller.isWatchingPowerSource)
        #expect(other.monitor.starts == 0)
    }

    @Test func withoutABatteryNothingIsWatchedUntilOneIsFound() async throws {
        let r = try rig(battery: false) { [Self.power(.battery, $0)] }
        defer { try? FileManager.default.removeItem(at: r.dir) }
        let trigger = try #require(r.store.triggers.first)
        #expect(!r.controller.isWatchingPowerSource)
        #expect(r.monitor.starts == 0, "no battery at launch: never registered")
        #expect(r.controller.isListeningForBattery && r.attach.isListening)
        #expect(r.controller.statusLine(of: trigger) == Self.noBattery)
        #expect(!r.controller.hasInternalBattery)

        // IOKit finds the battery late (boot): the watch starts, the row no longer says "no battery".
        r.monitor.hasInternalBattery = true
        r.attach.fire()
        #expect(r.controller.hasInternalBattery)
        #expect(r.controller.isWatchingPowerSource)
        #expect(!r.controller.isListeningForBattery && !r.attach.isListening)
        #expect(r.controller.statusLine(of: trigger) != Self.noBattery)
    }

    @Test func withoutABatteryAndWithoutPowerTriggersNothingListens() async throws {
        let r = try rig(battery: false)
        defer { try? FileManager.default.removeItem(at: r.dir) }
        #expect(!r.attach.isListening)
        let trigger = Self.power(.adapter, r.group)
        _ = r.store.add(trigger)
        #expect(await eventually { r.attach.isListening })
        #expect(!r.controller.isWatchingPowerSource)
        r.store.delete(trigger.id)
        #expect(await eventually { !r.attach.isListening })
    }

    @Test func aTurnedOffTriggerOnAMacWithoutABatteryStillSaysWhy() throws {
        // A backup brings it turned off: kept, shown with its reason, never run.
        let r = try rig(battery: false) { group in
            var off = Self.power(.battery, group)
            off.isEnabled = false
            return [off]
        }
        defer { try? FileManager.default.removeItem(at: r.dir) }
        let trigger = try #require(r.store.triggers.first)
        #expect(!r.attach.isListening, "nothing can run: nothing listens")
        #expect(r.controller.statusLine(of: trigger) == Self.noBattery)
    }

    // MARK: - Rows

    @Test func anUnreadablePowerSourceShowsOnTheRow() async throws {
        let r = try rig(battery: true, reading: .unknown) { [Self.power(.adapter, $0)] }
        defer { try? FileManager.default.removeItem(at: r.dir) }
        let trigger = try #require(r.store.triggers.first)
        #expect(await eventually { r.controller.powerSourceStatus == .settled(.unknown) })
        #expect(r.controller.statusLine(of: trigger) == Self.unknown)
        // Readable again: the last-run line.
        r.monitor.reading = .adapter
        r.monitor.post()
        #expect(await eventually { r.controller.powerSourceStatus == .settled(.adapter) })
        #expect(r.controller.statusLine(of: trigger) != Self.unknown)
        #expect(r.controller.statusLine(of: trigger) != Self.noBattery)
    }

    @Test func aFailedRegistrationShowsOnTheRow() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dg-trigger-power-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let groups = GroupStore(persistence: JSONFileGroupPersistence(fileURL: dir.appendingPathComponent("groups.json")), saveDelay: .zero)
        let group = groups.addGroup(named: "Fixture")
        let store = TriggerStore(persistence: JSONFileTriggerPersistence(fileURL: dir.appendingPathComponent("triggers.json")), saveDelay: .zero)
        let trigger = Self.power(.battery, group)
        _ = store.add(trigger)
        let monitor = PowerMonitor()
        monitor.registrationStatus = 7
        let controller = TriggerController(
            groups: groups, store: store, stateStore: TriggerStateStore(persistence: JSONFileTriggerStatePersistence(fileURL: dir.appendingPathComponent("state.json")), saveDelay: .zero),
            loginItem: LoginItem(), locationAccess: LocationAccess(), powerMonitor: monitor, powerSleeper: QuickSleeper(), batteryAttach: AttachWatch()
        )
        controller.start(handler: NoAutomation(), launchedAsLoginItem: false, launchedAt: Date())
        #expect(controller.powerSourceStatus == .notWatched(status: 7))
        #expect(controller.statusLine(of: trigger) == Self.unknown)
    }

    @Test func anEndOnTheRowCantRunAndCantBeEdited() throws {
        let r = try rig(battery: true) { [GroupTrigger(groupID: $0.id, event: .condition(.powerSource(.adapter), edge: .ends), action: .start)] }
        defer { try? FileManager.default.removeItem(at: r.dir) }
        let trigger = try #require(r.store.triggers.first)
        #expect(!r.controller.isWatchingPowerSource, "it can't run: nothing watched")
        #expect(r.controller.statusLine(of: trigger) == "Can't run: fix or remove it.")
        #expect(!TriggerDraft.canEdit(trigger, hasInternalBattery: true, calendar: .autoupdatingCurrent))
    }

    @Test func theRowSymbolsNameThePowerSource() {
        #expect(TriggerRow.symbol(for: .condition(.powerSource(.battery), edge: .starts)) == "battery.100")
        #expect(TriggerRow.symbol(for: .condition(.powerSource(.adapter), edge: .starts)) == "powerplug")
    }

    // MARK: - Editor

    @Test func theEditorOffersBothEventsOnlyWithABattery() {
        let with = TriggerEditorSheet.offeredEvents(hasInternalBattery: true)
        let without = TriggerEditorSheet.offeredEvents(hasInternalBattery: false)
        #expect(with.contains(.change(.onBattery)) && with.contains(.change(.onAdapter)))
        #expect(!without.contains(.change(.onBattery)) && !without.contains(.change(.onAdapter)))
        #expect(Set(with) == Set(TriggerDraft.When.offered))
        #expect(Set(without) == Set(TriggerDraft.When.offered(hasInternalBattery: false)))
        #expect(TriggerEditorSheet.powerChanges(hasInternalBattery: true) == [.change(.onBattery), .change(.onAdapter)])
        #expect(TriggerEditorSheet.powerChanges(hasInternalBattery: false).isEmpty)
        #expect(TriggerEditorSheet.title(of: .change(.onBattery)) == L10n.Triggers.Editor.whenOnBattery)
        #expect(TriggerEditorSheet.title(of: .change(.onAdapter)) == L10n.Triggers.Editor.whenOnAdapter)
        #expect(!L10n.Triggers.Editor.powerHint.isEmpty)
    }

    @Test func openingTheEditorReadsTheBatteryAgain() throws {
        let r = try rig(battery: false) { [Self.power(.battery, $0)] }
        defer { try? FileManager.default.removeItem(at: r.dir) }
        #expect(!r.controller.refreshInternalBattery())
        r.monitor.hasInternalBattery = true
        #expect(r.controller.refreshInternalBattery())
        #expect(r.controller.isWatchingPowerSource)
    }
}

// MARK: - Fakes

@MainActor
private final class PowerMonitor: PowerSourceMonitoring {
    var hasInternalBattery = true
    var reading: PowerReading = .adapter
    var registrationStatus: UInt32 = 0
    private(set) var starts = 0
    private var onChange: (@MainActor () -> Void)?
    var isRegistered: Bool { onChange != nil }

    func currentReading() -> PowerReading { reading }

    func start(onChange: @escaping @MainActor () -> Void) -> UInt32 {
        starts += 1
        guard registrationStatus == 0 else { return registrationStatus }
        self.onChange = onChange
        return 0
    }

    func stop() { onChange = nil }

    func post() { onChange?() }
}

@MainActor
private final class AttachWatch: BatteryAttachWatching {
    private var onAttach: (@MainActor () -> Void)?
    var isListening: Bool { onAttach != nil }

    func start(onAttach: @escaping @MainActor () -> Void) -> Bool {
        if self.onAttach == nil { self.onAttach = onAttach }
        return true
    }

    func stop() { onAttach = nil }

    func fire() { onAttach?() }
}

/// The settle without its 30 seconds.
@MainActor
private final class QuickSleeper: Sleeping {
    func sleep(for duration: Duration) async throws {
        await Task.yield()
        try Task.checkCancellation()
    }
}

@MainActor
private final class NoAutomation: AutomationHandling {
    func group(withID id: DockGroup.ID) -> DockGroup? { nil }
    var currentGroupID: DockGroup.ID? { nil }
    var currentGroupStartTrigger: TransitionTrigger? { nil }
    func startGroup(_ id: DockGroup.ID, trigger: TransitionTrigger) async -> TransitionReport? { nil }
    func finishGroup(_ id: DockGroup.ID, trigger: TransitionTrigger, showsPrevious: Bool) async -> TransitionReport? { nil }
    func openAllItems(of group: DockGroup) async -> LaunchReport { LaunchReport(groupName: group.name, entries: []) }
    func showPopup(of group: DockGroup) {}
}
