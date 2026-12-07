import Foundation

/// Light or dark look of the popup panel. The app's own windows always follow the system setting.
public enum PanelTheme: String, Codable, CaseIterable, Sendable {
    case dark
    case light
    /// Follows the macOS appearance setting.
    case system
}

/// App-wide preferences, stored in `preferences.json`: the popup's look, the layout and position
/// defaults (a group can override those with its own `PopupOverrides`), the global shortcuts, the
/// Most Used list, the standalone groups' Dock menus, restoring running apps' windows, whether the
/// app looks for updates on its own, the language it's shown in, the apps that switching groups
/// and Close All leave alone, and how capturing the open apps lists them.
public struct PopupPreferences: Hashable, Sendable {
    public static let defaultMaxRows = 4
    public static let defaultMostUsedSessionSeconds = Int(UsageTracker.defaultSessionLength)
    /// Session lengths offered in Settings: 2, 5, 10, 15, 30 and 60 minutes.
    public static let allowedMostUsedSessionSeconds = [120, 300, 600, 900, 1800, 3600]

    public var theme: PanelTheme
    /// Frosted-glass blur behind the panel instead of a solid background.
    public var usesFrostedGlass: Bool
    public var columns: PopupColumns
    /// Caps the popup's height; extra rows scroll.
    public var maxRows: Int
    /// Shows app names under the icons.
    public var showsTitles: Bool
    public var anchor: PopupAnchor
    /// Minimal popup: no header or footer, only the grid and a menu with Open All, Hide All, Close
    /// All and Settings…. Off by default; written only while on.
    public var isMinimal: Bool
    /// Free Layout: apps stay in the popup grid cell they're dragged to, and moving one doesn't
    /// shift the others (see `FreeLayout`). Off, the apps fill the grid in list order.
    public var usesFreeLayout: Bool
    /// Whether the modifiers plus 1…9 open the first nine groups' popups from any app.
    public var shortcutsEnabled: Bool
    /// Modifier keys of the global shortcuts.
    public var shortcutModifiers: ShortcutModifiers
    /// Group Switcher: ⌃⌥Tab (and ⌃⌥⇧Tab) shows the groups and starts the one chosen when the keys
    /// are released (docs/design/group-switcher.md, decision S1). On by default; only an explicit
    /// `false` in the file turns it off. A keyboard setting: a backup brings it as it is (SW-6).
    public var groupSwitcherEnabled: Bool
    /// Whether the menu bar shows the Most Used list. Launches are counted either way.
    public var showsMostUsed: Bool
    /// How many apps the Most Used list shows; one of `MostUsedRanking.allowedLimits`.
    public var mostUsedLimit: Int
    /// Local Suggestions: group suggestions computed on this Mac from the Most Used history (design
    /// local-suggestions.md). Off by default; only an explicit `true` in the file turns it on, and
    /// an imported backup and a standalone group's snapshot always have it off.
    public var showsSuggestions: Bool
    /// Session clock, time per group: keep the Start→Finish time of each group per day on this Mac
    /// (`session-times.json`, design session-clock.md §2.2, §4). Off by default; only an explicit
    /// `true` in the file turns it on, and an imported backup and a standalone group's snapshot
    /// always have it off.
    public var keepsSessionTimes: Bool
    /// Time per group's one-time explanation was answered with Turn On (session-clock.md §4), so
    /// turning it on again doesn't show it. Only an explicit `true` in the file counts; an imported
    /// backup and a standalone group's snapshot have it `false`, so the explanation shows again.
    public var hasExplainedSessionTimes: Bool
    /// Session clock, menu bar label: while a started group is current, the menu bar item shows its
    /// emoji and how long it has been current (design session-clock.md §3.1). Off by default — the
    /// item then shows the emoji only; only an explicit `true` in the file turns it on, and an
    /// imported backup and a standalone group's snapshot always have it off.
    public var showsSessionTimeInMenuBar: Bool
    /// Apps launched within this many seconds of each other count as launched together; one of
    /// `allowedMostUsedSessionSeconds`.
    public var mostUsedSessionSeconds: Int
    /// Whether the app checks GitHub for a new release at launch and every six hours. "Check for
    /// Updates…" works either way.
    public var automaticallyChecksForUpdates: Bool
    /// Whether a standalone group's Dock icon has a menu (right-click or Control-click) with the
    /// group's apps, Open All, Hide All and Close All. The Dock asks only apps it shows as running
    /// for a menu, so with this on a running group agent is a regular app: it has a running
    /// indicator in the Dock and appears in the app switcher.
    public var showsStandaloneDockMenus: Bool
    /// Whether opening an app that is already running (from a popup, the Most Used menu or a Dock
    /// menu) brings its windows back as clicking it in the Dock does: un-hides it, restores its
    /// windows from the Dock when all of them are minimized (with Accessibility access), and
    /// otherwise asks it to reopen. Off, the app is only brought to the front.
    public var restoresWindowsOfRunningApps: Bool
    /// The language the app (and the standalone groups' apps) is shown in from its next launch on.
    public var language: AppLanguage
    /// Apps that Start, Finish and Close All never quit, and that Start and Finish never hide.
    public var protectedApps: ProtectedApps
    /// "Ask for authentication before quitting apps": Close All, Force Quit, and Start and Finish
    /// when they'd quit apps ask for Touch ID, an Apple Watch or the account password first, and
    /// requests that can't ask (links, Siri, Shortcuts, standalone groups' own apps) quit nothing
    /// (`QuitAuthentication`). Off by default.
    public var asksForAuthenticationBeforeQuitting: Bool
    /// The order and the window option of capturing the open apps, as last chosen.
    public var capture: CaptureSettings
    /// "Show Groups in Widgets" (design widgets-and-controls.md W1): the main app keeps the group
    /// names and emoji in `widget-snapshot.json` for the widgets. On by default; only an explicit
    /// `false` in the file turns it off. A setting of this Mac: a backup doesn't carry it and
    /// restoring one leaves it as it is; a standalone group's snapshot has the default.
    public var showGroupsInWidgets: Bool

