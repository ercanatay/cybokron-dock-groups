import Foundation

/// The group switcher's state while its panel is open (docs/design/group-switcher.md §4–§7): the
/// active groups in the store's order, the selection, and what ending it runs.
///
/// Pure and clock-free: the caller passes the moments the panel appeared and a commit happened, so
/// the quick-tap quit guard (§4.4, decision S2) can be tested with fixed dates. It never runs
/// anything itself; `commit` and `cancel` return an `Outcome` the app carries out, and the only
/// actions it can name are Start and Open All, both as the user's click (SW-1, SW-2).
public struct GroupSwitcherState: Equatable, Sendable {
    /// One group in the list.
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: DockGroup.ID
        public let name: String
        public let emoji: String
        /// It's the current group (`ContextSession.current`).
        public let isCurrent: Bool
        /// The quick-select digit, 1–9, for the first nine rows; `nil` after them.
        public let digit: Int?
    }

    /// How the switcher was opened, which decides where the selection starts (§4.2).
    public enum Opening: Equatable, Sendable {
        /// From the menu bar menu's Show Groups: on the current group, or the first.
        case click
        /// ⌃⌥Tab: on `previous` (the group started before the current one) when it's listed,
        /// otherwise the row after the current group, otherwise the first — so a quick tap goes back.
        case forward(previous: DockGroup.ID?)
        /// ⌃⌥⇧Tab: the row before the current group, or the last.
        case backward
    }

    /// Whether held keys end the switcher (§2).
    public enum Mode: Equatable, Sendable {
        /// Opened by ⌃⌥Tab: releasing ⌃ or ⌥ commits.
        case chord
        /// Opened from the menu (or kept open by the quick-tap guard): Return or a click commits.
        case click
    }

    /// What a commit runs on the selection.
    public enum Choice: Equatable, Sendable {
        /// Start (`ContextSwitcher.start`): Return, a click.
        case start
        /// Open All: ⌘Return, ⌘- or ⌥-click. Never hides or quits anything.
        case openAll
    }

    /// What the switcher asks the app to do.
    public struct Commit: Equatable, Sendable {
        public let groupID: DockGroup.ID
        public let choice: Choice

        /// Start runs as the user's click: the group's settings apply as from the menu, with the
        /// quit authentication setting and protected apps (SW-2).
        public var trigger: TransitionTrigger { .userAction }
        /// Open All (and Start's launches) run as the user's click: approved launch actions run.
        public var launchSource: LaunchSource { .userAction }
    }

    public enum Outcome: Equatable, Sendable {
        /// Nothing happened (no selection, already ended).
        case none
        /// Close the panel, then run this.
        case commit(Commit)
        /// Close the panel; nothing runs.
        case cancel
        /// The quick-tap guard held: Start would quit apps and the panel was on screen for less
        /// than `quickTapInterval`. The panel stays open; the next commit goes through.
        case guardQuit
    }

    /// A commit sooner than this after the panel appeared is "too fast to have read it" (S2): when
    /// its Start would quit apps, the switcher asks again instead.
    public static let quickTapInterval: TimeInterval = 0.4
    /// Rows with a quick-select digit.
    public static let digitCount = 9

    public let rows: [Row]
    public private(set) var selectedIndex: Int
    /// When the panel appeared.
    public let openedAt: Date
    /// Chord or click mode; the quick-tap guard turns chord mode into click mode.
    public private(set) var mode: Mode
    /// Set once the quick-tap guard held: the user has seen what Start does.
    public private(set) var isQuitGuardShown = false
    /// Set by a commit or cancel; afterwards nothing changes and every input yields `.none`.
    public private(set) var hasEnded = false

    private let currentGroupID: DockGroup.ID?
    private let quittingGroupIDs: Set<DockGroup.ID>

    /// The switcher over `groups` — the active groups in the store's order (`GroupStore.groups`).
    /// Groups listed in `archivedIDs` are left out even if passed. `nil` when no group is left: the
    /// panel doesn't open (§7).
    ///
    /// The selection starts as `opening` says (§4.2); `.click` opens in click mode, the others in
    /// chord mode.
    public init?(groups: [DockGroup], archivedIDs: Set<DockGroup.ID> = [], current: DockGroup.ID?, openedAt: Date, opening: Opening = .click) {
        let active = groups.filter { !archivedIDs.contains($0.id) }
        guard !active.isEmpty else { return nil }
        let current = current.flatMap { id in active.contains { $0.id == id } ? id : nil }
        rows = active.enumerated().map { index, group in
            Row(
                id: group.id,
                name: group.name,
                emoji: group.emoji,
                isCurrent: group.id == current,
                digit: index < Self.digitCount ? index + 1 : nil
            )
        }
        currentGroupID = current
        // Start quits apps only when a group is current and it isn't the one started.
        quittingGroupIDs = current == nil ? [] : Set(active.filter { $0.switching.onStart == .quitPreviousGroup && $0.id != current }.map(\.id))
        let currentIndex = current.flatMap { id in active.firstIndex { $0.id == id } }
        switch opening {
        case .click:
            selectedIndex = currentIndex ?? 0
            mode = .click
        case .forward(let previous):
            if let previous, previous != current, let index = active.firstIndex(where: { $0.id == previous }) {
                selectedIndex = index
            } else {
                selectedIndex = currentIndex.map { ($0 + 1) % active.count } ?? 0
            }
            mode = .chord
        case .backward:
            selectedIndex = currentIndex.map { ($0 - 1 + active.count) % active.count } ?? active.count - 1
            mode = .chord
        }
        self.openedAt = openedAt
    }

    /// The selected row.
    public var selection: Row { rows[selectedIndex] }

    /// Whether Start of the selection would quit the current group's apps.
    public var selectionStartQuitsApps: Bool { quittingGroupIDs.contains(selection.id) }

    // MARK: - Moving

    /// Tab: the next row, from the last back to the first.
    public mutating func next() {
        guard !hasEnded else { return }
        selectedIndex = (selectedIndex + 1) % rows.count
    }

    /// ⇧Tab: the previous row, from the first to the last.
    public mutating func previous() {
        guard !hasEnded else { return }
        selectedIndex = (selectedIndex - 1 + rows.count) % rows.count
    }

    /// ↓ (or → in left-to-right layouts): the next row; stays on the last.
    public mutating func moveDown() {
        guard !hasEnded else { return }
        selectedIndex = min(selectedIndex + 1, rows.count - 1)
    }

    /// ↑: the previous row; stays on the first.
    public mutating func moveUp() {
        guard !hasEnded else { return }
        selectedIndex = max(selectedIndex - 1, 0)
    }

    /// 1–9: selects that row without committing. A digit past the last row does nothing; returns
    /// whether the selection moved there.
    @discardableResult
    public mutating func select(digit: Int) -> Bool {
        guard !hasEnded, let index = rows.firstIndex(where: { $0.digit == digit }) else { return false }
        selectedIndex = index
        return true
    }

    /// A click on a row selects it; returns whether it's in the list.
    @discardableResult
    public mutating func select(id: DockGroup.ID) -> Bool {
        guard !hasEnded, let index = rows.firstIndex(where: { $0.id == id }) else { return false }
        selectedIndex = index
        return true
    }

    // MARK: - Ending

    /// Return (`.start`), ⌘Return (`.openAll`), or a click at `date`.
    ///
    /// Start of a group that would quit apps, less than `quickTapInterval` after the panel
    /// appeared, yields `.guardQuit` once and leaves the switcher open; the next commit goes
    /// through. Open All never quits, so it's never held.
    public mutating func commit(_ choice: Choice, at date: Date) -> Outcome {
        guard !hasEnded else { return .none }
        if choice == .start, selectionStartQuitsApps, !isQuitGuardShown, Self.isQuickTap(date.timeIntervalSince(openedAt)) {
            isQuitGuardShown = true
            // No key is held for it any more: Return or a click goes on.
            mode = .click
            return .guardQuit
        }
        hasEnded = true
        return .commit(Commit(groupID: selection.id, choice: choice))
    }

    /// ⌃ or ⌥ was released in chord mode at `date`: commits Start, or Open All when ⌘ was held
    /// (decision S3), through the quick-tap guard like `commit`. Does nothing in click mode.
    public mutating func release(commandHeld: Bool, at date: Date) -> Outcome {
        guard !hasEnded, mode == .chord else { return .none }
        return commit(commandHeld ? .openAll : .start, at: date)
    }

    /// Whether `elapsed` is under `quickTapInterval`, in whole milliseconds, so adding 0.4 s to a
    /// date and subtracting it again counts as 0.4 s.
    static func isQuickTap(_ elapsed: TimeInterval) -> Bool {
        (elapsed * 1000).rounded() < (quickTapInterval * 1000).rounded()
    }

    /// Esc, a click outside, losing key status, lock, sleep, a display change: nothing runs.
    public mutating func cancel() -> Outcome {
        guard !hasEnded else { return .none }
        hasEnded = true
        return .cancel
    }

    /// The group list changed while the switcher was open (a group added, deleted, archived,
    /// renamed, reordered, or its settings changed): cancel (§5.1, §7). Returns `.none` when the
    /// list still yields the same rows and Start settings.
    public mutating func groupsChanged(to groups: [DockGroup], archivedIDs: Set<DockGroup.ID> = []) -> Outcome {
        guard !hasEnded else { return .none }
        let same = Self(groups: groups, archivedIDs: archivedIDs, current: currentGroupID, openedAt: openedAt)
        guard let same, same.rows == rows, same.quittingGroupIDs == quittingGroupIDs else { return cancel() }
        return .none
    }
}
