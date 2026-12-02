import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import CybokronDockGroups
@testable import DockGroupsCore

/// The group switcher's controller, keys and panel (docs/design/group-switcher.md §4–§7): what a
/// key or click does, that commits run the existing Start and Open All as the user's click, the
/// quick-tap guard with a fake clock, and that nothing opens without groups.
@Suite("Group switcher: controller and panel")
@MainActor
struct GroupSwitcherControllerTests {
    private static let coding = DockGroup(name: "Coding", emoji: "💻")
    private static let design = DockGroup(name: "Design", emoji: "🎨")
    private static let focus = DockGroup(name: "Focus", emoji: "🎯", switching: GroupSwitching(onStart: .quitPreviousGroup))

    @MainActor
    final class FakePresenter: GroupSwitcherPresenting {
        var presented: [GroupSwitcherModel] = []
        var dismissCount = 0
        var selectionChanges = 0
        func present(_ model: GroupSwitcherModel) { presented.append(model) }
        func dismiss() { dismissCount += 1 }
        func selectionChanged(_ model: GroupSwitcherModel) { selectionChanges += 1 }
    }

    @MainActor
    final class Rig {
        var groups: [DockGroup]
        var current: DockGroup.ID?
        var clock = Date(timeIntervalSinceReferenceDate: 5_000)
        var started: [(DockGroup.ID, TransitionTrigger)] = []
        var opened: [(DockGroup.ID, LaunchSource)] = []
        var willShowCount = 0
        let presenter = FakePresenter()
        lazy var controller = GroupSwitcherController(
            actions: .init(
                groups: { [unowned self] in self.groups },
                currentGroupID: { [unowned self] in self.current },
                start: { [unowned self] group, trigger in self.started.append((group.id, trigger)) },
                openAll: { [unowned self] group, source in self.opened.append((group.id, source)) },
                willShow: { [unowned self] in self.willShowCount += 1 }
            ),
            presenter: presenter,
            now: { [unowned self] in self.clock }
        )

        init(groups: [DockGroup], current: DockGroup.ID? = nil) {
            self.groups = groups
            self.current = current
        }

        func advance(_ seconds: TimeInterval) { clock = clock.addingTimeInterval(seconds) }
    }

    // MARK: - Opening

    @Test func noGroupsOpensNothing() {
        let rig = Rig(groups: [])
        #expect(!rig.controller.show())
        #expect(!rig.controller.isShown)
        #expect(rig.presenter.presented.isEmpty)
        #expect(rig.willShowCount == 0)
    }

    @Test func showsTheListWithDetailsAndClosesThePopupFirst() throws {
        let rig = Rig(groups: [Self.coding, Self.design], current: Self.coding.id)
        #expect(rig.controller.show())
        #expect(rig.willShowCount == 1)
        let model = try #require(rig.presenter.presented.first)
        #expect(model.state.rows.map(\.name) == ["Coding", "Design"])
        #expect(model.state.selection.id == Self.coding.id)
        rig.controller.handle(.next)
        #expect(model.detail == SwitchingOffer.start(Self.design, current: Self.coding).help)
        #expect(!rig.controller.show(), "already open")
    }

    // MARK: - Commits

    @Test func returnStartsAsTheUsersClick() {
        let rig = Rig(groups: [Self.coding, Self.design])
        rig.controller.show()
        rig.advance(1)
        rig.controller.handle(.next)
        rig.controller.handle(.commit(.start))
        #expect(rig.started.map(\.0) == [Self.design.id])
        #expect(rig.started.map(\.1) == [.userAction])
        #expect(rig.opened.isEmpty)
        #expect(rig.presenter.dismissCount == 1)
        #expect(!rig.controller.isShown)
    }

    @Test func commandReturnOpensAllAsTheUsersClick() {
        let rig = Rig(groups: [Self.coding, Self.design])
        rig.controller.show()
        rig.controller.handle(.commit(.openAll))
        #expect(rig.opened.map(\.0) == [Self.coding.id])
        #expect(rig.opened.map(\.1) == [.userAction])
        #expect(rig.started.isEmpty)
    }

