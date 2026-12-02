import AppKit
import DockGroupsCore
import IOKit.ps
import notify

/// The power source as IOKit tells it (`IOPowerSources.h`), for `PowerSourceWatcher`
/// (`docs/design/power-source-trigger.md` §3.2, §4.1):
///
/// - **Signal:** notify(3) `kIOPSNotifyPowerSource` (posted when the providing source changes
///   between AC, battery and UPS power — not for percentage or time remaining changes) and
///   `kIOPSNotifyAttach` (a battery found late at boot, or gone), on the main queue. Never
///   `kIOPSNotifyAnyPowerSource` or `IOPSNotificationCreateRunLoopSource`, which fire on every
///   percentage change.
/// - **Reading:** `IOPSCopyPowerSourcesInfo` → `IOPSGetProvidingPowerSourceType`, mapped by
///   `PowerReading(providingType:)`: "UPS Power", none or a failed copy is unknown.
/// - **Battery:** a source whose `kIOPSTypeKey` is `kIOPSInternalBatteryType`.
///
/// No permission, no entitlement, nothing polled.
@MainActor
final class IOKitPowerSourceMonitor: PowerSourceMonitoring {
    private var tokens: [Int32] = []

    var hasInternalBattery: Bool { Self.readHasInternalBattery() }

    func currentReading() -> PowerReading { Self.readProvidingSource() }

    func start(onChange: @escaping @MainActor () -> Void) -> UInt32 {
        stop()
        for name in [kIOPSNotifyPowerSource, kIOPSNotifyAttach] {
            var token: Int32 = NOTIFY_TOKEN_INVALID
            let status = notify_register_dispatch(name, &token, DispatchQueue.main) { _ in
                MainActor.assumeIsolated { onChange() }
            }
            guard status == UInt32(NOTIFY_STATUS_OK) else {
                stop()
                return status
            }
            tokens.append(token)
        }
        return UInt32(NOTIFY_STATUS_OK)
    }

    func stop() {
        tokens.forEach { notify_cancel($0) }
        tokens = []
    }

    /// The providing power source now (`IOPSGetProvidingPowerSourceType`); unknown when the snapshot
    /// can't be copied.
    nonisolated static func readProvidingSource() -> PowerReading {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return .unknown }
        let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        return PowerReading(providingType: type)
    }

    /// Whether one of the power sources is the built-in battery (`kIOPSInternalBatteryType`); a UPS
    /// (`kIOPSUPSType`) isn't.
    nonisolated static func readHasInternalBattery() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as [CFTypeRef]?
        else { return false }
        return sources.contains { source in
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else { return false }
            return description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
    }
}

/// `PowerSourceWatcher` with IOKit and the Mac's sleep and wake. `TriggerController` starts it only
/// while a power source trigger can run on a Mac with a built-in battery
/// (`TriggerSourceNeeds.power`) and stops it otherwise.
@MainActor
final class PowerSource {
    let watcher: PowerSourceWatcher
    private let monitor: any PowerSourceMonitoring
    private var observers: [NSObjectProtocol] = []

    /// - Parameters:
    ///   - monitor: IOKit unless told otherwise.
    ///   - sleeper: The settle wait (`TaskSleeping` unless told otherwise).
    init(monitor: (any PowerSourceMonitoring)? = nil, sleeper: (any Sleeping)? = nil, send: @escaping (TriggerSignal) -> Void) {
        let monitor = monitor ?? IOKitPowerSourceMonitor()
        self.monitor = monitor
        watcher = PowerSourceWatcher(monitor: monitor, sleeper: sleeper, send: send)
    }

    var status: PowerSourceStatus { watcher.status }

    /// Whether this Mac has a built-in battery, read now (no caching: a battery IOKit found late
    /// at boot counts as soon as it's there).
    var hasInternalBattery: Bool { monitor.hasInternalBattery }

    /// Whether the power source is watched now.
    var isWatching: Bool { watcher.isWatching }

    func start() {
        guard observers.isEmpty else { return }
        watcher.start()
        guard watcher.isWatching else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.watcher.willSleep() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.watcher.didWake() }
        })
    }

    func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        watcher.stop()
    }
}

/// Tells when IOKit's batteries change (notify(3) `kIOPSNotifyAttach`), for a power source trigger on
/// a Mac where no battery was found yet: IOKit "may take many seconds to discover a built-in battery
/// at boot time" (`IOPowerSources.h`). Only the battery is read again then; nothing is polled.
@MainActor
protocol BatteryAttachWatching: AnyObject {
    /// Starts telling `onAttach` (once started, again does nothing). Whether it listens.
    func start(onAttach: @escaping @MainActor () -> Void) -> Bool
    /// Stops telling; nothing is told after it returns.
    func stop()
}

@MainActor
final class IOKitBatteryAttachWatch: BatteryAttachWatching {
    private var token: Int32?

    func start(onAttach: @escaping @MainActor () -> Void) -> Bool {
        guard token == nil else { return true }
        var registered: Int32 = NOTIFY_TOKEN_INVALID
        let status = notify_register_dispatch(kIOPSNotifyAttach, &registered, DispatchQueue.main) { _ in
            MainActor.assumeIsolated { onAttach() }
        }
        guard status == UInt32(NOTIFY_STATUS_OK) else { return false }
        token = registered
        return true
    }

    func stop() {
        if let token { notify_cancel(token) }
        token = nil
    }
}
