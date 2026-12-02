import Foundation
import Testing
@testable import DockGroupsCore

/// The group switcher's state (docs/design/group-switcher.md §4.2–§4.4, §7, §9.1): order,
/// selection, wrapping, digits, commit and cancel, and the quick-tap quit guard.
@Suite("Group switcher: state")
struct GroupSwitcherStateTests {
    private static let opened = Date(timeIntervalSinceReferenceDate: 1_000)
    private static let coding = DockGroup(name: "Coding", emoji: "💻")
    private static let design = DockGroup(name: "Design", emoji: "🎨")
    private static let writing = DockGroup(name: "Writing", emoji: "✍️")
    private static let quitting = DockGroup(name: "Focus", emoji: "🎯", switching: GroupSwitching(onStart: .quitPreviousGroup))
    private static let groups = [coding, design, writing]

    private func state(_ groups: [DockGroup] = groups, current: DockGroup.ID? = nil, archived: Set<DockGroup.ID> = []) throws -> GroupSwitcherState {
        try #require(GroupSwitcherState(groups: groups, archivedIDs: archived, current: current, openedAt: Self.opened))
    }

    private func at(_ seconds: TimeInterval) -> Date { Self.opened.addingTimeInterval(seconds) }

    // MARK: - Rows

    @Test func rowsFollowTheStoreOrder() throws {
        let state = try state()
        #expect(state.rows.map(\.id) == Self.groups.map(\.id))
        #expect(state.rows.map(\.name) == ["Coding", "Design", "Writing"])
        #expect(state.rows.map(\.emoji) == ["💻", "🎨", "✍️"])
    }

    @Test func archivedGroupsAreLeftOut() throws {
        let state = try state(archived: [Self.design.id])
        #expect(state.rows.map(\.id) == [Self.coding.id, Self.writing.id])
        // The archived group can't be the current one either.
        let current = try self.state(current: Self.design.id, archived: [Self.design.id])
        #expect(current.rows.allSatisfy { !$0.isCurrent })
        #expect(current.selectedIndex == 0)
    }

    @Test func noActiveGroupOpensNothing() {
        #expect(GroupSwitcherState(groups: [], current: nil, openedAt: Self.opened) == nil)
        #expect(GroupSwitcherState(groups: [Self.coding], archivedIDs: [Self.coding.id], current: nil, openedAt: Self.opened) == nil)
    }

    @MainActor
    @Test func archivedGroupsOfTheStoreNeverReachIt() throws {
        // `GroupStore.groups` holds the active groups only: what the app passes in.
        let (store, _) = GroupStore.archiving()
        let kept = store.addGroup(named: "Kept")
        let archived = store.addGroup(named: "Archived")
        #expect(store.archiveGroup(archived.id) != nil)
        let state = try #require(GroupSwitcherState(groups: store.groups, current: nil, openedAt: Self.opened))
        #expect(state.rows.map(\.id) == [kept.id])
    }

    @Test func digitsGoToTheFirstNineRows() throws {
        let many = (1...11).map { DockGroup(name: "G\($0)") }
        let state = try state(many)
        #expect(state.rows.map(\.digit) == [1, 2, 3, 4, 5, 6, 7, 8, 9, nil, nil])
        for digit in 1...9 {
            #expect(state.rows[digit - 1].id == GroupShortcuts.group(forDigit: digit, in: many)?.id)
        }
    }

    @Test func theCurrentGroupIsMarkedAndSelected() throws {
        let state = try state(current: Self.design.id)
        #expect(state.rows.map(\.isCurrent) == [false, true, false])
        #expect(state.selection.id == Self.design.id)
        #expect(try self.state().selectedIndex == 0)
    }

    // MARK: - Moving

    @Test func tabWrapsBothWays() throws {
        var state = try state()
        state.next()
        state.next()
        #expect(state.selection.id == Self.writing.id)
        state.next()
        #expect(state.selection.id == Self.coding.id)
        state.previous()
        #expect(state.selection.id == Self.writing.id)
    }