    @Test func aClickStartsThatRow() {
        let rig = Rig(groups: [Self.coding, Self.design])
        rig.controller.show()
        rig.advance(1)
        rig.controller.click(Self.design.id, choice: .start)
        #expect(rig.started.map(\.0) == [Self.design.id])
        #expect(rig.started.map(\.1) == [.userAction])
    }

    @Test func escapeCancelsAndRunsNothing() {
        let rig = Rig(groups: [Self.coding, Self.design])
        rig.controller.show()
        rig.controller.handle(.cancel)
        #expect(!rig.controller.isShown)
        #expect(rig.presenter.dismissCount == 1)
        rig.controller.handle(.commit(.start))
        #expect(rig.started.isEmpty && rig.opened.isEmpty)
    }

    @Test func everyCancelReasonRunsNothing() {
        let reasons: [GroupSwitcherController.CancelReason] = [.escape, .outsideClick, .lostKey, .screenLocked, .sleep, .displayChanged, .menuOpened, .requested]
        for reason in reasons {
            let rig = Rig(groups: [Self.coding])
            rig.controller.show()
            rig.controller.cancel(reason: reason)
            #expect(!rig.controller.isShown)
            #expect(rig.started.isEmpty && rig.opened.isEmpty)
        }
    }

    @Test func digitsJumpWithoutCommitting() throws {
        let rig = Rig(groups: [Self.coding, Self.design, Self.focus])
        rig.controller.show()
        rig.controller.handle(.digit(3))
        let model = try #require(rig.presenter.presented.first)
        #expect(model.state.selection.id == Self.focus.id)
        #expect(rig.presenter.selectionChanges == 1)
        rig.controller.handle(.digit(7))
        #expect(model.state.selection.id == Self.focus.id)
        #expect(rig.started.isEmpty)
        #expect(rig.controller.isShown)
    }

    @Test func aChangedListCancels() {
        let rig = Rig(groups: [Self.coding, Self.design])
        rig.controller.show()
        rig.controller.groupsChanged([Self.coding])
        #expect(!rig.controller.isShown)
        #expect(rig.presenter.dismissCount == 1)
    }

    @Test func aGroupGoneBeforeTheCommitRunsNothing() {
        let rig = Rig(groups: [Self.coding, Self.design])
        rig.controller.show()
        rig.groups = [Self.design]
        rig.controller.handle(.commit(.start))
        #expect(rig.started.isEmpty)
        #expect(!rig.controller.isShown)
    }

    @Test func itNeverClosesByItself() {
        let rig = Rig(groups: [Self.coding])
        rig.controller.show()
        rig.advance(3600)
        #expect(rig.controller.isShown)
        #expect(rig.presenter.dismissCount == 0)
    }

    // MARK: - Quick-tap guard (fake clock)

    @Test func aQuickReturnOnAQuittingGroupAsksAgain() throws {
        let rig = Rig(groups: [Self.coding, Self.focus], current: Self.coding.id)
        rig.controller.show()
        rig.controller.handle(.next)
        rig.advance(0.2)
        rig.controller.handle(.commit(.start))
        #expect(rig.started.isEmpty)
        #expect(rig.controller.isShown)
        let model = try #require(rig.presenter.presented.first)
        #expect(model.state.isQuitGuardShown)
        rig.controller.handle(.commit(.start))
        #expect(rig.started.map(\.0) == [Self.focus.id])
        #expect(rig.started.map(\.1) == [.userAction])
    }

    @Test func aReturnAfterTheGuardIntervalStartsAtOnce() {
        let rig = Rig(groups: [Self.coding, Self.focus], current: Self.coding.id)
        rig.controller.show()
        rig.controller.handle(.next)
        rig.advance(0.4)
        rig.controller.handle(.commit(.start))
        #expect(rig.started.map(\.0) == [Self.focus.id])
    }

    @Test func aQuickReturnThatOnlyHidesStartsAtOnce() {
        let rig = Rig(groups: [Self.coding, Self.design], current: Self.coding.id)
        rig.controller.show()
        rig.controller.handle(.next)
        rig.advance(0.05)
        rig.controller.handle(.commit(.start))
        #expect(rig.started.map(\.0) == [Self.design.id])
    }

