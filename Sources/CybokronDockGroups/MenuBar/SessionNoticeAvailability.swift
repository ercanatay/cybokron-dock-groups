import AppKit
import CoreGraphics
import DockGroupsCore

/// Whether the session clock's limit notice can be shown now (session-clock.md §5.2), read when
/// it's needed — not from the trigger controller's `ScreenLockSource`, which runs only while a lock
/// trigger needs it — and the moments it may become possible: unlock, display wake and the user's
/// session becoming active again (`start(onChange:)`). Wake comes through `SessionClockDriver`.
@MainActor
final class SessionNoticeAvailability {
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// Why a notice can't be shown now; `nil` when it can, or when that can't be told (then it's
    /// shown, and the menu's line stays as the record).
    static func reading() -> SessionNoticeDeferral? {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return deferral(fromSession: session, displaysAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0)
    }

    /// The reading from the session dictionary and the main display: another user's session (not
    /// on the console), a locked screen, sleeping displays. No dictionary: unknown, so `nil`.
    nonisolated static func deferral(fromSession session: [String: Any]?, displaysAsleep: Bool) -> SessionNoticeDeferral? {
        guard let session else { return nil }
        if let onConsole = session[kCGSessionOnConsoleKey as String] as? Bool, !onConsole {
            return .sessionInactive
        }
        if session["CGSSessionScreenIsLocked"] as? Bool == true {
            return .screenLocked
        }
        return displaysAsleep ? .displaysAsleep : nil
    }

    /// Calls `onChange` when the screen unlocks, the displays wake or the session becomes active.
    func start(onChange: @escaping @MainActor @Sendable () -> Void) {
        guard observers.isEmpty else { return }
        observe(DistributedNotificationCenter.default(), ScreenLockSource.unlockedNotification, onChange)
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidWakeNotification, onChange)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, onChange)
    }

    func stop() {
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers = []
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor @Sendable () -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        observers.append((center, observer))
    }
}