    @Test func arrowsStopAtTheEnds() throws {
        var state = try state()
        state.moveUp()
        #expect(state.selectedIndex == 0)
        state.moveDown()
        state.moveDown()
        state.moveDown()
        #expect(state.selectedIndex == 2)
    }

    @Test func digitsSelectWithoutCommitting() throws {
        var state = try state()
        let selected = state.select(digit: 3)
        #expect(selected)
        #expect(state.selection.id == Self.writing.id)
        let selected2 = state.select(digit: 4)
        #expect(!selected2)
        #expect(state.selection.id == Self.writing.id)
        #expect(!state.hasEnded)
    }

    @Test func oneGroupStaysSelected() throws {
        var state = try state([Self.coding], current: Self.coding.id)
        state.next()
        state.previous()
        #expect(state.selection.id == Self.coding.id)
        let outcome = state.commit(.start, at: at(1))
        #expect(outcome == .commit(.init(groupID: Self.coding.id, choice: .start)))
    }

    // MARK: - Ending

    @Test func returnStartsAndCommandReturnOpensAll() throws {
        var start = try state()
        start.next()
        let outcome = start.commit(.start, at: at(1))
        #expect(outcome == .commit(.init(groupID: Self.design.id, choice: .start)))
        var openAll = try state()
        let outcome2 = openAll.commit(.openAll, at: at(1))
        #expect(outcome2 == .commit(.init(groupID: Self.coding.id, choice: .openAll)))
    }

    @Test func commitsAreTheUsersClick() {
        for choice in [GroupSwitcherState.Choice.start, .openAll] {
            let commit = GroupSwitcherState.Commit(groupID: Self.coding.id, choice: choice)
            #expect(commit.trigger == .userAction)
            #expect(commit.launchSource == .userAction)
        }
    }

    @Test func cancelRunsNothingAndEnds() throws {
        var state = try state()
        let outcome = state.cancel()
        #expect(outcome == .cancel)
        #expect(state.hasEnded)
        let outcome2 = state.cancel()
        #expect(outcome2 == .none)
        let outcome3 = state.commit(.start, at: at(5))
        #expect(outcome3 == .none)
        state.next()
        #expect(state.selectedIndex == 0)
    }

    @Test func aCommitEndsIt() throws {
        var state = try state()
        _ = state.commit(.start, at: at(1))
        let outcome = state.commit(.openAll, at: at(2))
        #expect(outcome == .none)
        let outcome2 = state.cancel()
        #expect(outcome2 == .none)
    }

    @Test func clickingARowSelectsIt() throws {
        var state = try state()
        let selected = state.select(id: Self.writing.id)
        #expect(selected)
        let selected2 = state.select(id: UUID())
        #expect(!selected2)
        #expect(state.selection.id == Self.writing.id)
    }

    @Test func noInactivityTimeout() throws {
        // Nothing in the state ends by itself: an hour later the same input still commits.
        var state = try state()
        #expect(!state.hasEnded)
        let outcome = state.commit(.start, at: at(3600))
        #expect(outcome == .commit(.init(groupID: Self.coding.id, choice: .start)))
    }

    // MARK: - List changes

    @Test func aChangedListCancels() throws {
        var renamed = Self.groups
        renamed[1].name = "Art"
        var state = try state()
        let outcome = state.groupsChanged(to: renamed)
        #expect(outcome == .cancel)
        var removed = try self.state()
        let outcome2 = removed.groupsChanged(to: [Self.coding])
        #expect(outcome2 == .cancel)
        var archived = try self.state()
        let outcome3 = archived.groupsChanged(to: Self.groups, archivedIDs: [Self.writing.id])
        #expect(outcome3 == .cancel)
        var emptied = try self.state()
        let outcome4 = emptied.groupsChanged(to: [])
        #expect(outcome4 == .cancel)
        var reordered = try self.state()
        let outcome5 = reordered.groupsChanged(to: Self.groups.reversed())
        #expect(outcome5 == .cancel)
    }

