import Foundation

/// Which system sources the triggers need (triggers spec §5, "Idle"): a source runs only while a
/// trigger that can run — turned on, runnable, of a group that isn't archived — waits for what it
/// reports. A trigger turned on later, or whose group comes back, starts from a fresh baseline, so
/// a source that stood still meanwhile makes no edge of what it missed.
public struct TriggerSourceNeeds: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The connected displays (`DisplaySource`).
    public static let displays = TriggerSourceNeeds(rawValue: 1 << 0)
    /// Whether a wired connection has a network (`NetworkSource`).
    public static let ethernet = TriggerSourceNeeds(rawValue: 1 << 1)
    /// The Wi-Fi network's name (`WiFiSource`), which macOS shows only with Location access.
    public static let wifi = TriggerSourceNeeds(rawValue: 1 << 2)
    /// Whether the screen is locked (`ScreenLockSource`).
    public static let screenLock = TriggerSourceNeeds(rawValue: 1 << 3)
    /// The power source (`PowerSourceWatcher`), only on a Mac with a built-in battery.
    public static let power = TriggerSourceNeeds(rawValue: 1 << 4)

    /// - Parameter hasInternalBattery: Whether this Mac has a built-in battery; without one a power
    ///   source trigger needs nothing (it never runs here). `false` unless told.
    public static func of(rules: [GroupTrigger], activeGroups: Set<DockGroup.ID>, hasInternalBattery: Bool = false) -> TriggerSourceNeeds {
        var needs: TriggerSourceNeeds = []
        for trigger in rules where trigger.canRun && activeGroups.contains(trigger.groupID) {
            if trigger.event.isScreenLock {
                needs.insert(.screenLock)
                continue
            }
            guard case .condition(let condition, _) = trigger.event else { continue }
            switch condition {
            case .display, .displays: needs.insert(.displays)
            case .ethernet: needs.insert(.ethernet)
            case .wifi: needs.insert(.wifi)
            // TS-8: macOS doesn't say reliably when a VPN connects, so nothing watches it; a VPN
            // trigger (a newer version's, or a file's) waits for a reading that never comes.
            case .vpn: break
            case .powerSource: if hasInternalBattery { needs.insert(.power) }
            }
        }
        return needs
    }
}
