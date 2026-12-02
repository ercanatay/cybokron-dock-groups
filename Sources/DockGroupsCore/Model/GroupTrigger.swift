import Foundation

/// What a trigger does to its group (triggers spec §1.6): only these four, through the same paths a
/// click takes. A trigger never quits, force quits or closes an app; Start and Finish run as
/// `TransitionTrigger.automation`, whose quitting settings act as hiding.
public enum TriggerAction: String, Codable, CaseIterable, Sendable {
    case showPopup
    case openAll
    case start
    /// Only when the group is the current group (`TriggerCoordinator`).
    case finish
}

/// How a trigger runs (spec §1.7): a 5-second notice with Not Now (the default for Open All, Start
/// and Finish), a question that waits for an answer, or right away (Show the Popup's only way: its
/// popup is its own notice).
public enum TriggerRunMode: String, Codable, CaseIterable, Sendable {
    case notice
    case askFirst
    case immediately

    /// How `action` runs unless the user chose otherwise.
    public static func defaultMode(for action: TriggerAction) -> TriggerRunMode {
        action == .showPopup ? .immediately : .notice
    }
}

/// A time of day on chosen days of the week, in the Mac's current time zone (spec §1.3).
public struct TriggerSchedule: Hashable, Sendable {
    public static let minutesPerDay = 24 * 60
    /// Every day: weekday numbers 1 (Sunday) … 7 (Saturday), as the Gregorian calendar numbers them.
    public static let everyDay: Set<Int> = Set(1...7)

    /// Minutes since midnight, 0…1439.
    public var minuteOfDay: Int
    /// Gregorian weekday numbers, 1 (Sunday) … 7 (Saturday); not empty.
    public var weekdays: Set<Int>

    public init(minuteOfDay: Int, weekdays: Set<Int>) {
        self.minuteOfDay = minuteOfDay
        self.weekdays = weekdays
    }

    public init(hour: Int, minute: Int, weekdays: Set<Int>) {
        self.init(minuteOfDay: hour * 60 + minute, weekdays: weekdays)
    }

    public var hour: Int { minuteOfDay / 60 }
    public var minute: Int { minuteOfDay % 60 }

    public var isValid: Bool {
        (0..<Self.minutesPerDay).contains(minuteOfDay) && !weekdays.isEmpty && weekdays.allSatisfy { Self.everyDay.contains($0) }
    }

    /// The days `calendar` (its locale) counts as the weekend, as Gregorian weekday numbers:
    /// Saturday and Sunday in most regions, Friday and Saturday or only Friday in others. What the
    /// Weekends button fills in; the stored set doesn't follow later region changes.
    public static func weekendDays(in calendar: Calendar) -> Set<Int> {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        // A Sunday at noon, then the six days after it.
        guard let sunday = gregorian.date(from: DateComponents(year: 2026, month: 1, day: 4, hour: 12)) else { return [1, 7] }
        var weekend = Set<Int>()
        for offset in 0..<7 {
            guard let day = gregorian.date(byAdding: .day, value: offset, to: sunday) else { continue }
            if calendar.isDateInWeekend(day) {
                weekend.insert(gregorian.component(.weekday, from: day))
            }
        }
        return weekend
    }

    /// The days that aren't the weekend in `calendar` (what the Weekdays button fills in); every day
    /// when the region has no weekend.
    public static func workingDays(in calendar: Calendar) -> Set<Int> {
        let days = everyDay.subtracting(weekendDays(in: calendar))
        return days.isEmpty ? everyDay : days
    }
}

/// The two ends of a condition: it starts holding (a display connects) or stops (it disconnects).
public enum TriggerEdge: String, Codable, CaseIterable, Sendable {
    case starts
    case ends
}

/// Which power source a power source condition waits for (`docs/design/power-source-trigger.md`).
public enum PowerSourceKind: String, CaseIterable, Sendable {
    /// The Mac runs on its built-in battery.
    case battery
    /// The Mac runs on a power adapter.
    case adapter
}

