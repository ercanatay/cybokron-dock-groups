import Combine
import Foundation
import OSLog
import Security

/// Where the widget snapshot lives: `widget-snapshot.json` in the app group container
/// (design widgets-and-controls.md §2.2, W5).
public enum WidgetSnapshotLocation {
    /// The team-prefixed macOS app group (W5, settled by the spike).
    public static let appGroupIdentifier = "GJ3Y762WQ9.com.cybokron.dockgroups"
    public static let fileName = "widget-snapshot.json"
    static let applicationGroupsEntitlement = "com.apple.security.application-groups"

    /// The file's location in the container `containerURL` gives for the group; `nil` — nothing
    /// is written — when the process isn't entitled to the group (`isEntitled`) or there's no
    /// container. The entitlement is checked first so that a build without it never touches
    /// another app group's folder (which macOS may guard with a prompt).
    public static func fileURL(
        isEntitled: (String) -> Bool,
        containerURL: (String) -> URL?
    ) -> URL? {
        guard isEntitled(appGroupIdentifier), let container = containerURL(appGroupIdentifier) else { return nil }
        return container.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// The file's location for this process: its own code signature must list the group.
    public static func current() -> URL? {
        fileURL(
            isEntitled: processHasAppGroup,
            containerURL: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        )
    }

    /// Whether this process's signature carries `com.apple.security.application-groups` with
    /// `identifier`.
    static func processHasAppGroup(_ identifier: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, applicationGroupsEntitlement as CFString, nil),
              let groups = value as? [String]
        else { return false }
        return groups.contains(identifier)
    }
}

/// Waits on `ContinuousClock`, which keeps counting while the Mac sleeps: the widget's 24-hour
/// limit is wall time, so the six-hour refresh must be too (a wait that passed during sleep fires
/// on wake).
public struct ContinuousClockScheduler: SessionClockScheduling {
    nonisolated public init() {}

    public func schedule(after delay: Duration, tolerance: Duration, _ action: @escaping @MainActor () -> Void) -> AnyCancellable {
        let task = Task { @MainActor in
            do {
                try await Task.sleep(for: delay, tolerance: tolerance, clock: .continuous)
            } catch {
                return
            }
            action()
        }
        return AnyCancellable { task.cancel() }
    }
}

/// Keeps `widget-snapshot.json` up to date for the widgets (design §2.3, W1, W2).
///
/// - Only the main app writes: `init` returns `nil` for any other bundle identifier (a standalone
///   group's agent, the command line tool).
/// - A change to the groups or the current group is written `debounceDelay` after the last change
///   (trailing debounce), and only when the content (everything but `writtenAt`) differs from what
///   was last written.
/// - While it runs, `writtenAt` is refreshed every `heartbeatInterval`, so a running app never
///   lets the widget go stale (24 h).
/// - At launch (`start`) and quit (`stop`) the snapshot is written with no current group: the
///   current group is memory only in the app.
/// - With "Show Groups in Widgets" off the file is deleted and nothing is written.
/// - Without a container (`fileURL` `nil`) nothing is ever written.
/// - A snapshot larger than `WidgetSnapshot.maximumFileSize` isn't written; an older file is
///   removed so the widget doesn't keep showing it. Problems are logged by code only.
@MainActor
public final class WidgetSnapshotWriter {
    nonisolated public static let mainAppBundleIdentifier = "com.cybokron.dockgroups"
    nonisolated public static let debounceDelay: Duration = .seconds(1)
    nonisolated public static let heartbeatInterval: Duration = .seconds(6 * 60 * 60)
    nonisolated static let debounceTolerance: Duration = .milliseconds(100)
    nonisolated static let heartbeatTolerance: Duration = .seconds(60)

    public enum Status: Equatable, Sendable {
        /// No app group container: nothing is written.
        case unavailable
        /// "Show Groups in Widgets" is off: there's no file.
        case off
        /// On; `groupCount` groups are in the file last written (0 before the first write).
        case on(groupCount: Int)
    }

    /// Why a write didn't happen; logged as its raw value only.
    public enum Problem: String, Sendable {
        case tooLarge
        case encodingFailed
        case writeFailed
        case removeFailed
    }

    public let fileURL: URL?
    /// The last problem, for tests; `nil` after a successful write.
    public private(set) var lastProblem: Problem?
    /// Whether a debounced write is waiting.
    public var isWritePending: Bool { pendingWrite != nil }
    /// Whether the next heartbeat is waiting.
    public var isHeartbeatScheduled: Bool { heartbeat != nil }