    public init(
        theme: PanelTheme = .dark,
        usesFrostedGlass: Bool = true,
        columns: PopupColumns = .auto,
        maxRows: Int = PopupPreferences.defaultMaxRows,
        showsTitles: Bool = true,
        anchor: PopupAnchor = .dockCenter,
        isMinimal: Bool = false,
        usesFreeLayout: Bool = false,
        shortcutsEnabled: Bool = true,
        shortcutModifiers: ShortcutModifiers = .controlOption,
        groupSwitcherEnabled: Bool = true,
        showsMostUsed: Bool = true,
        mostUsedLimit: Int = MostUsedRanking.defaultLimit,
        showsSuggestions: Bool = false,
        keepsSessionTimes: Bool = false,
        hasExplainedSessionTimes: Bool = false,
        showsSessionTimeInMenuBar: Bool = false,
        mostUsedSessionSeconds: Int = PopupPreferences.defaultMostUsedSessionSeconds,
        automaticallyChecksForUpdates: Bool = true,
        showsStandaloneDockMenus: Bool = true,
        restoresWindowsOfRunningApps: Bool = true,
        language: AppLanguage = .system,
        protectedApps: ProtectedApps = ProtectedApps(),
        asksForAuthenticationBeforeQuitting: Bool = false,
        capture: CaptureSettings = CaptureSettings(),
        showGroupsInWidgets: Bool = true
    ) {
        self.theme = theme
        self.usesFrostedGlass = usesFrostedGlass
        self.columns = columns
        self.maxRows = maxRows
        self.showsTitles = showsTitles
        self.anchor = anchor
        self.isMinimal = isMinimal
        self.usesFreeLayout = usesFreeLayout
        self.shortcutsEnabled = shortcutsEnabled
        self.shortcutModifiers = shortcutModifiers
        self.groupSwitcherEnabled = groupSwitcherEnabled
        self.showsMostUsed = showsMostUsed
        self.mostUsedLimit = mostUsedLimit
        self.showsSuggestions = showsSuggestions
        self.keepsSessionTimes = keepsSessionTimes
        self.hasExplainedSessionTimes = hasExplainedSessionTimes
        self.showsSessionTimeInMenuBar = showsSessionTimeInMenuBar
        self.mostUsedSessionSeconds = mostUsedSessionSeconds
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.showsStandaloneDockMenus = showsStandaloneDockMenus
        self.restoresWindowsOfRunningApps = restoresWindowsOfRunningApps
        self.language = language
        self.protectedApps = protectedApps
        self.asksForAuthenticationBeforeQuitting = asksForAuthenticationBeforeQuitting
        self.capture = capture
        self.showGroupsInWidgets = showGroupsInWidgets
    }

    /// The settings a group's popup uses: the group's overrides where it has them, these defaults
    /// everywhere else.
    public func resolved(with overrides: PopupOverrides) -> PopupSettings {
        PopupSettings(
            columns: overrides.columns ?? columns,
            maxRows: overrides.maxRows ?? maxRows,
            showsTitles: overrides.showsTitles ?? showsTitles,
            anchor: overrides.anchor ?? anchor,
            isMinimal: overrides.isMinimal ?? isMinimal
        )
    }

