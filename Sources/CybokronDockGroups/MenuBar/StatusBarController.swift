import AppKit
import DockGroupsCore

/// The menu bar item. Its menu lists the groups with their tiles: choosing one shows the group's
/// popup, choosing it with ⌥ held opens all of its apps right away, with ⇧⌥ held hides its
/// running apps, and with ⌃⌥ held starts it. While a group is current, the menu begins with it and
/// Finish. Below the groups, the Most Used
/// section lists the most launched apps: choosing one opens it, and the section's first item
/// shows them in a popup. New Group from Open Apps… reads the open apps — the app in front is still
/// the user's, as the menu doesn't activate this app — and shows the capture sheet. While any
/// trigger exists, Pause Triggers ▸ (For 1 Hour, Until Tomorrow, Until I Resume Them) — or Resume
/// Triggers with what the pause is — follows it, and Quit's tooltip says triggers don't run while
/// the app is quit.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    /// What the menu shows about triggers.
    struct TriggerMenu {
        /// "Triggers paused until 18:00"; `nil` while they run.
        let pauseDescription: String?
        let isPaused: Bool
        /// Quit's tooltip, when a trigger is on.
        let quitTooltip: String?
    }

    struct Actions {
        let showPopup: (DockGroup) -> Void
        let openAll: (DockGroup) -> Void
        let hideAll: (DockGroup) -> Void
        /// Start and Finish, the user's click.
        let start: (DockGroup) -> Void
        let finish: (DockGroup) -> Void
        /// What Start or Finish would do for the group, for their tooltips.
        let switchingOffer: (DockGroup) -> SwitchingOffer?
        /// The current group (`ContextSession.current`), `nil` when none is.
        let currentGroupID: () -> DockGroup.ID?
        let showMainWindow: () -> Void
        /// New Group from Open Apps…
        let captureNewGroup: () -> Void
        /// The triggers' part of the menu; `nil` when there are no triggers.
        let triggerMenu: () -> TriggerMenu?
        let pauseTriggers: (TriggerPauseLength) -> Void
        let resumeTriggers: () -> Void
        let showSettings: () -> Void
        let showAbout: () -> Void
        let checkForUpdates: () -> Void
        let menuWillOpen: () -> Void
        /// The group's tile, sized for a menu item.
        let tileImage: (DockGroup) -> NSImage
        /// The group's global shortcut ("⌃⌥1"), `nil` when it has none or shortcuts are off.
        let shortcutTitle: (DockGroup) -> String?
        /// The Most Used apps, best first; `nil` hides the section (turned off in Settings).
        let mostUsedEntries: () -> [MostUsedEntry]?
        let showMostUsedPopup: () -> Void
        let openMostUsedApp: (AppReference) -> Void
        /// The app's icon, sized for a menu item.
        let appIcon: (AppReference) -> NSImage
        /// The Local Suggestions rows; empty hides the section (off, or nothing to suggest).
        let suggestionRows: () -> [SuggestionMenuRow]
        /// A row's Review…: the review sheet, which creates nothing until the user confirms.
        let reviewSuggestion: (SuggestionPlan) -> Void
    }

    static let menuTileSize: CGFloat = 18

    private let store: GroupStore
    private let actions: Actions
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    init(store: GroupStore, actions: Actions) {
        self.store = store
        self.actions = actions
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            Self.apply(.appIcon, to: button)
            button.toolTip = AppInfo.name
        }
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        rebuildMenu()
    }

    /// The menu bar item's frame on screen, which popups chosen from its menu can hang from;
    /// `nil` while it isn't shown.
    var itemFrame: CGRect? {
        guard let button = statusItem.button, let window = button.window, window.isVisible else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// Shows the session clock's label (session-clock.md §3.1): the app's symbol while no group is
    /// current, the current group's emoji, or the emoji and the elapsed time.
    func showLabel(_ label: MenuBarClockLabel) {
        guard let button = statusItem.button else { return }
        Self.apply(label, to: button)
    }

    /// Puts `label` on the item's button. The symbol is a template image, as before; a title uses
    /// the menu bar's font with digits of one width, so the item doesn't jitter as minutes pass.
    static func apply(_ label: MenuBarClockLabel, to button: NSButton) {
        guard let title = label.title else {
            let image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: AppInfo.name)
            image?.isTemplate = true
            button.image = image
            button.title = ""
            button.setAccessibilityLabel(AppInfo.name)
            return
        }
        button.image = nil
        let size = NSFont.menuBarFont(ofSize: 0).pointSize
        button.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)]
        )
        button.setAccessibilityLabel("\(AppInfo.name), \(title)")
    }

    /// Rebuilt right before the menu opens, so it always reflects the current groups.
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        actions.menuWillOpen()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        addCurrentGroupSection()
        menu.addItem(.sectionHeader(title: L10n.MenuBar.groupsHeader))
        if store.groups.isEmpty {
            let placeholder = NSMenuItem(title: L10n.MenuBar.noGroups, action: nil, keyEquivalent: "")
            placeholder.isEnabled = false
            menu.addItem(placeholder)
        } else {
            for group in store.groups {
                menu.addItem(popupItem(for: group))
                menu.addItem(openAllItem(for: group))
                menu.addItem(hideAllItem(for: group))
                menu.addItem(startItem(for: group))
            }
        }
        addMostUsedSection()
        addSuggestionsSection()

        menu.addItem(.separator())
        let capture = NSMenuItem(title: L10n.Capture.menuBarItem, action: #selector(captureNewGroup(_:)), keyEquivalent: "")
        capture.target = self
        capture.toolTip = L10n.Capture.menuBarTooltip
        menu.addItem(capture)
        let triggerMenu = actions.triggerMenu()
        if let triggerMenu {
            addTriggerItems(triggerMenu)
        }
        let manage = NSMenuItem(title: L10n.MenuBar.manageGroups, action: #selector(showMainWindow(_:)), keyEquivalent: "g")
        manage.target = self
        menu.addItem(manage)
        let settings = NSMenuItem(title: L10n.Common.settings, action: #selector(showSettings(_:)), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let about = NSMenuItem(title: L10n.Common.about(AppInfo.name), action: #selector(showAbout(_:)), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let updates = NSMenuItem(title: L10n.Common.checkForUpdates, action: #selector(checkForUpdates(_:)), keyEquivalent: "")
        updates.target = self
        updates.toolTip = L10n.MenuBar.checkForUpdatesTooltip(AppInfo.name)
        menu.addItem(updates)

        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: L10n.Common.quitApp(AppInfo.name),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        quit.toolTip = triggerMenu?.quitTooltip
        menu.addItem(quit)
    }

    /// Pause Triggers ▸ while they run; the pause and Resume Triggers while they're paused.
    private func addTriggerItems(_ state: TriggerMenu) {
        typealias Texts = L10n.Triggers.MenuBar
        if state.isPaused {
            if let description = state.pauseDescription {
                let line = NSMenuItem(title: description, action: nil, keyEquivalent: "")
                line.isEnabled = false
                menu.addItem(line)
            }
            let resume = NSMenuItem(title: Texts.resume, action: #selector(resumeTriggers(_:)), keyEquivalent: "")
            resume.target = self
            menu.addItem(resume)
            return
        }
        let pause = NSMenuItem(title: Texts.pause, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (title, length) in [(Texts.forOneHour, TriggerPauseLength.oneHour), (Texts.untilTomorrow, .untilTomorrow), (Texts.untilResumed, .untilResumed)] {
            let item = NSMenuItem(title: title, action: #selector(pauseTriggers(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = length.rawValue
            submenu.addItem(item)
        }
        pause.submenu = submenu
        menu.addItem(pause)
    }

    @objc private func pauseTriggers(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let length = TriggerPauseLength(rawValue: raw) else { return }
        actions.pauseTriggers(length)
    }

    @objc private func resumeTriggers(_ sender: NSMenuItem) {
        actions.resumeTriggers()
    }

    /// "Current: 💻 Coding" (choosing it shows its popup) and "Finish “Coding”", above the groups,
    /// while a group is current.
    private func addCurrentGroupSection() {
        guard let id = actions.currentGroupID(), let group = store.group(withID: id) else { return }
        let current = NSMenuItem(title: L10n.Switching.MenuBar.current(group.name), action: #selector(showPopup(_:)), keyEquivalent: "")
        current.target = self
        current.representedObject = group.id
        current.image = actions.tileImage(group)
        current.toolTip = L10n.Switching.MenuBar.currentTooltip(group.name)
        menu.addItem(current)
        let finish = NSMenuItem(title: L10n.Switching.MenuBar.finish(group.name), action: #selector(finishGroup(_:)), keyEquivalent: "")
        finish.target = self
        finish.representedObject = group.id
        finish.indentationLevel = 1
        finish.toolTip = actions.switchingOffer(group)?.help
        menu.addItem(finish)
        menu.addItem(.separator())
    }

    private func addMostUsedSection() {
        guard let entries = actions.mostUsedEntries() else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: MostUsedGroup.name))
        guard !entries.isEmpty else {
            let placeholder = NSMenuItem(title: L10n.Common.noLaunchesYet, action: nil, keyEquivalent: "")
            placeholder.isEnabled = false
            placeholder.toolTip = L10n.MenuBar.noLaunchesTooltip
            menu.addItem(placeholder)
            return
        }
        let group = MostUsedGroup.group(with: entries)
        let show = NSMenuItem(title: L10n.MenuBar.showMostUsed, action: #selector(showMostUsed(_:)), keyEquivalent: "")
        show.target = self
        show.image = actions.tileImage(group)
        show.toolTip = L10n.MenuBar.showMostUsedTooltip
        menu.addItem(show)
        for entry in entries {
            let item = NSMenuItem(title: entry.app.name, action: #selector(openMostUsedApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.app
            item.image = actions.appIcon(entry.app)
            item.indentationLevel = 1
            item.toolTip = L10n.MenuBar.mostUsedAppTooltip(entry.app.name, launchCount: entry.launchCount)
            menu.addItem(item)
        }
    }

    /// Local Suggestions (local-suggestions.md §4.1), right after Most Used: at most
    /// `SuggestionMenuRow.maximumRows` rows, each opening its review sheet; no section without one.
    private func addSuggestionsSection() {
        let items = Self.suggestionItems(for: actions.suggestionRows(), target: self, action: #selector(reviewSuggestion(_:)))
        guard !items.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: L10n.Suggestions.MenuBar.header))
        items.forEach(menu.addItem)
    }

    /// The section's rows: "New group: Xcode, Simulator, Figma +1 — Review…", "Add Figma to
    /// “Design” — Review…", with a tooltip of counts only.
    static func suggestionItems(for rows: [SuggestionMenuRow], target: AnyObject?, action: Selector?) -> [NSMenuItem] {
        typealias Texts = L10n.Suggestions.MenuBar
        return rows.prefix(SuggestionMenuRow.maximumRows).map { row in
            let names = row.appNames.joined(separator: ", ")
            let text: String
            if row.plan.kind == .addToGroup {
                text = Texts.addToGroup(names, groupName: row.groupName ?? "")
            } else if row.otherAppCount > 0 {
                text = Texts.newGroup(names, more: row.otherAppCount)
            } else {
                text = Texts.newGroup(names)
            }
            let item = NSMenuItem(title: Texts.row(text), action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = SuggestionMenuItemPayload(plan: row.plan)
            item.toolTip = Texts.tooltip(row.plan.weakestPairCount)
            return item
        }
    }

    @objc private func reviewSuggestion(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? SuggestionMenuItemPayload else { return }
        actions.reviewSuggestion(payload.plan)
    }

    private func popupItem(for group: DockGroup) -> NSMenuItem {
        let item = NSMenuItem(title: group.name, action: #selector(showPopup(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = group.id
        item.image = actions.tileImage(group)
        item.keyEquivalentModifierMask = []
        let appCount = group.apps.count
        item.badge = appCount > 0 ? NSMenuItemBadge(count: appCount) : nil
        let tooltip = actions.shortcutTitle(group).map { L10n.MenuBar.groupTooltip(group.name, shortcut: $0) }
            ?? L10n.MenuBar.groupTooltip(group.name)
        item.toolTip = "\(tooltip) \(L10n.Switching.MenuBar.startHint)"
        return item
    }

    /// Replaces the group's item while ⌥ is held.
    private func openAllItem(for group: DockGroup) -> NSMenuItem {
        let item = NSMenuItem(title: L10n.MenuBar.openAllIn(group.name), action: #selector(openGroup(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = group.id
        item.image = actions.tileImage(group)
        item.keyEquivalentModifierMask = [.option]
        item.isAlternate = true
        let appCount = group.apps.count
        item.isEnabled = appCount > 0
        item.toolTip = appCount > 0
            ? L10n.MenuBar.openAllTooltip(group.name, appCount: appCount)
            : L10n.MenuBar.noAppsTooltip(group.name)
        return item
    }

    /// Replaces the group's item while ⇧⌥ is held. Apps that aren't running are left alone.
    private func hideAllItem(for group: DockGroup) -> NSMenuItem {
        let item = NSMenuItem(title: L10n.MenuBar.hideAllIn(group.name), action: #selector(hideGroup(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = group.id
        item.image = actions.tileImage(group)
        item.keyEquivalentModifierMask = [.option, .shift]
        item.isAlternate = true
        item.isEnabled = !group.apps.isEmpty
        item.toolTip = group.apps.isEmpty
            ? L10n.MenuBar.noAppsTooltip(group.name)
            : L10n.MenuBar.hideAllTooltip(group.name)
        return item
    }

    /// Replaces the group's item while ⌃⌥ is held: Start, for the current group too (it opens what
    /// isn't open yet).
    private func startItem(for group: DockGroup) -> NSMenuItem {
        let item = NSMenuItem(title: L10n.Switching.MenuBar.start(group.name), action: #selector(startGroup(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = group.id
        item.image = actions.tileImage(group)
        item.keyEquivalentModifierMask = [.control, .option]
        item.isAlternate = true
        item.toolTip = SwitchingOffer.start(group, current: actions.currentGroupID().flatMap(store.group(withID:))).help
        return item
    }

    private func group(for sender: NSMenuItem) -> DockGroup? {
        (sender.representedObject as? UUID).flatMap(store.group(withID:))
    }

    @objc private func showPopup(_ sender: NSMenuItem) {
        guard let group = group(for: sender) else { return }
        actions.showPopup(group)
    }

    @objc private func openGroup(_ sender: NSMenuItem) {
        guard let group = group(for: sender) else { return }
        actions.openAll(group)
    }

    @objc private func hideGroup(_ sender: NSMenuItem) {
        guard let group = group(for: sender) else { return }
        actions.hideAll(group)
    }

    @objc private func startGroup(_ sender: NSMenuItem) {
        guard let group = group(for: sender) else { return }
        actions.start(group)
    }

    @objc private func finishGroup(_ sender: NSMenuItem) {
        guard let group = group(for: sender) else { return }
        actions.finish(group)
    }

    @objc private func showMostUsed(_ sender: NSMenuItem) {
        actions.showMostUsedPopup()
    }

    @objc private func openMostUsedApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? AppReference else { return }
        actions.openMostUsedApp(app)
    }

    @objc private func captureNewGroup(_ sender: NSMenuItem) {
        actions.captureNewGroup()
    }

    @objc private func showMainWindow(_ sender: NSMenuItem) {
        actions.showMainWindow()
    }

    @objc private func showSettings(_ sender: NSMenuItem) {
        actions.showSettings()
    }

    @objc private func showAbout(_ sender: NSMenuItem) {
        actions.showAbout()
    }

    @objc private func checkForUpdates(_ sender: NSMenuItem) {
        actions.checkForUpdates()
    }
}

/// A suggestion carried by its menu item (`representedObject` needs an object).
final class SuggestionMenuItemPayload: NSObject {
    let plan: SuggestionPlan

    init(plan: SuggestionPlan) {
        self.plan = plan
    }
}