    @Test func aChangeOutsideTheListKeepsItOpen() throws {
        var changed = Self.groups
        changed[0].apps = [AppReference(bundleIdentifier: "com.apple.Safari", name: "Safari")]
        var state = try state()
        let outcome = state.groupsChanged(to: changed)
        #expect(outcome == .none)
        #expect(!state.hasEnded)
    }

    @Test func aChangedStartSettingCancels() throws {
        var changed = Self.groups
        changed[1].switching.onStart = .quitPreviousGroup
        var state = try state(current: Self.coding.id)
        let outcome = state.groupsChanged(to: changed)
        #expect(outcome == .cancel)
    }

    // MARK: - Quick-tap quit guard (S2)

    @Test func aQuickStartThatQuitsAsksAgain() throws {
        var state = try state([Self.coding, Self.quitting], current: Self.coding.id)
        state.next()
        #expect(state.selectionStartQuitsApps)
        let outcome = state.commit(.start, at: at(0.39))
        #expect(outcome == .guardQuit)
        #expect(state.isQuitGuardShown)
        #expect(!state.hasEnded)
        // The second commit goes through, however quick.
        let outcome2 = state.commit(.start, at: at(0.39))
        #expect(outcome2 == .commit(.init(groupID: Self.quitting.id, choice: .start)))
    }

    @Test func aStartAfterTheGuardIntervalGoesThrough() throws {
        var state = try state([Self.coding, Self.quitting], current: Self.coding.id)
        state.next()
        let outcome = state.commit(.start, at: at(GroupSwitcherState.quickTapInterval))
        #expect(outcome == .commit(.init(groupID: Self.quitting.id, choice: .start)))
        #expect(GroupSwitcherState.quickTapInterval == 0.4)
    }

    @Test func hidingStartsAreNeverHeld() throws {
        var state = try state(current: Self.coding.id)
        state.next()
        #expect(!state.selectionStartQuitsApps)
        let outcome = state.commit(.start, at: at(0.1))
        #expect(outcome == .commit(.init(groupID: Self.design.id, choice: .start)))
    }

    @Test func noCurrentGroupQuitsNothing() throws {
        var state = try state([Self.coding, Self.quitting])
        state.next()
        #expect(!state.selectionStartQuitsApps)
        let outcome = state.commit(.start, at: at(0.1))
        #expect(outcome == .commit(.init(groupID: Self.quitting.id, choice: .start)))
    }

    @Test func startingTheCurrentGroupQuitsNothing() throws {
        var state = try state([Self.coding, Self.quitting], current: Self.quitting.id)
        #expect(state.selection.id == Self.quitting.id)
        #expect(!state.selectionStartQuitsApps)
        let outcome = state.commit(.start, at: at(0.1))
        #expect(outcome == .commit(.init(groupID: Self.quitting.id, choice: .start)))
    }

    @Test func openAllIsNeverHeld() throws {
        var state = try state([Self.coding, Self.quitting], current: Self.coding.id)
        state.next()
        let outcome = state.commit(.openAll, at: at(0.1))
        #expect(outcome == .commit(.init(groupID: Self.quitting.id, choice: .openAll)))
    }
}

/// Chord mode (docs/design/group-switcher.md §4.2, §5.1): where ⌃⌥Tab and ⌃⌥⇧Tab put the selection,
/// and releasing the keys — Start, Open All with ⌘ (S3), the quick-tap guard turning it into click
/// mode, and no inactivity timeout.
@Suite("Group switcher: chord mode")
struct GroupSwitcherChordStateTests {
    private static let opened = Date(timeIntervalSinceReferenceDate: 1_000)
    private static let coding = DockGroup(name: "Coding")
    private static let design = DockGroup(name: "Design")
    private static let writing = DockGroup(name: "Writing")
    private static let quitting = DockGroup(name: "Focus", switching: GroupSwitching(onStart: .quitPreviousGroup))
    private static let groups = [coding, design, writing]