/// Something that holds for a while: a display is connected, the Mac is on a network, the Mac runs
/// on its battery or a power adapter (spec §1.4, §1.5). Its trigger runs when it starts or ends.
public enum TriggerCondition: Hashable, Sendable {
    case display(DisplayMatch)
    case displays(DisplayArrangement)
    /// Needs Location Services: macOS shows network names only to apps allowed to use it.
    case wifi(WiFiNetworkName)
    case ethernet
    /// Offered only if TS-8 shows macOS reports it reliably.
    case vpn
    /// The settled power source is `kind` (`docs/design/power-source-trigger.md`). Only its start is
    /// an event: the battery's end is the adapter's start (`TriggerEvent.isValid`).
    case powerSource(PowerSourceKind)

    public var isValid: Bool {
        switch self {
        case .display(let match): return match.isValid
        case .displays(let arrangement): return arrangement.isValid
        case .wifi(let name): return name.isValid
        case .ethernet, .vpn, .powerSource: return true
        }
    }

    /// The edges an event on it can wait for: both, but only the start of a power source.
    public func allows(_ edge: TriggerEdge) -> Bool {
        if case .powerSource = self { return edge == .starts }
        return true
    }

    /// Whether the signal is about this condition: displays for display conditions, the network
    /// for the others.
    var isAboutDisplays: Bool {
        switch self {
        case .display, .displays: return true
        case .wifi, .ethernet, .vpn, .powerSource: return false
        }
    }
}

/// What a trigger waits for (spec §1.3–§1.5).
public enum TriggerEvent: Hashable, Sendable {
    case schedule(TriggerSchedule)
    case login
    /// Cybokron Dock Groups opening (not after an update or a language restart).
    case appOpens
    case screensWake
    case screensSleep
    /// The screen locks (`docs/design/app-presence-session-lock-trigger.md`): macOS posts no
    /// documented signal for it, so it's best effort and can be missed (TS-11).
    case screenLocks
    /// The screen unlocks; best effort as `screenLocks`.
    case screenUnlocks
    case condition(TriggerCondition, edge: TriggerEdge)
    case applicationPresence(bundleIdentifier: String, edge: TriggerEdge)
    /// An event this version doesn't understand — a newer version's kind, or a known kind it can't
    /// read: kept as read and written back unchanged; it never runs.
    case unsupported(JSONValue)

    /// The actions this event allows (spec §1.6).
    public var allowedActions: [TriggerAction] {
        switch self {
        case .schedule, .condition: return TriggerAction.allCases
        case .login, .appOpens, .screensWake, .screenUnlocks: return [.showPopup, .openAll, .start]
        // Nobody can answer a notice on the lock screen: only Finish (hiding), right away.
        case .screensSleep, .screenLocks: return [.finish]
        case .applicationPresence: return TriggerAction.allCases
        case .unsupported: return []
        }
    }

    /// Whether its values can be waited for (a valid time, display or network name).
    public var isValid: Bool {
        switch self {
        case .schedule(let schedule): return schedule.isValid
        case .condition(let condition, let edge): return condition.isValid && condition.allows(edge)
        case .login, .appOpens, .screensWake, .screensSleep, .screenLocks, .screenUnlocks: return true
        case .applicationPresence(let bundleIdentifier, _): return TriggerApplicationIdentifier(bundleIdentifier) != nil
        case .unsupported: return false
        }
    }

    /// Whether it's a change that settles (a display or a network), which the echo window holds back.
    public var isEdge: Bool {
        if case .condition = self { return true }
        if case .applicationPresence = self { return true }
        return false
    }

    public var isUnsupported: Bool {
        if case .unsupported = self { return true }
        return false
    }

    /// Whether it waits for the screen to lock or unlock.
    public var isScreenLock: Bool { self == .screenLocks || self == .screenUnlocks }

