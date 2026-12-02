import AppKit
import Foundation
import Testing
@testable import CybokronDockGroups
@testable import DockGroupsCore

/// The group switcher's chord mode in the app (docs/design/group-switcher.md §5.1): ⌃⌥Tab opens it
/// and moves the selection, releasing ⌃ or ⌥ starts the selection, ⌘ held then opens all, Esc
/// cancels, and the modifier watcher runs only while chord mode lasts. Also Show Groups' tooltip.
@Suite("Group switcher: chord mode and release")
@MainActor
struct GroupSwitcherChordTests {
    nonisolated private static let coding = DockGroup(name: "Coding", emoji: "💻")
    nonisolated private static let design = DockGroup(name: "Design", emoji: "🎨")
    nonisolated private static let writing = DockGroup(name: "Writing", emoji: "✍️")
    private static let focus = DockGroup(name: "Focus", emoji: "🎯", switching: GroupSwitching(onStart: .quitPreviousGroup))
    private static let held: NSEvent.ModifierFlags = [.control, .option]

    @MainActor
    final class FakeModifiers: GroupSwitcherModifierWatching {
        var onChange: (@MainActor (NSEvent.ModifierFlags) -> Void)?
        var startCount = 0
        var stopCount = 0
        /// What `start` reports at once (the keys as they are when the panel shows).
        var initial: NSEvent.ModifierFlags = [.control, .option]

        var isWatching: Bool { onChange != nil }

        func start(_ onChange: @escaping @MainActor (NSEvent.ModifierFlags) -> Void) {
            startCount += 1
            self.onChange = onChange
            onChange(initial)
        }

        func stop() {
            stopCount += 1
            onChange = nil
        }

        func send(_ modifiers: NSEvent.ModifierFlags) { onChange?(modifiers) }
    }

    @MainActor
    final class Rig {
        var groups: [DockGroup]
        var current: DockGroup.ID?
        var clock = Date(timeIntervalSinceReferenceDate: 5_000)
        var started: [(DockGroup.ID, TransitionTrigger)] = []
        var opened: [(DockGroup.ID, LaunchSource)] = []
        let presenter = GroupSwitcherControllerTests.FakePresenter()
        let modifiers = FakeModifiers()
        lazy var controller = GroupSwitcherController(
            actions: .init(
                groups: { [unowned self] in self.groups },
                currentGroupID: { [unowned self] in self.current },
                start: { [unowned self] group, trigger in self.started.append((group.id, trigger)) },
                openAll: { [unowned self] group, source in self.opened.append((group.id, source)) },
                willShow: {}
            ),
            presenter: presenter,
            modifiers: modifiers,
            now: { [unowned self] in self.clock }
        )

        init(groups: [DockGroup] = [GroupSwitcherChordTests.coding, GroupSwitcherChordTests.design, GroupSwitcherChordTests.writing], current: DockGroup.ID? = nil) {
            self.groups = groups
            self.current = current
        }

        func advance(_ seconds: TimeInterval) { clock = clock.addingTimeInterval(seconds) }
        var selection: DockGroup.ID? { controller.model?.state.selection.id }
    }

    // MARK: - Opening and moving

    @Test func theHotKeyOpensChordModeOnThePreviousGroup() throws {
        let rig = Rig(current: Self.writing.id)
        #expect(rig.controller.hotKeyPressed(.forward, previousGroupID: Self.coding.id))
        let model = try #require(rig.presenter.presented.first)
        #expect(model.state.mode == .chord)
        #expect(model.state.selection.id == Self.coding.id)
        #expect(rig.modifiers.startCount == 1)
        #expect(rig.modifiers.isWatching)
        #expect(rig.started.isEmpty, "the keys are still held")
    }