    private func state(_ groups: [DockGroup] = groups, current: DockGroup.ID? = nil, _ opening: GroupSwitcherState.Opening) throws -> GroupSwitcherState {
        try #require(GroupSwitcherState(groups: groups, current: current, openedAt: Self.opened, opening: opening))
    }

    private func at(_ seconds: TimeInterval) -> Date { Self.opened.addingTimeInterval(seconds) }

    @Test func forwardStartsOnThePreviousGroup() throws {
        let state = try state(current: Self.writing.id, .forward(previous: Self.coding.id))
        #expect(state.selection.id == Self.coding.id)
        #expect(state.mode == .chord)
    }

    @Test func forwardWithoutAListedPreviousGroupTakesTheNextRow() throws {
        #expect(try state(current: Self.coding.id, .forward(previous: nil)).selection.id == Self.design.id)
        #expect(try state(current: Self.writing.id, .forward(previous: nil)).selection.id == Self.coding.id, "wraps")
        let gone = DockGroup(name: "Gone").id
        #expect(try state(current: Self.design.id, .forward(previous: gone)).selection.id == Self.writing.id)
        #expect(try state(current: Self.design.id, .forward(previous: Self.design.id)).selection.id == Self.writing.id)
        #expect(try state(current: nil, .forward(previous: nil)).selection.id == Self.coding.id)
        #expect(try state([Self.coding], current: Self.coding.id, .forward(previous: nil)).selection.id == Self.coding.id)
    }

    @Test func backwardTakesTheRowBeforeTheCurrentGroupOrTheLast() throws {
        #expect(try state(current: Self.design.id, .backward).selection.id == Self.coding.id)
        #expect(try state(current: Self.coding.id, .backward).selection.id == Self.writing.id)
        #expect(try state(current: nil, .backward).selection.id == Self.writing.id)
        #expect(try state(current: nil, .backward).mode == .chord)
    }

    @Test func clickModeIsUnchanged() throws {
        let state = try state(current: Self.design.id, .click)
        #expect(state.mode == .click)
        #expect(state.selection.id == Self.design.id)
    }

    @Test func releaseStartsAndCommandReleaseOpensAll() throws {
        var start = try state(current: Self.coding.id, .forward(previous: nil))
        #expect(start.release(commandHeld: false, at: at(1)) == .commit(.init(groupID: Self.design.id, choice: .start)))
        #expect(start.release(commandHeld: false, at: at(2)) == .none, "ended")

        var openAll = try state(current: Self.coding.id, .forward(previous: nil))
        #expect(openAll.release(commandHeld: true, at: at(1)) == .commit(.init(groupID: Self.design.id, choice: .openAll)))
    }

    @Test func releaseDoesNothingInClickMode() throws {
        var state = try state(current: nil, .click)
        #expect(state.release(commandHeld: false, at: at(1)) == .none)
        #expect(!state.hasEnded)
    }

    @Test func aQuickReleaseOnAQuittingGroupTurnsIntoClickMode() throws {
        var state = try state([Self.coding, Self.quitting], current: Self.coding.id, .forward(previous: nil))
        #expect(state.selection.id == Self.quitting.id)
        #expect(state.release(commandHeld: false, at: at(0.2)) == .guardQuit)
        #expect(state.mode == .click)
        #expect(state.isQuitGuardShown)
        #expect(state.release(commandHeld: false, at: at(0.3)) == .none, "no key is held for it any more")
        #expect(state.commit(.start, at: at(0.5)) == .commit(.init(groupID: Self.quitting.id, choice: .start)))
    }

    @Test func aQuickCommandReleaseOpensAllAtOnce() throws {
        var state = try state([Self.coding, Self.quitting], current: Self.coding.id, .forward(previous: nil))
        #expect(state.release(commandHeld: true, at: at(0.05)) == .commit(.init(groupID: Self.quitting.id, choice: .openAll)))
    }

    @Test func escapeWhileHeldCancels() throws {
        var state = try state(current: Self.coding.id, .forward(previous: nil))
        #expect(state.cancel() == .cancel)
        #expect(state.release(commandHeld: false, at: at(1)) == .none)
    }
}