    /// Whether it waits for a Wi-Fi network's name, which macOS shows only to apps allowed to use
    /// Location Services (spec §1.5).
    public var needsLocation: Bool {
        if case .condition(.wifi, _) = self { return true }
        return false
    }

    /// A word for the event's kind, for logs and diagnostics: never a time, a name or a display.
    public var kindName: String {
        switch self {
        case .schedule: return "schedule"
        case .login: return "login"
        case .appOpens: return "appOpens"
        case .screensWake: return "screensWake"
        case .screensSleep: return "screensSleep"
        case .screenLocks: return "screenLocks"
        case .screenUnlocks: return "screenUnlocks"
        case .condition(let condition, _):
            switch condition {
            case .display: return "display"
            case .displays: return "displays"
            case .wifi: return "wifi"
            case .ethernet: return "ethernet"
            case .vpn: return "vpn"
            case .powerSource: return "powerSource"
            }
        case .applicationPresence: return "applicationPresence"
        case .unsupported: return "unsupported"
        }
    }
}

/// "When this happens, do that to this group" (spec §1.2). A trigger names its group by identifier
/// and holds only an event from a closed set and one of four actions: no app, path, link, script or
/// command, so a file can't make one run anything but its group's own items, through the checks a
/// click goes through (spec §4.2 T-S1, T-S2).
///
/// A trigger that can't run — an unsupported event, values out of range, an action its event
/// doesn't allow, one this version doesn't know — is kept as it was saved; `canRun` is false for it,
/// whatever `isEnabled` says.
public struct GroupTrigger: Identifiable, Hashable, Sendable {
    /// The most triggers of one group.
    public static let maximumPerGroup = 10
    /// The most triggers in all.
    public static let maximumCount = 100
    /// The delays a trigger can wait before its action, in seconds (0: none).
    public static let delayRange = 0...3600

    public let id: UUID
    public var groupID: DockGroup.ID
    public var event: TriggerEvent {
        didSet { normalize() }
    }
    /// Setting it replaces an action this version didn't know.
    public var action: TriggerAction {
        didSet {
            unrecognizedAction = nil
            normalize()
        }
    }
    public var runMode: TriggerRunMode {
        didSet { normalize() }
    }
    public var isEnabled: Bool
    /// After it ran, it waits for the next calendar day.
    public var oncePerDay: Bool
    /// A Start trigger on a condition's start also finishes the group — hiding only — when the
    /// condition ends, if the group is still current and this trigger started it (spec §1.6).
    public var finishesWhenEventEnds: Bool {
        didSet { normalize() }
    }
    /// Seconds to wait after the trigger is accepted (after its notice is answered, if it shows
    /// one) before the action runs; 0 runs it at once. While it waits, any change that makes the
    /// firing stale cancels it (`TriggerCoordinator`). A value outside `delayRange` makes the
    /// trigger unrunnable (`isRunnable`) and is kept as it is, never clamped: it never runs sooner
    /// than it said. Setting it replaces a value this version couldn't read.
    public var delaySeconds: Int {
        didSet { unreadableDelay = nil }
    }
    /// Application-presence rules only: also run once for a change that happened while the Mac
    /// couldn't act — a net change between the last trusted reading before a bounded gap (sleep,
    /// display sleep, another user's session) and the first one after it
    /// (`docs/design/app-presence-catch-up.md`, D1). Off by default; written to the file only when
    /// on. Kept as read for every event, but only an application-presence rule acts on it
    /// (`catchesUp`): never a lock or unlock trigger (D9).
    public var catchUp: Bool
    /// A delay a file had that isn't a whole number (a newer version's, or a damaged file): kept
    /// and written back as it was; the trigger then doesn't run.
    private(set) var unreadableDelay: JSONValue?
    /// An action a newer version wrote that this one doesn't know; then the trigger doesn't run.
    private(set) var unrecognizedAction: String?
    /// Application-presence rules only (`nil` for every other event): which code the rule was
    /// authorized for, or that it matches by bundle identifier only (`ApplicationIdentityAuthorization`).
    /// Never trusted from an import or a restore (`droppingImportedIdentity`).
    var applicationIdentity: ApplicationIdentityAuthorization?