    /// The preferences with out-of-range values replaced by their defaults.
    public func sanitized() -> PopupPreferences {
        var copy = self
        if !MostUsedRanking.allowedLimits.contains(copy.mostUsedLimit) {
            copy.mostUsedLimit = MostUsedRanking.defaultLimit
        }
        if !Self.allowedMostUsedSessionSeconds.contains(copy.mostUsedSessionSeconds) {
            copy.mostUsedSessionSeconds = Self.defaultMostUsedSessionSeconds
        }
        if !PopupOverrides.allowedCountRange.contains(copy.maxRows) {
            copy.maxRows = Self.defaultMaxRows
        }
        if case .fixed(let count) = copy.columns, !PopupOverrides.allowedCountRange.contains(count) {
            copy.columns = .auto
        }
        if case .specific(let code) = copy.language, SupportedLanguages.language(withCode: code) == nil {
            copy.language = .system
        }
        return copy
    }
}

/// Fully resolved layout and position of one group's popup.
public struct PopupSettings: Hashable, Sendable {
    public var columns: PopupColumns
    public var maxRows: Int
    public var showsTitles: Bool
    public var anchor: PopupAnchor
    /// The minimal popup: grid and menu only.
    public var isMinimal: Bool

    public init(columns: PopupColumns, maxRows: Int, showsTitles: Bool, anchor: PopupAnchor, isMinimal: Bool = false) {
        self.columns = columns
        self.maxRows = maxRows
        self.showsTitles = showsTitles
        self.anchor = anchor
        self.isMinimal = isMinimal
    }
}

// MARK: - Codable

extension PopupPreferences: Codable {
    private enum CodingKeys: String, CodingKey {
        case theme = "panelTheme"
        case usesFrostedGlass = "glassyStyle"
        case columns = "popupColumns"
        case maxRows = "popupMaxRows"
        case showsTitles = "popupShowsTitles"
        case anchor = "popupAnchor"
        case isMinimal = "popupMinimal"
        case usesFreeLayout = "freeLayout"
        case shortcutsEnabled = "globalShortcutsEnabled"
        case shortcutModifiers = "globalShortcutModifiers"
        case groupSwitcherEnabled = "groupSwitcher"
        case showsMostUsed = "popupShowsMostUsed"
        case mostUsedLimit
        case showsSuggestions
        case keepsSessionTimes
        case hasExplainedSessionTimes = "sessionTimesExplained"
        case showsSessionTimeInMenuBar
        case mostUsedSessionSeconds
        case automaticallyChecksForUpdates
        case showsStandaloneDockMenus = "standaloneDockMenu"
        case restoresWindowsOfRunningApps = "restoreRunningAppWindows"
        case language
        case protectedApps
        case asksForAuthenticationBeforeQuitting = "authenticateBeforeQuitting"
        case capture
        case showGroupsInWidgets
    }