    private let scheduler: SessionClockScheduling
    private let now: @MainActor () -> Date
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "Widgets")
    private var isEnabled = true
    private var isRunning = false
    private var groups: [DockGroup] = []
    private var activeGroupID: UUID?
    private var lastWritten: WidgetSnapshot.Content?
    private var pendingWrite: AnyCancellable?
    private var heartbeat: AnyCancellable?

    /// - Parameters:
    ///   - bundleIdentifier: The running bundle's identifier; any but the main app's gives `nil`.
    ///   - fileURL: The snapshot file (`WidgetSnapshotLocation.current()`); `nil` when there's no
    ///     container.
    ///   - scheduler: The debounce and heartbeat waits; tests pass their own.
    ///   - now: The wall clock for `writtenAt`.
    public init?(
        bundleIdentifier: String?,
        fileURL: URL?,
        scheduler: SessionClockScheduling = ContinuousClockScheduler(),
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        guard let bundleIdentifier,
              bundleIdentifier.caseInsensitiveCompare(Self.mainAppBundleIdentifier) == .orderedSame
        else { return nil }
        self.fileURL = fileURL
        self.scheduler = scheduler
        self.now = now
    }

    public var status: Status {
        guard fileURL != nil else { return .unavailable }
        guard isEnabled else { return .off }
        return .on(groupCount: lastWritten?.groups.count ?? 0)
    }

    /// The app launched: no group is current. Writes the snapshot now (or, with widget data off,
    /// removes any file left behind) and starts the heartbeat.
    public func start(groups: [DockGroup], isEnabled: Bool) {
        guard !isRunning else { return }
        isRunning = true
        self.groups = groups
        activeGroupID = nil
        self.isEnabled = isEnabled
        guard fileURL != nil else { return }
        if isEnabled {
            write(force: true)
        } else {
            removeFile()
        }
    }

    /// The groups (active ones, in list order) or the current group changed: written
    /// `debounceDelay` after the last change, if the content changed.
    public func update(groups: [DockGroup], activeGroupID: UUID?) {
        guard isRunning else { return }
        self.groups = groups
        self.activeGroupID = activeGroupID
        guard isEnabled, fileURL != nil else { return }
        pendingWrite = scheduler.schedule(after: Self.debounceDelay, tolerance: Self.debounceTolerance) { [weak self] in
            self?.pendingWrite = nil
            self?.write(force: false)
        }
    }

    /// "Show Groups in Widgets" changed: off removes the file and stops writing; on writes now.
    public func setEnabled(_ enabled: Bool) {
        guard isRunning, enabled != isEnabled else { return }
        isEnabled = enabled
        guard fileURL != nil else { return }
        if enabled {
            write(force: true)
        } else {
            pendingWrite = nil
            heartbeat = nil
            removeFile()
        }
    }

    /// The app quits: the snapshot is written with no current group, and nothing more is written.
    public func stop() {
        guard isRunning else { return }
        pendingWrite = nil
        heartbeat = nil
        activeGroupID = nil
        if isEnabled, fileURL != nil {
            write(force: false)
        }
        heartbeat = nil
        isRunning = false
    }

    // MARK: Writing

    private func write(force: Bool) {
        guard let fileURL, isEnabled else { return }
        let snapshot = WidgetSnapshot(groups: groups, activeGroupID: activeGroupID, writtenAt: now())
        if !force, snapshot.content == lastWritten { return }
        let data: Data
        do {
            data = try snapshot.encoded()
        } catch {
            report(.encodingFailed)
            return
        }
        guard data.count <= WidgetSnapshot.maximumFileSize else {
            report(.tooLarge)
            lastWritten = nil
            removeFile()
            return
        }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            report(.writeFailed)
            return
        }
        lastWritten = snapshot.content
        lastProblem = nil
        if isRunning {
            scheduleHeartbeat()
        }
    }

    private func scheduleHeartbeat() {
        heartbeat = scheduler.schedule(after: Self.heartbeatInterval, tolerance: Self.heartbeatTolerance) { [weak self] in
            guard let self else { return }
            self.heartbeat = nil
            self.write(force: true)
        }
    }

    private func removeFile() {
        lastWritten = nil
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch {
            report(.removeFailed)
        }
    }

    private func report(_ problem: Problem) {
        lastProblem = problem
        logger.error("Widget snapshot: \(problem.rawValue, privacy: .public)")
    }
}