    public init(
        id: UUID = UUID(),
        groupID: DockGroup.ID,
        event: TriggerEvent,
        action: TriggerAction,
        runMode: TriggerRunMode? = nil,
        isEnabled: Bool = true,
        oncePerDay: Bool = false,
        finishesWhenEventEnds: Bool = false,
        delaySeconds: Int = 0,
        catchUp: Bool = false
    ) {
        self.id = id
        self.groupID = groupID
        self.event = event
        self.action = action
        self.runMode = runMode ?? TriggerRunMode.defaultMode(for: action)
        self.isEnabled = isEnabled
        self.oncePerDay = oncePerDay
        self.finishesWhenEventEnds = finishesWhenEventEnds
        self.delaySeconds = delaySeconds
        self.catchUp = catchUp
        normalize()
    }

    /// Whether the rule can run at all: an event this version understands with valid values, an
    /// action that event allows, and a delay it can wait.
    public var isRunnable: Bool {
        unrecognizedAction == nil && event.isValid && event.allowedActions.contains(action)
            && applicationIdentityStatus != .invalid && applicationIdentityStatus != .needsReapproval
            && hasValidDelay
    }

    /// Whether the delay is one this version can wait: a whole number in `delayRange`.
    public var hasValidDelay: Bool {
        unreadableDelay == nil && Self.delayRange.contains(delaySeconds)
    }

    /// The application-presence rule's authorization as it stands: `unverified` without a record, and
    /// `invalid` when an authorized (or waiting) record names another identifier than the event's.
    /// `nil` for other events.
    var applicationIdentityStatus: ApplicationIdentityAuthorization.Status? {
        guard case .applicationPresence(let bundleIdentifier, _) = event else { return nil }
        guard let identity = applicationIdentity else { return .unverified }
        if let binding = identity.binding, binding.identifier != bundleIdentifier { return .invalid }
        return identity.status
    }

    /// Whether it runs when its event comes: turned on and runnable.
    public var canRun: Bool { isEnabled && isRunnable }

    /// Why it can't run, for its row; `nil` when it can.
    public var problem: String? {
        if event.isUnsupported || unrecognizedAction != nil {
            return Localization.string("core.trigger.unsupported", "Made by a newer version of Cybokron Dock Groups: it doesn't run here.")
        }
        guard isRunnable else {
            return Localization.string("core.trigger.unrunnable", "Can't run: fix or remove it.")
        }
        return nil
    }

    /// Whether "run what was missed" can apply to its event: application opens and closes only
    /// (decisions D9, D10). Whether it acts also depends on the rule's authorization (D8, checked by
    /// `TriggerCoordinator`).
    public var canCatchUp: Bool {
        if case .applicationPresence = event { return true }
        return false
    }

    /// Whether "run what was missed" is on and applies to its event.
    public var catchesUp: Bool { catchUp && canCatchUp }

    /// Whether "Finish when it ends" applies: Start on a condition's start.
    public var canFinishWhenEventEnds: Bool {
        guard action == .start, case .condition(_, edge: .starts) = event else { return false }
        return true
    }

    /// Show the Popup always runs right away; "Finish when it ends" only where it applies. An
    /// application-presence rule always has an authorization record (`unverified` when it has none,
    /// or when its application changed from the one authorized); other events have none.
    private mutating func normalize() {
        if case .applicationPresence(let bundleIdentifier, _) = event {
            if applicationIdentity == nil {
                applicationIdentity = .unverified
            } else if let binding = applicationIdentity?.binding, binding.identifier != bundleIdentifier {
                applicationIdentity = .unverified
            }
        } else if applicationIdentity != nil {
            applicationIdentity = nil
        }
        guard unrecognizedAction == nil else { return }
        if action == .showPopup, runMode != .immediately { runMode = .immediately }
        if finishesWhenEventEnds, !canFinishWhenEventEnds { finishesWhenEventEnds = false }
    }

