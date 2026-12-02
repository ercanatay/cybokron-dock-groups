import AppKit
import DockGroupsCore
import SwiftUI

/// The group switcher's HUD panel (docs/design/group-switcher.md §4.1): borderless and
/// non-activating like `PopupPanel`, so the app the user was in stays frontmost while the panel
/// takes the keyboard; on every Space and over full-screen apps (S5), above the group popup.
final class GroupSwitcherPanel: NSPanel {
    /// Above the popup (`.floating`) and full-screen windows; the panel closes before Start runs, so
    /// it never covers an authentication prompt or an alert of the app.
    static let panelLevel: NSWindow.Level = .popUpMenu
    static let panelCollectionBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: GroupSwitcherView.width, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = Self.panelLevel
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        collectionBehavior = Self.panelCollectionBehavior
        setAccessibilityLabel(L10n.MenuBar.groupsHeader)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Puts the switcher on screen and turns what happens around it into its inputs: keys while it's
/// key, clicks on rows, and the cancel paths (§5.1) — Esc, a click outside, losing key status,
/// a screen lock, sleep, a fast user switch and a display change. Nothing here runs a group.
@MainActor
final class GroupSwitcherPanelController: NSObject, GroupSwitcherPresenting, NSWindowDelegate {
    var onInput: ((GroupSwitcherInput) -> Void)?
    var onClick: ((DockGroup.ID, GroupSwitcherState.Choice) -> Void)?
    var onCancel: ((GroupSwitcherController.CancelReason) -> Void)?

    private lazy var panel: GroupSwitcherPanel = {
        let panel = GroupSwitcherPanel()
        panel.delegate = self
        return panel
    }()
    private var eventMonitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func present(_ model: GroupSwitcherModel) {
        let view = GroupSwitcherView(model: model) { [weak self] id, choice in self?.onClick?(id, choice) }
        let hostingView = FirstMouseHostingView(rootView: view)
        hostingView.sizingOptions = []
        let container = PopupContainerView(content: hostingView)
        panel.contentView = container
        let isDark = panel.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        container.apply(usesFrostedGlass: true, border: (isDark ? PanelPalette.dark : PanelPalette.light).border)

        let size = NSSize(width: GroupSwitcherView.width, height: GroupSwitcherView.height(rowCount: model.state.rows.count))
        panel.setFrame(Self.frame(size: size, on: Self.screenWithPointer()), display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        installMonitors()
    }

    func dismiss() {
        removeMonitors()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func selectionChanged(_ model: GroupSwitcherModel) {
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [.announcement: model.state.selection.name, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible else { return }
        onCancel?(.lostKey)
    }

    // MARK: - Placement

    /// The screen with the mouse pointer: the focused window's screen can't be read without
    /// Accessibility (§4.1).
    private static func screenWithPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }

    /// Centred in the screen's visible frame.
    static func frame(size: NSSize, on screen: NSScreen?) -> NSRect {
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: size.width, height: size.height)
        return NSRect(
            x: (visible.midX - size.width / 2).rounded(),
            y: (visible.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }

    // MARK: - Events

    private func installMonitors() {
        guard eventMonitors.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let keyCode = event.keyCode
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isKeyWindow else { return false }
                let isRightToLeft = NSApp.userInterfaceLayoutDirection == .rightToLeft
                guard let input = GroupSwitcherKeys.input(keyCode: keyCode, modifiers: modifiers, isRightToLeft: isRightToLeft) else {
                    // ⌘ shortcuts (⌘Q, ⌘,) pass; other keys are swallowed so they don't beep.
                    return !modifiers.contains(.command)
                }
                self.onInput?(input)
                return true
            }
            return handled ? nil : event
        }) {
            eventMonitors.append(monitor)
        }
        // Clicks in the app's other windows (the menu bar item, the group window).
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] event in
            let windowNumber = event.windowNumber
            MainActor.assumeIsolated {
                guard let self, windowNumber != self.panel.windowNumber else { return }
                self.onCancel?(.outsideClick)
            }
            return event
        }) {
            eventMonitors.append(monitor)
        }
        // Clicks in other apps, the Desktop and the Dock; reading clicks needs no permission.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.onCancel?(.outsideClick) }
        }) {
            eventMonitors.append(monitor)
        }

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification, .sleep)
        observe(workspace, NSWorkspace.screensDidSleepNotification, .sleep)
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification, .screenLocked)
        observe(DistributedNotificationCenter.default(), ScreenLockSource.lockedNotification, .screenLocked)
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification, .displayChanged)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ reason: GroupSwitcherController.CancelReason) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onCancel?(reason) }
        }
        observers.append((center, observer))
    }

    private func removeMonitors() {
        for monitor in eventMonitors {
            NSEvent.removeMonitor(monitor)
        }
        eventMonitors = []
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers = []
    }
}