    @Test func moreTabPressesMoveTheSelection() {
        let rig = Rig(current: Self.coding.id)
        rig.controller.hotKeyPressed(.forward)
        #expect(rig.selection == Self.design.id)
        #expect(rig.controller.hotKeyPressed(.forward))
        #expect(rig.selection == Self.writing.id)
        rig.controller.hotKeyPressed(.forward)
        #expect(rig.selection == Self.coding.id, "wraps")
        rig.controller.hotKeyPressed(.backward)
        #expect(rig.selection == Self.writing.id)
        #expect(rig.presenter.presented.count == 1, "opened once")
        #expect(rig.modifiers.startCount == 1)
    }

    @Test func backwardOpensOnTheRowBeforeTheCurrentGroup() {
        let rig = Rig(current: Self.design.id)
        rig.controller.hotKeyPressed(.backward)
        #expect(rig.selection == Self.coding.id)
    }

    @Test func withoutGroupsTheHotKeyOpensNothing() {
        let rig = Rig(groups: [])
        #expect(!rig.controller.hotKeyPressed(.forward))
        #expect(rig.presenter.presented.isEmpty)
        #expect(rig.modifiers.startCount == 0)
    }

    // MARK: - Release

    @Test func releasingStartsTheSelectionAsTheUsersClick() {
        let rig = Rig(current: Self.coding.id)
        rig.controller.hotKeyPressed(.forward)
        rig.advance(1)
        rig.modifiers.send([.control, .option, .shift])
        #expect(rig.started.isEmpty, "still held")
        rig.modifiers.send(.option)
        #expect(rig.started.map(\.0) == [Self.design.id])
        #expect(rig.started.map(\.1) == [.userAction])
        #expect(rig.opened.isEmpty)
        #expect(!rig.controller.isShown)
        #expect(rig.presenter.dismissCount == 1)
        #expect(!rig.modifiers.isWatching, "the watcher stops with the panel")
        #expect(rig.modifiers.stopCount == 1)
    }

    @Test func eitherKeyGoingUpFirstCommits() {
        for remaining in [NSEvent.ModifierFlags.control, .option, []] {
            let rig = Rig(current: Self.coding.id)
            rig.controller.hotKeyPressed(.forward)
            rig.advance(1)
            rig.modifiers.send(remaining)
            #expect(rig.started.map(\.0) == [Self.design.id], "\(remaining)")
        }
    }

    @Test func commandHeldAtReleaseOpensAll() {
        let rig = Rig(current: Self.coding.id)
        rig.controller.hotKeyPressed(.forward)
        rig.modifiers.send([.control, .option, .command])
        #expect(rig.opened.isEmpty)
        rig.modifiers.send([.option, .command])
        #expect(rig.opened.map(\.0) == [Self.design.id])
        #expect(rig.opened.map(\.1) == [.userAction])
        #expect(rig.started.isEmpty)
    }

    @Test func keysAlreadyUpWhenItShowsCommitAtOnce() {
        let rig = Rig(current: Self.coding.id)
        rig.modifiers.initial = []
        rig.controller.hotKeyPressed(.forward)
        #expect(rig.started.map(\.0) == [Self.design.id])
        #expect(!rig.controller.isShown)
        #expect(!rig.modifiers.isWatching)
    }

    @Test func escapeCancelsWhileHeldAndALaterReleaseDoesNothing() {
        let rig = Rig(current: Self.coding.id)
        rig.controller.hotKeyPressed(.forward)
        let watcherCallback = rig.modifiers.onChange
        rig.controller.handle(.cancel)
        #expect(!rig.controller.isShown)
        #expect(!rig.modifiers.isWatching)
        #expect(rig.modifiers.stopCount == 1)
        // A late event from before the watcher stopped.
        watcherCallback?([])
        rig.modifiers.send([])
        #expect(rig.started.isEmpty && rig.opened.isEmpty)
    }

    @Test func everyCancelStopsTheWatcher() {
        let reasons: [GroupSwitcherController.CancelReason] = [.escape, .outsideClick, .lostKey, .screenLocked, .sleep, .displayChanged, .menuOpened, .recording]
        for reason in reasons {
            let rig = Rig()
            rig.controller.hotKeyPressed(.forward)
            rig.controller.cancel(reason: reason)
            #expect(!rig.modifiers.isWatching, "\(reason)")
            #expect(rig.started.isEmpty && rig.opened.isEmpty)
        }
        let rig = Rig()
        rig.controller.hotKeyPressed(.forward)
        rig.controller.groupsChanged([Self.coding])
        #expect(!rig.modifiers.isWatching)
    }

