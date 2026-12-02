import Foundation
import IOKit.ps
import Testing
@testable import CybokronDockGroups
@testable import DockGroupsCore

/// The IOKit side of the power source: the SDK's constants match the mapping Core tests, and reading
/// this Mac's power source is read-only, never asks anything and never throws. No test posts the
/// real notifications: they would reach every app on this Mac.
@MainActor
struct PowerSourceTests {
    @Test func theSDKConstantsMatchTheCoreMapping() {
        #expect(kIOPMACPowerKey == PowerReading.acPowerType)
        #expect(kIOPMBatteryPowerKey == PowerReading.batteryPowerType)
        #expect(kIOPMUPSPowerKey == PowerReading.upsPowerType)
        #expect(PowerReading(providingType: kIOPMACPowerKey) == .adapter)
        #expect(PowerReading(providingType: kIOPMBatteryPowerKey) == .battery)
        #expect(PowerReading(providingType: kIOPMUPSPowerKey) == .unknown)
        #expect(kIOPSNotifyPowerSource == "com.apple.system.powersources.source")
        #expect(kIOPSInternalBatteryType == "InternalBattery")
    }

    @Test func readingThisMacIsConsistent() {
        // Whatever this Mac is: a Mac without a battery is never "on battery".
        let hasBattery = IOKitPowerSourceMonitor.readHasInternalBattery()
        let reading = IOKitPowerSourceMonitor.readProvidingSource()
        if !hasBattery {
            #expect(reading != .battery)
        }
    }

    @Test func registeringAndCancellingTheNotificationsWorks() {
        let monitor = IOKitPowerSourceMonitor()
        #expect(monitor.start(onChange: {}) == 0)
        monitor.stop()
        monitor.stop()
    }

    @Test func aMacWithoutABatteryStartsNoSource() {
        let fake = FakeMonitor()
        let source = PowerSource(monitor: fake) { _ in }
        source.start()
        #expect(source.status == .noBattery)
        #expect(!source.watcher.isWatching)
        source.stop()
        #expect(source.status == .idle)
    }
}

@MainActor
private final class FakeMonitor: PowerSourceMonitoring {
    var hasInternalBattery = false
    func currentReading() -> PowerReading { .unknown }
    func start(onChange: @escaping @MainActor () -> Void) -> UInt32 { 0 }
    func stop() {}
}