    /// The rule with its application authorization reset to `unverified`: how a rule leaves this Mac
    /// (a backup) and how one comes in (an import or a restore). A code hash, signing data or status
    /// from a file is never trusted; authorizing again is a choice on this Mac.
    var droppingImportedIdentity: GroupTrigger {
        guard applicationIdentity != nil else { return self }
        var trigger = self
        trigger.applicationIdentity = .unverified
        return trigger
    }

    /// `triggers` as a store keeps them: each identifier once (the first), at most `maximumPerGroup`
    /// per group and `maximumCount` in all, in their order.
    public static func sanitized(_ triggers: [GroupTrigger]) -> [GroupTrigger] {
        var seen = Set<UUID>()
        var perGroup: [DockGroup.ID: Int] = [:]
        var kept: [GroupTrigger] = []
        for trigger in triggers where kept.count < maximumCount && seen.insert(trigger.id).inserted {
            let count = perGroup[trigger.groupID, default: 0]
            guard count < maximumPerGroup else { continue }
            perGroup[trigger.groupID] = count + 1
            kept.append(trigger)
        }
        return kept
    }
}

// MARK: - Codable

extension GroupTrigger: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, groupID, enabled, event, action, runMode, oncePerDay, finishesWhenEventEnds, delaySeconds, catchUp, applicationIdentity
    }

    /// The identifier and the group are required (an entry without them is left out by the file);
    /// everything else is read leniently: `enabled` that isn't `true` is off, an unknown run mode is
    /// the notice, an event this version can't read is kept as it was (`TriggerEvent.unsupported`).
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        groupID = try container.decode(UUID.self, forKey: .groupID)
        let rawEvent = container.decodeLeniently(JSONValue.self, forKey: .event) ?? .null
        event = TriggerEvent(json: rawEvent)
        let rawAction = container.decodeLeniently(String.self, forKey: .action)
        if let rawAction, let known = TriggerAction(rawValue: rawAction) {
            action = known
            unrecognizedAction = nil
        } else {
            action = .showPopup
            unrecognizedAction = rawAction ?? ""
        }
        runMode = container.decodeLeniently(TriggerRunMode.self, forKey: .runMode) ?? .notice
        isEnabled = container.decodeLeniently(Bool.self, forKey: .enabled) ?? false
        oncePerDay = container.decodeLeniently(Bool.self, forKey: .oncePerDay) ?? false
        finishesWhenEventEnds = container.decodeLeniently(Bool.self, forKey: .finishesWhenEventEnds) ?? false
        // Missing or anything but `true` (every file before it existed): off.
        catchUp = container.decodeLeniently(Bool.self, forKey: .catchUp) ?? false
        // Missing: no delay (every file before delays existed). A whole number is kept as it is,
        // in range or not (out of range, the trigger doesn't run); anything else is kept raw and the
        // trigger doesn't run either — never read as 0, which would run it sooner than it said.
        if container.contains(.delaySeconds) {
            let rawDelay = (try? container.decode(JSONValue.self, forKey: .delaySeconds)) ?? .null
            if let seconds = rawDelay.intValue {
                delaySeconds = seconds
                unreadableDelay = nil
            } else {
                delaySeconds = 0
                unreadableDelay = rawDelay
            }
        } else {
            delaySeconds = 0
            unreadableDelay = nil
        }
        if case .applicationPresence(let bundleIdentifier, _) = event {
            let rawIdentity = container.decodeLeniently(JSONValue.self, forKey: .applicationIdentity) ?? .null
            if rawIdentity == .null {
                // Saved before authorization records existed (or with the record removed): matched by
                // bundle identifier only, and turned off, so it never starts running again by itself.
                applicationIdentity = .unverified
                isEnabled = false
            } else {
                let identity = ApplicationIdentityAuthorization(json: rawIdentity)
                // A record for another identifier is never moved over to this rule.
                if let binding = identity.binding, binding.identifier != bundleIdentifier {
                    applicationIdentity = .invalid(rawIdentity)
                } else {
                    applicationIdentity = identity
                }
            }
        }
        normalize()
    }

    /// The options are written only when on.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(groupID, forKey: .groupID)
        try container.encode(isEnabled, forKey: .enabled)
        try container.encode(event.json, forKey: .event)
        try container.encode(unrecognizedAction ?? action.rawValue, forKey: .action)
        try container.encode(runMode, forKey: .runMode)
        if oncePerDay {
            try container.encode(true, forKey: .oncePerDay)
        }
        if finishesWhenEventEnds {
            try container.encode(true, forKey: .finishesWhenEventEnds)
        }
        // Only when there is one (any value but 0, so one this version can't run is kept as well).
        if let unreadableDelay {
            try container.encode(unreadableDelay, forKey: .delaySeconds)
        } else if delaySeconds != 0 {
            try container.encode(delaySeconds, forKey: .delaySeconds)
        }
        if catchUp {
            try container.encode(true, forKey: .catchUp)
        }
        try container.encodeIfPresent(applicationIdentity?.json, forKey: .applicationIdentity)
    }
}