    @Test func aQuickReleaseOnAQuittingGroupKeepsItOpenInClickMode() throws {
        let rig = Rig(groups: [Self.coding, Self.focus], current: Self.coding.id)
        rig.controller.hotKeyPressed(.forward)
        rig.advance(0.1)
        rig.modifiers.send([])
        #expect(rig.started.isEmpty)
        #expect(rig.controller.isShown)
        let model = try #require(rig.presenter.presented.first)
        #expect(model.state.mode == .click)
        #expect(model.state.isQuitGuardShown)
        #expect(!rig.modifiers.isWatching, "no key is held for it any more")
        rig.controller.handle(.commit(.start))
        #expect(rig.started.map(\.0) == [Self.focus.id])
    }

    @Test func showGroupsOpensClickModeWithoutTheWatcher() {
        let rig = Rig()
        rig.controller.show()
        #expect(rig.modifiers.startCount == 0)
        rig.controller.modifiersChanged([])
        #expect(rig.controller.isShown, "releasing keys means nothing in click mode")
        #expect(rig.started.isEmpty)
        // ⌃⌥Tab while it's open moves the selection.
        rig.controller.hotKeyPressed(.forward)
        #expect(rig.selection == Self.design.id)
    }

    @Test func itNeverClosesByItselfWhileHeld() {
        let rig = Rig()
        rig.controller.hotKeyPressed(.forward)
        rig.advance(3600)
        rig.modifiers.send(Self.held)
        #expect(rig.controller.isShown)
        #expect(rig.started.isEmpty)
    }

    // MARK: - Reading the keys

    @Test func releaseNeedsControlAndOptionHeld() {
        #expect(GroupSwitcherChord.release(for: [.control, .option]) == nil)
        #expect(GroupSwitcherChord.release(for: [.control, .option, .shift, .command]) == nil)
        #expect(GroupSwitcherChord.release(for: .control) == .start)
        #expect(GroupSwitcherChord.release(for: .option) == .start)
        #expect(GroupSwitcherChord.release(for: []) == .start)
        #expect(GroupSwitcherChord.release(for: [.option, .command]) == .openAll)
        #expect(GroupSwitcherChord.release(for: .command) == .openAll)
    }

    @Test func eventSourceFlagsMapToModifiers() {
        #expect(GroupSwitcherChord.modifiers(from: [.maskControl, .maskAlternate]) == [.control, .option])
        #expect(GroupSwitcherChord.modifiers(from: [.maskCommand, .maskShift, .maskAlphaShift]) == [.command, .shift])
        #expect(GroupSwitcherChord.modifiers(from: []) == [])
    }

    @Test func theRealWatcherCleansUp() {
        final class Count { var value = 0 }
        let watcher = GroupSwitcherModifierWatcher()
        let reports = Count()
        watcher.start { _ in reports.value += 1 }
        #expect(watcher.isWatching)
        #expect(reports.value == 1, "reads the keys at once")
        watcher.stop()
        #expect(!watcher.isWatching)
        watcher.stop()
        #expect(GroupSwitcherModifierWatcher.pollInterval == 0.03)
    }

    // MARK: - Show Groups

    @Test func showGroupsToolTipShowsTheKeysOrWhyNot() {
        #expect(StatusBarController.groupSwitcherToolTip(.on)?.hasPrefix("⌃⌥") == true)
        #expect(StatusBarController.groupSwitcherToolTip(.off) == nil)
        #expect(StatusBarController.groupSwitcherToolTip(.unavailable(-9878)) == GroupSwitcherShortcutStatus.unavailable(-9878).message)
        #expect(StatusBarController.groupSwitcherToolTip(.system) == GroupSwitcherShortcutStatus.system.message)
        #expect(L10n.Switcher.showGroups == "Show Groups")
    }
}
