import AppKit
import Carbon.HIToolbox
import DockGroupsCore
import os

/// What a key or click in the group switcher does (docs/design/group-switcher.md §4.3).
enum GroupSwitcherInput: Equatable {
    /// Tab: the next row, wrapping.
    case next
    /// ⇧Tab: the previous row, wrapping.
    case previous
    /// ↓, or → (← in right-to-left layouts): the next row, not wrapping.
    case down
    /// ↑, or ← (→ in right-to-left layouts): the previous row, not wrapping.
    case up
    /// 1–9: selects that row without committing.
    case digit(Int)
    /// Return (Start), ⌘Return or ⌥Return (Open All).
    case commit(GroupSwitcherState.Choice)
    /// Esc.
    case cancel
}

/// The switcher's keys, by virtual key code: the physical keys, whatever the keyboard layout.
enum GroupSwitcherKeys {
    /// The digit row's and the keypad's 1–9.
    private static let digits: [Int: Int] = [
        kVK_ANSI_1: 1, kVK_ANSI_2: 2, kVK_ANSI_3: 3, kVK_ANSI_4: 4, kVK_ANSI_5: 5,
        kVK_ANSI_6: 6, kVK_ANSI_7: 7, kVK_ANSI_8: 8, kVK_ANSI_9: 9,
        kVK_ANSI_Keypad1: 1, kVK_ANSI_Keypad2: 2, kVK_ANSI_Keypad3: 3, kVK_ANSI_Keypad4: 4, kVK_ANSI_Keypad5: 5,
        kVK_ANSI_Keypad6: 6, kVK_ANSI_Keypad7: 7, kVK_ANSI_Keypad8: 8, kVK_ANSI_Keypad9: 9,
    ]

    /// What the key does; `nil` for keys the switcher doesn't use (they pass on, e.g. ⌘Q).
    static func input(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isRightToLeft: Bool = false) -> GroupSwitcherInput? {
        let modifiers = modifiers.intersection([.command, .option, .control, .shift])
        switch Int(keyCode) {
        case kVK_Escape:
            return .cancel
        case kVK_Return, kVK_ANSI_KeypadEnter:
            return .commit(choice(for: modifiers))
        case kVK_Tab where !modifiers.contains(.command):
            return modifiers.contains(.shift) ? .previous : .next
        case kVK_DownArrow:
            return .down
        case kVK_UpArrow:
            return .up
        case kVK_RightArrow:
            return isRightToLeft ? .up : .down
        case kVK_LeftArrow:
            return isRightToLeft ? .down : .up
        default:
            guard modifiers.isDisjoint(with: [.command, .option]), let digit = digits[Int(keyCode)] else { return nil }
            return .digit(digit)
        }
    }

    /// ⌘ or ⌥ held makes a commit (Return, a click) Open All instead of Start (§4.3, S3).
    static func choice(for modifiers: NSEvent.ModifierFlags) -> GroupSwitcherState.Choice {
        modifiers.isDisjoint(with: [.command, .option]) ? .start : .openAll
    }
}

/// Chord mode's release (docs/design/group-switcher.md §5.1): the switcher lives while ⌃ and ⌥ are
/// held; the first of the two to go up commits, Open All when ⌘ is held then (decision S3).
enum GroupSwitcherChord {
    /// `nil` while ⌃ and ⌥ are both held; otherwise what releasing them commits.
    static func release(for modifiers: NSEvent.ModifierFlags) -> GroupSwitcherState.Choice? {
        guard !modifiers.contains([.control, .option]) else { return nil }
        return modifiers.contains(.command) ? .openAll : .start
    }

    /// The modifier keys among `CGEventSource.flagsState`'s flags.
    static func modifiers(from flags: CGEventFlags) -> NSEvent.ModifierFlags {
        var modifiers: NSEvent.ModifierFlags = []
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        return modifiers
    }
}

/// Tells the switcher which modifier keys are held while it's open in chord mode;
/// `GroupSwitcherModifierWatcher` in the app, a fake in tests.
@MainActor
protocol GroupSwitcherModifierWatching: AnyObject {
    /// Starts reporting the held modifier keys: once at once, then on every change.
    func start(_ onChange: @escaping @MainActor (NSEvent.ModifierFlags) -> Void)
    /// Stops; nothing is reported afterwards.
    func stop()
}