    @Test func aQuickClickOnAQuittingGroupAsksAgain() {
        let rig = Rig(groups: [Self.coding, Self.focus], current: Self.coding.id)
        rig.controller.show()
        rig.advance(0.1)
        rig.controller.click(Self.focus.id, choice: .start)
        #expect(rig.started.isEmpty)
        rig.controller.click(Self.focus.id, choice: .start)
        #expect(rig.started.map(\.0) == [Self.focus.id])
    }

    // MARK: - Keys

    @Test func keysMapToInputs() {
        let none: NSEvent.ModifierFlags = []
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_Tab), modifiers: none) == .next)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_Tab), modifiers: .shift) == .previous)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_Tab), modifiers: .command) == nil, "⌘Tab is the system's")
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_DownArrow), modifiers: .function) == .down)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_UpArrow), modifiers: .function) == .up)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_RightArrow), modifiers: none) == .down)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_LeftArrow), modifiers: none) == .up)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_RightArrow), modifiers: none, isRightToLeft: true) == .up)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_LeftArrow), modifiers: none, isRightToLeft: true) == .down)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_Escape), modifiers: none) == .cancel)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_ANSI_Q), modifiers: .command) == nil, "⌘Q passes")
    }

    @Test func returnStartsAndCommandOrOptionReturnOpensAll() {
        for key in [kVK_Return, kVK_ANSI_KeypadEnter].map(UInt16.init) {
            #expect(GroupSwitcherKeys.input(keyCode: key, modifiers: []) == .commit(.start))
            #expect(GroupSwitcherKeys.input(keyCode: key, modifiers: .command) == .commit(.openAll))
            #expect(GroupSwitcherKeys.input(keyCode: key, modifiers: .option) == .commit(.openAll))
            #expect(GroupSwitcherKeys.input(keyCode: key, modifiers: .shift) == .commit(.start))
        }
        #expect(GroupSwitcherKeys.choice(for: []) == .start)
        #expect(GroupSwitcherKeys.choice(for: .command) == .openAll)
        #expect(GroupSwitcherKeys.choice(for: .option) == .openAll)
    }

    @Test func digitKeysSelectByPhysicalKey() {
        let row = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        let keypad = [kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9]
        for (index, keys) in zip(row, keypad).enumerated() {
            #expect(GroupSwitcherKeys.input(keyCode: UInt16(keys.0), modifiers: []) == .digit(index + 1))
            #expect(GroupSwitcherKeys.input(keyCode: UInt16(keys.1), modifiers: .numericPad) == .digit(index + 1))
            // ⇧ digits on layouts like AZERTY are still the physical key.
            #expect(GroupSwitcherKeys.input(keyCode: UInt16(keys.0), modifiers: .shift) == .digit(index + 1))
        }
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_ANSI_0), modifiers: []) == nil)
        #expect(GroupSwitcherKeys.input(keyCode: UInt16(kVK_ANSI_1), modifiers: .command) == nil)
    }

    // MARK: - Panel

    @Test func thePanelDoesNotActivateAndShowsOverFullScreenApps() {
        let panel = GroupSwitcherPanel()
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(!panel.becomesKeyOnlyIfNeeded)
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.level.rawValue > NSWindow.Level.floating.rawValue, "above the group popup")
        #expect(panel.level == GroupSwitcherPanel.panelLevel)
    }

    @Test func thePanelIsCentredOnTheScreen() {
        let frame = GroupSwitcherPanelController.frame(size: NSSize(width: 380, height: 200), on: nil)
        #expect(frame.size == NSSize(width: 380, height: 200))
        let screen = NSScreen.main
        if let screen {
            let centred = GroupSwitcherPanelController.frame(size: NSSize(width: 380, height: 200), on: screen)
            #expect(abs(centred.midX - screen.visibleFrame.midX) <= 1)
            #expect(abs(centred.midY - screen.visibleFrame.midY) <= 1)
        }
    }

    @Test func theListShowsAtMostTwelveRows() {
        #expect(GroupSwitcherView.height(rowCount: 30) == GroupSwitcherView.height(rowCount: 12))
        #expect(GroupSwitcherView.height(rowCount: 3) < GroupSwitcherView.height(rowCount: 4))
    }
}