extension TriggerEvent {
    /// The event read from its JSON object; whatever this version can't read is `.unsupported`.
    init(json: JSONValue) {
        guard let kind = json["kind"]?.stringValue else {
            self = .unsupported(json)
            return
        }
        switch kind {
        case "schedule":
            guard let minute = json["minute"]?.intValue,
                  let days = json["weekdays"]?.arrayValue,
                  case let weekdays = days.compactMap(\.intValue), weekdays.count == days.count
            else {
                self = .unsupported(json)
                return
            }
            self = .schedule(TriggerSchedule(minuteOfDay: minute, weekdays: Set(weekdays)))
        case "login": self = .login
        case "appOpens": self = .appOpens
        case "screensWake": self = .screensWake
        case "screensSleep": self = .screensSleep
        case "screenLocks", "screenUnlocks":
            // Only the kind: a field a newer version adds keeps the event as it was (unsupported),
            // so it's never run without what it says.
            guard let object = json.objectValue, object.keys.count == 1 else {
                self = .unsupported(json)
                return
            }
            self = kind == "screenLocks" ? .screenLocks : .screenUnlocks
        case "condition":
            guard let conditionJSON = json["condition"],
                  let condition = TriggerCondition(json: conditionJSON),
                  let edge = json["edge"]?.stringValue.flatMap(TriggerEdge.init(rawValue:))
            else {
                self = .unsupported(json)
                return
            }
            self = .condition(condition, edge: edge)
        case "applicationPresence":
            guard let obj = json.objectValue,
                  Set(obj.keys) == Set(["kind", "bundleIdentifier", "edge"]),
                  obj["kind"] == .string("applicationPresence"),
                  let bundleValue = obj["bundleIdentifier"]?.stringValue,
                  TriggerApplicationIdentifier(bundleValue) != nil,
                  let edgeValue = obj["edge"]?.stringValue,
                  let edge = TriggerEdge(rawValue: edgeValue),
                  (edge == .starts || edge == .ends)
            else {
                self = .unsupported(json)
                return
            }
            self = .applicationPresence(bundleIdentifier: bundleValue, edge: edge)
        default:
            self = .unsupported(json)
        }
    }