/// Reads the held modifier keys without any permission: the app's `flagsChanged` events (the
/// panel is key, so they come to the app) and, in case one is missed (the panel not key, Secure
/// Event Input in another app), `CGEventSource.flagsState` every 30 ms, which reads state and posts
/// nothing. Neither needs Accessibility or Input Monitoring; nothing runs while the switcher is
/// closed.
@MainActor
final class GroupSwitcherModifierWatcher: GroupSwitcherModifierWatching {
    static let pollInterval: TimeInterval = 0.03

    private var monitor: Any?
    private var timer: Timer?
    private var onChange: (@MainActor (NSEvent.ModifierFlags) -> Void)?

    var isWatching: Bool { onChange != nil }

    func start(_ onChange: @escaping @MainActor (NSEvent.ModifierFlags) -> Void) {
        stop()
        self.onChange = onChange
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            MainActor.assumeIsolated { self?.report(modifiers) }
            return event
        }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // The keys may be up already: a quick tap.
        poll()
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        timer?.invalidate()
        timer = nil
        onChange = nil
    }

    private func poll() {
        report(GroupSwitcherChord.modifiers(from: CGEventSource.flagsState(.combinedSessionState)))
    }

    private func report(_ modifiers: NSEvent.ModifierFlags) {
        onChange?(modifiers)
    }
}

/// What the panel draws: the switcher's state and each row's detail line.
@MainActor
final class GroupSwitcherModel: ObservableObject {
    @Published var state: GroupSwitcherState
    /// What Start does for each row (`SwitchingOffer.help`), the menu's Start tooltip.
    let details: [DockGroup.ID: String]

    init(state: GroupSwitcherState, details: [DockGroup.ID: String]) {
        self.state = state
        self.details = details
    }

    var detail: String { details[state.selection.id] ?? "" }
}

/// Shows and hides the switcher's panel; `GroupSwitcherPanelController` in the app, a fake in tests.
@MainActor
protocol GroupSwitcherPresenting: AnyObject {
    func present(_ model: GroupSwitcherModel)
    func dismiss()
    /// The selection moved (for VoiceOver).
    func selectionChanged(_ model: GroupSwitcherModel)
}

/// The group switcher (docs/design/group-switcher.md): opened by ⌃⌥Tab / ⌃⌥⇧Tab in chord mode —
/// releasing ⌃ or ⌥ commits, with ⌘ held Open All — or from the menu bar menu's Show Groups in
/// click mode, where nothing commits until Return or a click. It never closes or starts anything by
/// itself (no inactivity timeout, S4). A commit closes the panel first, then runs the existing
/// Start or Open All as the user's click (`.userAction`).
@MainActor
final class GroupSwitcherController {
    struct Actions {
        /// The active groups, in the store's order (`GroupStore.groups`).
        let groups: () -> [DockGroup]
        /// The current group (`ContextSession.current`).
        let currentGroupID: () -> DockGroup.ID?
        /// Start, as the menu's Start does; the trigger is always `.userAction`.
        let start: (DockGroup, TransitionTrigger) -> Void
        /// Open All, as the menu's ⌥ item does; the source is always `.userAction`.
        let openAll: (DockGroup, LaunchSource) -> Void
        /// Called right before the panel shows (closes the group popup).
        let willShow: () -> Void
    }

    /// Why the switcher was cancelled; logged.
    enum CancelReason: String {
        case escape, outsideClick, lostKey, screenLocked, sleep, displayChanged, groupsChanged, menuOpened, requested, recording
    }

    private let actions: Actions
    private let presenter: GroupSwitcherPresenting
    private let modifiers: GroupSwitcherModifierWatching
    private let now: () -> Date
    private let logger = Logger(subsystem: "com.cybokron.dockgroups", category: "GroupSwitcher")

    private(set) var model: GroupSwitcherModel?

    /// - Parameter modifiers: reads the held keys in chord mode; `GroupSwitcherModifierWatcher` when `nil`.
    init(actions: Actions, presenter: GroupSwitcherPresenting, modifiers: GroupSwitcherModifierWatching? = nil, now: @escaping () -> Date = Date.init) {
        self.actions = actions
        self.presenter = presenter
        self.modifiers = modifiers ?? GroupSwitcherModifierWatcher()
        self.now = now
    }

    var isShown: Bool { model != nil }

    /// Opens the switcher in click mode on the current group's row (or the first). Returns `false`,
    /// showing nothing, when there's no active group or it's already open.
    @discardableResult
    func show() -> Bool {
        open(.click)
    }

