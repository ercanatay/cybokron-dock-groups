import Foundation
import OSLog

/// Reads the power source and tells when it may have changed: IOKit in the app
/// (`IOKitPowerSourceMonitor`), a fake in tests. No permission, no polling: a notification only wakes
/// the watcher, which then reads.
@MainActor
public protocol PowerSourceMonitoring: AnyObject {
    /// Whether this Mac has a built-in battery (a source of type `kIOPSInternalBatteryType`).
    var hasInternalBattery: Bool { get }
    /// The providing power source now; unknown when it can't be read.
    func currentReading() -> PowerReading
    /// Starts telling `onChange` when the power source (or the batteries attached) may have changed.
    /// - Returns: 0, or the registration's non-zero status — then nothing is watched.
    func start(onChange: @escaping @MainActor () -> Void) -> UInt32
    /// Stops telling; nothing is told after it returns.
    func stop()
}

/// What the power source watcher can say about itself, for the trigger rows and Diagnostics.
public enum PowerSourceStatus: Equatable, Sendable {
    /// Not started (no power source trigger can run).
    case idle
    /// This Mac has no built-in battery: power source triggers don't run here, nothing is watched.
    case noBattery
    /// The notification couldn't be registered (its status): nothing is watched, nothing polled.
    case notWatched(status: UInt32)
    /// Watched; no settled reading yet.
    case waiting
    /// The latest settled reading (`.unknown` when it couldn't be read: "UPS Power", none…).
    case settled(PowerReading)

    /// Whether the trigger rows say the power source can't be read now.
    public var isUnreadable: Bool {
        switch self {
        case .notWatched, .settled(.unknown): return true
        case .idle, .noBattery, .waiting, .settled: return false
        }
    }

    /// How the diagnostics report says it (English only; never a time or a percentage).
    public var diagnosticsDescription: String {
        switch self {
        case .idle: return "not needed"
        case .noBattery: return "no internal battery"
        case .notWatched(let status): return "not watched (status \(status))"
        case .waiting: return "waiting"
        case .settled(let reading): return reading.diagnosticsDescription
        }
    }
}

/// The power source for power source triggers (`docs/design/power-source-trigger.md` §4): read once
/// it settled and sent as `TriggerSignal.power`.
///
/// - **Settle (P1):** every notification restarts a 30-second wait; only then is the power source
///   read, once. Unplugging and plugging back within 30 seconds reads what was there before, so the
///   evaluator sees no change; an edge needs two different, known settled readings.
/// - **Sleep and wake (P2):** going to sleep cancels the wait and notifications are ignored until the
///   wake (a dark wake reads nothing); 30 seconds after the wake it reads once, and the evaluator
///   compares that with the reading kept from before the sleep.
/// - **Unknown:** an unknown reading ("UPS Power", nothing readable) is never sent — it changes
///   nothing — but the status says so.
/// - **No battery:** nothing is started; the status says so.
///
/// Its only timer is the settle wait; nothing is polled and no permission is asked.
@MainActor
public final class PowerSourceWatcher {
    /// How long the power source must stay unchanged before it's read (DECISION P1).
    public static let settle: Duration = .seconds(30)

    public private(set) var status: PowerSourceStatus = .idle {
        didSet { if status != oldValue { onStatusChange?() } }
    }
    /// Told when `status` changes (the trigger rows say when the power source can't be read).
    public var onStatusChange: (() -> Void)?

    private let monitor: any PowerSourceMonitoring
    private let sleeper: any Sleeping
    private let send: (TriggerSignal) -> Void
    private var isRunning = false
    private var isAsleep = false
    private var pending: Task<Void, Never>?
    /// Counts every wait started or cancelled: a wait that isn't the latest reads nothing.
    private var waitToken: UInt64 = 0
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "Triggers")

    /// - Parameters:
    ///   - send: Gets the settled, known readings.
    ///   - sleeper: The settle wait (`TaskSleeping` by default; tests use their own).
    public init(monitor: any PowerSourceMonitoring, sleeper: (any Sleeping)? = nil, send: @escaping (TriggerSignal) -> Void) {
        self.monitor = monitor
        self.sleeper = sleeper ?? TaskSleeping()
        self.send = send
    }

    /// Whether the notification is registered and the source is read.
    public var isWatching: Bool { isRunning }

    /// Starts watching, unless this Mac has no built-in battery or the notification can't be
    /// registered. The first reading, 30 seconds later, is a baseline for the evaluator.
    public func start() {
        guard !isRunning else { return }
        guard monitor.hasInternalBattery else {
            status = .noBattery
            return
        }
        let registration = monitor.start { [weak self] in self?.changed() }
        guard registration == 0 else {
            status = .notWatched(status: registration)
            logger.error("Power source not watched (status \(registration, privacy: .public))")
            return
        }
        isRunning = true
        isAsleep = false
        status = .waiting
        schedule()
    }

    /// Stops watching and forgets everything.
    public func stop() {
        cancelWait()
        if isRunning { monitor.stop() }
        isRunning = false
        isAsleep = false
        status = .idle
    }

    /// The Mac is going to sleep (`NSWorkspace.willSleepNotification`): no reading until it wakes.
    public func willSleep() {
        guard isRunning else { return }
        isAsleep = true
        cancelWait()
    }

    /// The Mac woke (`NSWorkspace.didWakeNotification`): one reading once the settle passed.
    public func didWake() {
        guard isRunning else { return }
        isAsleep = false
        schedule()
    }

    /// The power source may have changed: read once it settled. Ignored while asleep (dark wakes).
    func changed() {
        guard isRunning, !isAsleep else { return }
        schedule()
    }

    private func cancelWait() {
        waitToken &+= 1
        pending?.cancel()
        pending = nil
    }

    private func schedule() {
        cancelWait()
        let token = waitToken
        pending = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.sleeper.sleep(for: Self.settle)
            } catch {
                return
            }
            guard !Task.isCancelled, token == self.waitToken else { return }
            self.pending = nil
            self.read()
        }
    }

    private func read() {
        guard isRunning, !isAsleep else { return }
        // A battery that's no longer found makes the reading unknown, never "adapter".
        let reading = monitor.hasInternalBattery ? monitor.currentReading() : .unknown
        status = .settled(reading)
        logger.debug("Power source settled: \(reading.diagnosticsDescription, privacy: .public)")
        guard reading != .unknown else { return }
        send(.power(reading))
    }
}