    /// The JSON object it's saved as; an unsupported event as it was read.
    var json: JSONValue {
        switch self {
        case .schedule(let schedule):
            return .object([
                "kind": .string("schedule"),
                "minute": .integer(Int64(schedule.minuteOfDay)),
                "weekdays": .array(schedule.weekdays.sorted().map { .integer(Int64($0)) }),
            ])
        case .login: return .object(["kind": .string("login")])
        case .appOpens: return .object(["kind": .string("appOpens")])
        case .screensWake: return .object(["kind": .string("screensWake")])
        case .screensSleep: return .object(["kind": .string("screensSleep")])
        case .screenLocks: return .object(["kind": .string("screenLocks")])
        case .screenUnlocks: return .object(["kind": .string("screenUnlocks")])
        case .condition(let condition, let edge):
            return .object(["kind": .string("condition"), "condition": condition.json, "edge": .string(edge.rawValue)])
        case .applicationPresence(let bundleIdentifier, let edge):
            return .object(["kind": .string("applicationPresence"), "bundleIdentifier": .string(bundleIdentifier), "edge": .string(edge.rawValue)])
        case .unsupported(let raw):
            return raw
        }
    }
}

extension TriggerCondition {
    /// `nil` for a kind this version doesn't know or values it can't read. A display condition
    /// without a display is "any external display"; one with a display that can't be read is
    /// unreadable — never widened to any display.
    init?(json: JSONValue) {
        guard let kind = json["kind"]?.stringValue else { return nil }
        switch kind {
        case "display":
            if let displayJSON = json["display"] {
                guard let identity = DisplayIdentity(json: displayJSON) else { return nil }
                self = .display(.display(identity))
            } else {
                self = .display(.anyExternal)
            }
        case "displays":
            guard let list = json["displays"]?.arrayValue else { return nil }
            let identities = list.compactMap(DisplayIdentity.init(json:))
            guard identities.count == list.count else { return nil }
            self = .displays(DisplayArrangement(displays: identities))
        case "wifi":
            guard let name = json["name"]?.stringValue else { return nil }
            self = .wifi(WiFiNetworkName(stored: name))
        case "ethernet": self = .ethernet
        case "vpn": self = .vpn
        case "powerSource":
            // Any other source, a missing one or one that isn't a string: a newer version's, so
            // the event stays as it was read (unsupported) and never runs.
            guard let source = json["source"]?.stringValue.flatMap(PowerSourceKind.init(rawValue:)) else { return nil }
            self = .powerSource(source)
        default: return nil
        }
    }

    var json: JSONValue {
        switch self {
        case .display(.anyExternal):
            return .object(["kind": .string("display")])
        case .display(.display(let identity)):
            return .object(["kind": .string("display"), "display": identity.json])
        case .displays(let arrangement):
            return .object(["kind": .string("displays"), "displays": .array(arrangement.displays.map(\.json))])
        case .wifi(let name):
            return .object(["kind": .string("wifi"), "name": .string(name.name)])
        case .ethernet:
            return .object(["kind": .string("ethernet")])
        case .vpn:
            return .object(["kind": .string("vpn")])
        case .powerSource(let source):
            return .object(["kind": .string("powerSource"), "source": .string(source.rawValue)])
        }
    }
}

extension DisplayIdentity {
    init?(json: JSONValue) {
        guard let vendor = json["vendor"]?.intValue.flatMap(UInt32.init(exactly:)),
              let model = json["model"]?.intValue.flatMap(UInt32.init(exactly:))
        else { return nil }
        let serial: UInt32?
        if let rawSerial = json["serial"], rawSerial != .null {
            guard let value = rawSerial.intValue.flatMap(UInt32.init(exactly:)) else { return nil }
            serial = value
        } else {
            serial = nil
        }
        let name = json["name"]?.stringValue ?? ""
        let isBuiltIn = json["builtIn"]?.boolValue ?? false
        self.init(stored: vendor, model: model, serial: serial, name: name, isBuiltIn: isBuiltIn)
    }

    var json: JSONValue {
        var object: [String: JSONValue] = [
            "vendor": .integer(Int64(vendor)),
            "model": .integer(Int64(model)),
            "name": .string(name),
            "builtIn": .bool(isBuiltIn),
        ]
        if let serial {
            object["serial"] = .integer(Int64(serial))
        }
        return .object(object)
    }
}