    /// ⌃⌥Tab (`.forward`) or ⌃⌥⇧Tab (`.backward`) was pressed: opens the switcher in chord mode, or
    /// moves its selection one row (wrapping) when it's open. Returns `false` when there's no active
    /// group (nothing opens).
    @discardableResult
    func hotKeyPressed(_ key: GroupSwitcherKey, previousGroupID: DockGroup.ID? = nil) -> Bool {
        if model != nil {
            handle(key == .forward ? .next : .previous)
            return true
        }
        return open(key == .forward ? .forward(previous: previousGroupID) : .backward)
    }

    private func open(_ opening: GroupSwitcherState.Opening) -> Bool {
        guard model == nil else { return false }
        let groups = actions.groups()
        let currentID = actions.currentGroupID()
        guard let state = GroupSwitcherState(groups: groups, current: currentID, openedAt: now(), opening: opening) else {
            logger.debug("Group switcher: no active group")
            return false
        }
        let current = currentID.flatMap { id in groups.first { $0.id == id } }
        var details: [DockGroup.ID: String] = [:]
        for group in groups {
            details[group.id] = SwitchingOffer.start(group, current: current).help
        }
        actions.willShow()
        let model = GroupSwitcherModel(state: state, details: details)
        self.model = model
        presenter.present(model)
        if state.mode == .chord {
            modifiers.start { [weak self] held in self?.modifiersChanged(held) }
        }
        return true
    }

    /// The held modifier keys changed (or were read again) in chord mode: releasing ⌃ or ⌥ commits.
    func modifiersChanged(_ held: NSEvent.ModifierFlags) {
        guard let model, model.state.mode == .chord, let choice = GroupSwitcherChord.release(for: held) else { return }
        apply(model.state.release(commandHeld: choice == .openAll, at: now()))
        // The quick-tap guard keeps it open in click mode: no key is held for it any more.
        if self.model?.state.mode == .click {
            modifiers.stop()
        }
    }

    func handle(_ input: GroupSwitcherInput) {
        guard let model else { return }
        let before = model.state.selectedIndex
        switch input {
        case .next: model.state.next()
        case .previous: model.state.previous()
        case .down: model.state.moveDown()
        case .up: model.state.moveUp()
        case .digit(let digit): model.state.select(digit: digit)
        case .commit(let choice): return apply(model.state.commit(choice, at: now()))
        case .cancel: return cancel(reason: .escape)
        }
        if model.state.selectedIndex != before {
            presenter.selectionChanged(model)
        }
    }

    /// A click on a row: selects it and commits (Start; Open All with ⌘ or ⌥).
    func click(_ id: DockGroup.ID, choice: GroupSwitcherState.Choice) {
        guard let model, model.state.select(id: id) else { return }
        apply(model.state.commit(choice, at: now()))
    }

    func cancel(reason: CancelReason) {
        guard let model else { return }
        logger.notice("Group switcher cancelled: \(reason.rawValue, privacy: .public)")
        apply(model.state.cancel())
    }

    /// The store's groups changed while open: anything that changes the list cancels (§7).
    func groupsChanged(_ groups: [DockGroup]) {
        guard let model else { return }
        if model.state.groupsChanged(to: groups) == .cancel {
            logger.notice("Group switcher cancelled: \(CancelReason.groupsChanged.rawValue, privacy: .public)")
            close()
        }
    }

    private func apply(_ outcome: GroupSwitcherState.Outcome) {
        switch outcome {
        case .none:
            break
        case .guardQuit:
            logger.notice("Group switcher: Start would quit apps right after the panel appeared; asking again")
        case .cancel:
            close()
        case .commit(let commit):
            // The panel goes first, so an authentication prompt and the launched apps aren't under it.
            close()
            guard let group = actions.groups().first(where: { $0.id == commit.groupID }) else {
                logger.notice("Group switcher: group \(commit.groupID, privacy: .private) is gone; nothing runs")
                return
            }
            switch commit.choice {
            case .start:
                logger.notice("Group switcher: Start of group \(group.id, privacy: .private)")
                actions.start(group, commit.trigger)
            case .openAll:
                logger.notice("Group switcher: Open All of group \(group.id, privacy: .private)")
                actions.openAll(group, commit.launchSource)
            }
        }
    }

    private func close() {
        guard model != nil else { return }
        model = nil
        modifiers.stop()
        presenter.dismiss()
    }
}