    /// Every field is optional: a missing, unknown or out-of-range value falls back to its default,
    /// and unknown keys are ignored, so a file written by another version always loads.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = PopupPreferences()
        theme = container.decodeLeniently(PanelTheme.self, forKey: .theme) ?? defaults.theme
        usesFrostedGlass = container.decodeLeniently(Bool.self, forKey: .usesFrostedGlass) ?? defaults.usesFrostedGlass
        columns = container.decodeLeniently(PopupColumns.self, forKey: .columns) ?? defaults.columns
        maxRows = container.decodeLeniently(Int.self, forKey: .maxRows)
            .flatMap { PopupOverrides.allowedCountRange.contains($0) ? $0 : nil }
            ?? defaults.maxRows
        showsTitles = container.decodeLeniently(Bool.self, forKey: .showsTitles) ?? defaults.showsTitles
        anchor = container.decodeLeniently(PopupAnchor.self, forKey: .anchor) ?? defaults.anchor
        isMinimal = container.decodeLeniently(Bool.self, forKey: .isMinimal) == true
        usesFreeLayout = container.decodeLeniently(Bool.self, forKey: .usesFreeLayout) ?? defaults.usesFreeLayout
        shortcutsEnabled = container.decodeLeniently(Bool.self, forKey: .shortcutsEnabled) ?? defaults.shortcutsEnabled
        shortcutModifiers = container.decodeLeniently(ShortcutModifiers.self, forKey: .shortcutModifiers)
            ?? defaults.shortcutModifiers
        // Security rule 5: only a boolean counts; anything else is the default, on.
        groupSwitcherEnabled = container.decodeLeniently(Bool.self, forKey: .groupSwitcherEnabled) ?? defaults.groupSwitcherEnabled
        showsMostUsed = container.decodeLeniently(Bool.self, forKey: .showsMostUsed) ?? defaults.showsMostUsed
        mostUsedLimit = container.decodeLeniently(Int.self, forKey: .mostUsedLimit)
            .flatMap { MostUsedRanking.allowedLimits.contains($0) ? $0 : nil }
            ?? defaults.mostUsedLimit
        // Security rule 5: a missing, malformed or non-boolean value is off.
        showsSuggestions = container.decodeLeniently(Bool.self, forKey: .showsSuggestions) == true
        keepsSessionTimes = container.decodeLeniently(Bool.self, forKey: .keepsSessionTimes) == true
        hasExplainedSessionTimes = container.decodeLeniently(Bool.self, forKey: .hasExplainedSessionTimes) == true
        showsSessionTimeInMenuBar = container.decodeLeniently(Bool.self, forKey: .showsSessionTimeInMenuBar) == true
        mostUsedSessionSeconds = container.decodeLeniently(Int.self, forKey: .mostUsedSessionSeconds)
            .flatMap { Self.allowedMostUsedSessionSeconds.contains($0) ? $0 : nil }
            ?? defaults.mostUsedSessionSeconds
        automaticallyChecksForUpdates = container.decodeLeniently(Bool.self, forKey: .automaticallyChecksForUpdates)
            ?? defaults.automaticallyChecksForUpdates
        showsStandaloneDockMenus = container.decodeLeniently(Bool.self, forKey: .showsStandaloneDockMenus)
            ?? defaults.showsStandaloneDockMenus
        restoresWindowsOfRunningApps = container.decodeLeniently(Bool.self, forKey: .restoresWindowsOfRunningApps)
            ?? defaults.restoresWindowsOfRunningApps
        language = container.decodeLeniently(AppLanguage.self, forKey: .language) ?? defaults.language
        protectedApps = container.decodeLeniently(ProtectedApps.self, forKey: .protectedApps) ?? defaults.protectedApps
        asksForAuthenticationBeforeQuitting = container.decodeLeniently(Bool.self, forKey: .asksForAuthenticationBeforeQuitting)
            ?? defaults.asksForAuthenticationBeforeQuitting
        capture = container.decodeLeniently(CaptureSettings.self, forKey: .capture) ?? defaults.capture
        // Only an explicit `false` turns widget data off; anything else is the default, on.
        showGroupsInWidgets = container.decodeLeniently(Bool.self, forKey: .showGroupsInWidgets) != false
    }

    /// Every setting is written; the protected apps only once there are any, asking for
    /// authentication, the Group Switcher and widget data turned off, Suggestions, time per group (and its explanation having been answered) and the menu bar time only while they're on, and the capture settings only when they aren't the
    /// defaults, so preferences that never had them are saved as before (byte for byte: a version
    /// without them reads and writes the same file).
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(theme, forKey: .theme)
        try container.encode(usesFrostedGlass, forKey: .usesFrostedGlass)
        try container.encode(columns, forKey: .columns)
        try container.encode(maxRows, forKey: .maxRows)
        try container.encode(showsTitles, forKey: .showsTitles)
        try container.encode(anchor, forKey: .anchor)
        try container.encode(usesFreeLayout, forKey: .usesFreeLayout)
        try container.encode(shortcutsEnabled, forKey: .shortcutsEnabled)
        try container.encode(shortcutModifiers, forKey: .shortcutModifiers)
        try container.encode(showsMostUsed, forKey: .showsMostUsed)
        try container.encode(mostUsedLimit, forKey: .mostUsedLimit)
        try container.encode(mostUsedSessionSeconds, forKey: .mostUsedSessionSeconds)
        try container.encode(automaticallyChecksForUpdates, forKey: .automaticallyChecksForUpdates)
        try container.encode(showsStandaloneDockMenus, forKey: .showsStandaloneDockMenus)
        try container.encode(restoresWindowsOfRunningApps, forKey: .restoresWindowsOfRunningApps)
        try container.encode(language, forKey: .language)
        if !protectedApps.isEmpty {
            try container.encode(protectedApps, forKey: .protectedApps)
        }
        if !groupSwitcherEnabled {
            try container.encode(groupSwitcherEnabled, forKey: .groupSwitcherEnabled)
        }
        if asksForAuthenticationBeforeQuitting {
            try container.encode(asksForAuthenticationBeforeQuitting, forKey: .asksForAuthenticationBeforeQuitting)
        }
        if showsSuggestions {
            try container.encode(showsSuggestions, forKey: .showsSuggestions)
        }
        if keepsSessionTimes {
            try container.encode(keepsSessionTimes, forKey: .keepsSessionTimes)
        }
        if hasExplainedSessionTimes {
            try container.encode(hasExplainedSessionTimes, forKey: .hasExplainedSessionTimes)
        }
        if showsSessionTimeInMenuBar {
            try container.encode(showsSessionTimeInMenuBar, forKey: .showsSessionTimeInMenuBar)
        }
        if isMinimal {
            try container.encode(isMinimal, forKey: .isMinimal)
        }
        if !capture.isDefault {
            try container.encode(capture, forKey: .capture)
        }
        if !showGroupsInWidgets {
            try container.encode(showGroupsInWidgets, forKey: .showGroupsInWidgets)
        }
    }
}
