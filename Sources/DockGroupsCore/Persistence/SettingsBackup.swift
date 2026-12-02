import Foundation

/// Why a file couldn't be restored as a settings backup.
public enum SettingsBackupError: LocalizedError, Equatable, Sendable {
    /// The file isn't JSON, isn't one of this app's backups, or is missing required parts.
    case notABackup
    /// The backup was written by a newer version of the app, in a format this one doesn't know.
    case newerSchemaVersion(Int)
    /// The file is larger than any backup (`SettingsBackup.maximumFileSize`); it isn't read.
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .notABackup:
            return Localization.string("core.backup.error.notABackup", "This file isn't a Cybokron Dock Groups backup.")
        case .newerSchemaVersion(let version):
            return Localization.format("core.backup.error.newer", "This backup was made with a newer version of Cybokron Dock Groups (backup format %ld). Update the app to restore it.", version)
        case .tooLarge:
            return Localization.string("core.backup.error.tooLarge", "This file is too large to be a Cybokron Dock Groups backup.")
        }
    }
}

/// A backup of the user's groups and app-wide preferences, written by "Export Settings…" and read
/// back by "Import Settings…". The file is JSON with a `.dockgroups` extension. Archived groups are
/// in the same `groups` list as in the groups file, after the active ones, marked `"archived": true`
/// (`GroupEntry`), so a version without archives imports them as ordinary groups. Templates are
/// in an optional `templates` list, written only when there are some; versions without templates
/// ignore it. Triggers are in an optional `triggers` list likewise; a backup's triggers always come
/// in turned off (triggers spec §1.13, §4.2 T-S4): a file someone handed over can't make anything run
/// on its own.
///
/// Launch statistics for the Most Used list are deliberately left out: they're personal usage data
/// rebuilt on their own, not settings. So is the Local Suggestions state, and a backup never has
/// Suggestions turned on: they're off in what it writes, in what it reads and in what it restores.
public struct SettingsBackup: Equatable, Sendable {
    /// The format this version writes and the newest one it can read.
    public static let currentSchemaVersion = 1
    /// Marks the file as this app's backup.
    public static let appIdentifier = "cybokron-dock-groups"
    public static let fileExtension = "dockgroups"
    /// The largest file Import Settings… reads: 5 MB, far more than any real backup (a few KB).
    public static let maximumFileSize = 5 * 1024 * 1024

    public var schemaVersion: Int
    public var appVersion: String
    public var exportedAt: Date
    /// The active groups.
    public var groups: [DockGroup]
    /// The archived groups.
    public var archivedGroups: [ArchivedGroup]
    /// The templates; none in a backup made without templates (or by a version without them).
    public var templates: [GroupTemplate]
    /// The triggers; none in a backup made without triggers (or by a version without them). Read
    /// from a file, they're all off and only of the backup's groups.
    public var triggers: [GroupTrigger]
    public var preferences: PopupPreferences
    /// Items of the file that were left out when it was read, because they can't be opened safely
    /// (`sanitizedForImport`). Not part of the file; 0 for a backup being written.
    public private(set) var leftOutItemCount = 0
    /// Items of the file kept without the app chosen to open them, because that app could run them
    /// (`sanitizedForImport`). Not part of the file; 0 for a backup being written.
    public private(set) var resetLaunchOptionCount = 0
    /// Items of the file whose launch action came in turned off, needing review, and written so
    /// (`sanitizedForImport`). Not part of the file; 0 for a backup being written.
    public private(set) var disabledLaunchActionCount = 0

    public init(
        appVersion: String,
        exportedAt: Date = Date(),
        groups: [DockGroup],
        archivedGroups: [ArchivedGroup] = [],
        templates: [GroupTemplate] = [],
        triggers: [GroupTrigger] = [],
        preferences: PopupPreferences
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.appVersion = appVersion
        // Whole seconds, as ISO 8601 keeps them, so a backup reads back equal to what was written.
        self.exportedAt = Date(timeIntervalSince1970: exportedAt.timeIntervalSince1970.rounded(.down))
        let stored = StoredGroups(active: groups, archived: archivedGroups)
        self.groups = stored.active
        self.archivedGroups = stored.archived
        self.templates = GroupTemplate.sanitized(templates)
        self.triggers = GroupTrigger.sanitized(triggers)
        var preferences = preferences
        preferences.showsSuggestions = false
        preferences.keepsSessionTimes = false
        preferences.hasExplainedSessionTimes = false
        preferences.showsSessionTimeInMenuBar = false
        // A setting of this Mac (widgets W1): not carried by backups.
        preferences.showGroupsInWidgets = PopupPreferences().showGroupsInWidgets
        self.preferences = preferences
    }

    /// The number of items (apps, websites, files and folders) across the active groups.
    public var itemCount: Int {
        groups.reduce(0) { $0 + $1.apps.count }
    }

    /// The earlier name of `itemCount`, from when every item was called an app.
    public var appCount: Int { itemCount }

    /// `cybokron-dock-groups-backup-YYYY-MM-DD.dockgroups`, dated in the current time zone.
    public static func defaultFileName(for date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "\(appIdentifier)-backup-\(formatter.string(from: date)).\(fileExtension)"
    }

    // MARK: - Encoding

    /// The backup as pretty-printed JSON.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(BackupDocument(self))
    }

    /// Reads the backup file at `url`. A file larger than `maximumFileSize` is refused before it's
    /// read, and no more than that is ever read (in case it grows meanwhile).
    public static func read(from url: URL) throws -> SettingsBackup {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumFileSize else { throw SettingsBackupError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumFileSize + 1) ?? Data()
        return try decode(from: data)
    }

    /// Reads a backup, accepting only this app's backups in a format this version understands and
    /// no larger than `maximumFileSize`. Items that can't be opened safely are left out, and app
    /// locations that can't be an app bundle are dropped (`sanitizedForImport`).
    public static func decode(from data: Data) throws -> SettingsBackup {
        guard data.count <= maximumFileSize else { throw SettingsBackupError.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Check the header first, so a newer backup is reported as such even when the rest of it
        // has changed shape.
        guard let header = try? decoder.decode(BackupHeader.self, from: data),
              header.app == appIdentifier,
              header.schemaVersion >= 1
        else {
            throw SettingsBackupError.notABackup
        }
        guard header.schemaVersion <= currentSchemaVersion else {
            throw SettingsBackupError.newerSchemaVersion(header.schemaVersion)
        }
        guard let document = try? decoder.decode(BackupDocument.self, from: data) else {
            throw SettingsBackupError.notABackup
        }
        return SettingsBackup(document)
    }

    private init(_ document: BackupDocument) {
        schemaVersion = document.schemaVersion
        appVersion = document.appVersion
        exportedAt = document.exportedAt
        // Archived groups and templates are brought in under the same rules as active groups.
        let stored = GroupEntry.storedGroups(from: document.groups)
        let sanitized = stored.active.map(Self.sanitizedForImport)
        let sanitizedArchived = stored.archived.map { ($0, Self.sanitizedForImport($0.group)) }
        let sanitizedTemplates = GroupTemplate.sanitized(document.templates ?? []).map { ($0, Self.sanitizedForImport($0.group)) }
        groups = sanitized.map(\.group)
        archivedGroups = sanitizedArchived.map { $0.0.replacingGroup($0.1.group) }
        templates = sanitizedTemplates.map { $0.0.replacingGroup($0.1.group) }
        let results = sanitized + sanitizedArchived.map(\.1) + sanitizedTemplates.map(\.1)
        leftOutItemCount = results.reduce(0) { $0 + $1.leftOutItemCount }
        resetLaunchOptionCount = results.reduce(0) { $0 + $1.resetLaunchOptionCount }
        disabledLaunchActionCount = results.reduce(0) { $0 + $1.disabledLaunchActionCount }
        triggers = Self.importedTriggers(document.triggers?.triggers ?? [], groupIDs: Set(groups.map(\.id) + archivedGroups.map(\.id)))
        var importedPreferences = document.preferences.preferences
        // Importing a backup never turns Local Suggestions on (local-suggestions.md §5 rule 6).
        importedPreferences.showsSuggestions = false
        // Nor time per group or the menu bar time (session-clock.md §4).
        importedPreferences.keepsSessionTimes = false
        importedPreferences.hasExplainedSessionTimes = false
        importedPreferences.showsSessionTimeInMenuBar = false
        // Widget data is a setting of this Mac; restoring keeps the Mac's own (`restore`).
        importedPreferences.showGroupsInWidgets = PopupPreferences().showGroupsInWidgets
        preferences = importedPreferences
    }

    /// A backup's triggers as they come in: only those of its own groups, all turned off — turning
    /// one on is a click on this Mac — within the limits.
    static func importedTriggers(_ triggers: [GroupTrigger], groupIDs: Set<DockGroup.ID>) -> [GroupTrigger] {
        GroupTrigger.sanitized(triggers.filter { groupIDs.contains($0.groupID) }).map(\.turnedOff)
    }

    // MARK: - Item locations

    /// Whether `path` can be where an app bundle is: an absolute path to a `.app` folder, without
    /// `.` or `..` components, NUL characters or more than `PATH_MAX` bytes. A backup is a file
    /// anyone can hand over, and a group opens what its items point to, so nothing else (a script,
    /// a `.command` file, a folder) gets in through one as an app.
    public static func isAppBundlePath(_ path: String) -> Bool {
        FileLocation.isAppBundlePath(path)
    }

    /// `group` with only the items it's safe to bring in from a file someone may have handed over,
    /// and how many were left out:
    /// - an app identified by its location must be at an app bundle path (`isAppBundlePath`) or
    ///   it's left out, and any other app's fallback location that isn't one is dropped (the app is
    ///   still found by its bundle identifier); an app whose identity is neither (it has a "/" or
    ///   ":", which bundle identifiers can't have: an item that couldn't be read) is left out;
    /// - a file or folder must have a valid location in its kind's form whose name isn't refused
    ///   (`FileItemPolicy.acceptsByIdentity`, judged without looking at the disk: the backup may
    ///   come from another Mac) or it's left out; it never keeps a location of an app;
    /// - websites have no location.
    ///
    /// Alias, tags and task notes are already within their limits (`ItemDetails`), and the Free
    /// Layout cells of left-out items go with them.
    ///
    /// The app chosen to open an item is dropped — the item keeps its delay and opens with its
    /// default app — when it's an app that runs what it opens (`ItemOpenerPolicy.isRunner`),
    /// Terminal and iTerm2 for folders included: those are accepted only when chosen on this Mac.
    /// Other chosen apps are checked again every time the item opens.
    ///
    /// A launch action comes in turned off, needing review (`LaunchActionSetting.disabledForImport`,
    /// threat model D4): it isn't used until the user turns it on on this Mac, and is written under
    /// review (`"status": "review", "reason": "imported"`), so it stays off after a restart.
    static func sanitizedForImport(_ group: DockGroup) -> (group: DockGroup, leftOutItemCount: Int, resetLaunchOptionCount: Int, disabledLaunchActionCount: Int) {
        var group = group
        var reset = 0
        var disabled = 0
        let items = group.apps.compactMap { item -> GroupItem? in
            guard var item = safeItem(item) else { return nil }
            if let opener = item.launch.opener, ItemOpenerPolicy.isRunner(bundleIdentifier: opener.bundleIdentifier) {
                item.launch = item.launch.withoutOpener
                reset += 1
            }
            if let setting = item.launchActionSetting {
                item.launchActionSetting = setting.disabledForImport
                disabled += 1
            }
            return item
        }
        let leftOut = group.apps.count - items.count
        group.apps = items
        group.freeLayoutSlots = DockGroup.sanitizedFreeLayoutSlots(group.freeLayoutSlots, apps: group.apps)
        return (group, leftOut, reset, disabled)
    }

    /// `group` with every item's launch action turned off, needing review, as it comes in from a
    /// backup (`LaunchActionSetting.disabledForImport`).
    static func disablingLaunchActions(in group: DockGroup) -> DockGroup {
        guard group.apps.contains(where: { $0.launchActionSetting != nil }) else { return group }
        var group = group
        group.apps = group.apps.map { item in
            var item = item
            item.launchActionSetting = item.launchActionSetting?.disabledForImport
            return item
        }
        return group
    }

    /// The groups, archived groups and templates as restoring or merging brings them in: launch
    /// actions turned off again (`disablingLaunchActions`), also for a backup that wasn't read
    /// from a file.
    /// Archived groups and templates without a launch action are passed on as they are.
    var importedGroups: StoredGroups {
        StoredGroups(
            active: groups.map(Self.disablingLaunchActions),
            archived: archivedGroups.map { archived in
                let group = Self.disablingLaunchActions(in: archived.group)
                return group == archived.group ? archived : archived.replacingGroup(group)
            }
        )
    }

    var importedTemplates: [GroupTemplate] {
        templates.map { template in
            let group = Self.disablingLaunchActions(in: template.group)
            return group == template.group ? template : template.replacingGroup(group)
        }
    }

    /// `item` if it can be brought in from a backup (see `sanitizedForImport`), with an app's
    /// location dropped when it isn't an app bundle; `nil` to leave it out.
    private static func safeItem(_ item: GroupItem) -> GroupItem? {
        switch item.kind {
        case .website:
            return item
        case .file, .folder:
            guard FileItemPolicy.acceptsByIdentity(item) else { return nil }
            var item = item
            item.path = nil
            return item
        case .application:
            // The rule every app from outside the app's pickers passes (`AppItemPolicy`).
            return AppItemPolicy.sanitized(item)
        }
    }
}

// MARK: - Restoring

/// What restoring a backup would change, for the confirmation before it happens.
public struct SettingsRestoreSummary: Equatable, Sendable {
    /// Archived groups in the backup.
    public var archivedGroupCount: Int
    /// Current archived groups, which Replace All replaces with the backup's.
    public var currentArchivedGroupCount: Int
    /// Merging: the backup's archived groups that would be added.
    public var mergedArchivedGroupCount: Int
    /// Merging: added groups that come in without their keyboard shortcut, because a current group
    /// (or one added before them) has those keys.
    public var clearedShortcutCount: Int
    /// Templates in the backup.
    public var templateCount: Int
    /// Current templates. Replace All replaces them only when the backup has templates.
    public var currentTemplateCount: Int
    /// Merging: the backup's templates that would be added.
    public var mergedTemplateCount: Int
    /// Triggers in the backup (all of them come in turned off).
    public var triggerCount: Int
    /// Merging: the backup's triggers that would be added — those of the groups it adds.
    public var mergedTriggerCount: Int
    /// Groups in the backup, and the items they hold.
    public var groupCount: Int
    public var itemCount: Int
    /// Items of the backup left out because they can't be opened safely.
    public var leftOutItemCount: Int
    /// Items of the backup kept without the app chosen to open them, which could run them.
    public var resetLaunchOptionCount: Int
    /// Items of the backup whose browser profile action comes in turned off and needs approval here.
    public var disabledLaunchActionCount: Int
    /// Current groups that a group of the same name in the backup takes the place of.
    public var replacedGroupCount: Int
    /// Current groups with no group of the same name in the backup; they're removed.
    public var removedGroupCount: Int
    /// Merging instead: the backup's groups that would be added, and the items they hold…
    public var mergedGroupCount: Int
    public var mergedItemCount: Int
    /// …and the backup's groups skipped because a current group has the same name or identifier.
    public var skippedGroupCount: Int

    /// The earlier names of `itemCount` and `mergedItemCount`, from when every item was called an app.
    public var appCount: Int { itemCount }
    public var mergedAppCount: Int { mergedItemCount }

    public init(
        backup: SettingsBackup,
        currentGroups: [DockGroup],
        currentArchivedGroups: [ArchivedGroup] = [],
        currentTemplates: [GroupTemplate] = []
    ) {
        groupCount = backup.groups.count
        itemCount = backup.itemCount
        leftOutItemCount = backup.leftOutItemCount
        resetLaunchOptionCount = backup.resetLaunchOptionCount
        disabledLaunchActionCount = backup.disabledLaunchActionCount
        let backupNames = Set(backup.groups.map(GroupStore.mergeName(of:)))
        let matching = currentGroups.filter { backupNames.contains(GroupStore.mergeName(of: $0)) }.count
        replacedGroupCount = matching
        removedGroupCount = currentGroups.count - matching
        let merged = GroupStore.merging(
            StoredGroups(active: backup.groups, archived: backup.archivedGroups),
            into: StoredGroups(active: currentGroups, archived: currentArchivedGroups)
        )
        mergedGroupCount = merged.active.count
        mergedItemCount = merged.active.reduce(0) { $0 + $1.apps.count }
        skippedGroupCount = backup.groups.count + backup.archivedGroups.count - merged.active.count - merged.archived.count
        archivedGroupCount = backup.archivedGroups.count
        currentArchivedGroupCount = currentArchivedGroups.count
        mergedArchivedGroupCount = merged.archived.count
        clearedShortcutCount = merged.clearedShortcutCount
        templateCount = backup.templates.count
        currentTemplateCount = currentTemplates.count
        mergedTemplateCount = TemplateStore.templatesAddedByMerging(backup.templates, into: currentTemplates).count
        triggerCount = backup.triggers.count
        let addedGroupIDs = Set(merged.active.map(\.id) + merged.archived.map(\.id))
        mergedTriggerCount = backup.triggers.filter { addedGroupIDs.contains($0.groupID) }.count
    }

    /// For the line about the backup's contents: its browser profile actions, which come in turned
    /// off until approved on this Mac; `nil` when there are none.
    public var profileApprovalNote: String? {
        guard disabledLaunchActionCount > 0 else { return nil }
        return Localization.format(
            "core.backup.approval.disabled",
            "%ld browser profile or shortcut action(s) arrived turned off and need approval.", disabledLaunchActionCount
        )
    }

    /// For the line about the backup's contents: its triggers, which come in turned off; `nil` when
    /// it has none.
    public var triggersNote: String? {
        let count = triggerCount
        switch count {
        case 0: return nil
        case 1: return Localization.string("core.backup.triggers.one", "It has 1 trigger. It comes in turned off: turn it on in Settings → Triggers.")
        default: return Localization.format("core.backup.triggers.other", "It has %ld triggers. They come in turned off: turn them on in Settings → Triggers.", count)
        }
    }

    /// For the line about merging: the triggers it adds, turned off; `nil` when it adds none.
    public var mergedTriggersNote: String? {
        let count = mergedTriggerCount
        switch count {
        case 0: return nil
        case 1: return Localization.string("core.backup.triggers.merges.one", "It adds 1 trigger, turned off.")
        default: return Localization.format("core.backup.triggers.merges.other", "It adds %ld triggers, turned off.", count)
        }
    }

    /// For the line about the backup's contents: its templates; `nil` when it has none.
    public var templatesNote: String? {
        let count = templateCount
        switch count {
        case 0: return nil
        case 1: return Localization.string("core.backup.library.templates.one", "It also has 1 template.")
        default: return Localization.format("core.backup.library.templates.other", "It also has %ld templates.", count)
        }
    }

    /// For the line about Replace All: what happens to the current templates — replaced by the
    /// backup's, or kept when it has none; `nil` when there are none here.
    public var replacedTemplatesNote: String? {
        let count = currentTemplateCount
        guard count > 0 else { return nil }
        guard templateCount > 0 else {
            return Localization.string("core.backup.library.keepsTemplates", "It has no templates; yours are kept.")
        }
        return count == 1
            ? Localization.string("core.backup.library.replacesTemplates.one", "Your template is replaced too.")
            : Localization.format("core.backup.library.replacesTemplates.other", "Your %ld templates are replaced too.", count)
    }

    /// For the line about merging: the templates it adds; `nil` when it adds none.
    public var mergedTemplatesNote: String? {
        let count = mergedTemplateCount
        switch count {
        case 0: return nil
        case 1: return Localization.string("core.backup.library.mergesTemplates.one", "It adds 1 template.")
        default: return Localization.format("core.backup.library.mergesTemplates.other", "It adds %ld templates.", count)
        }
    }

    /// For the line about the backup's contents: its archived groups; `nil` when it has none.
    public var archivedGroupsNote: String? {
        let count = archivedGroupCount
        switch count {
        case 0: return nil
        case 1: return Localization.string("core.backup.library.archived.one", "It also has 1 archived group.")
        default: return Localization.format("core.backup.library.archived.other", "It also has %ld archived groups.", count)
        }
    }

    /// For the line about Replace All: the current archived groups it replaces; `nil` when there are none.
    public var replacedArchivedGroupsNote: String? {
        let count = currentArchivedGroupCount
        switch count {
        case 0: return nil
        case 1: return Localization.string("core.backup.library.replacesArchived.one", "Your archived group is replaced too.")
        default: return Localization.format("core.backup.library.replacesArchived.other", "Your %ld archived groups are replaced too.", count)
        }
    }

    /// For the line about merging: groups that come in without their shortcut; `nil` when none do.
    public var clearedShortcutsNote: String? {
        let count = clearedShortcutCount
        switch count {
        case 0: return nil
        case 1:
            return Localization.string(
                "core.backup.library.clearedShortcuts.one",
                "1 group comes in without its keyboard shortcut: another group uses those keys."
            )
        default:
            return Localization.format(
                "core.backup.library.clearedShortcuts.other",
                "%ld groups come in without their keyboard shortcut: other groups use those keys.",
                count
            )
        }
    }
}

// MARK: - On-disk form

/// The fields every backup format has, read before the rest.
private struct BackupHeader: Decodable {
    var schemaVersion: Int
    var app: String
}

private struct BackupDocument: Codable {
    var schemaVersion: Int
    var app: String
    var appVersion: String
    var exportedAt: Date
    /// The active groups, then the archived ones, as in the groups file.
    var groups: [GroupEntry]
    /// Same contents as `preferences.json`.
    var preferences: PreferencesDocument
    /// Written only when there are templates, so a backup without them is as before.
    var templates: [GroupTemplate]?
    /// Written only when there are triggers, likewise.
    var triggers: LenientTriggers?

    init(_ backup: SettingsBackup) {
        schemaVersion = backup.schemaVersion
        app = SettingsBackup.appIdentifier
        appVersion = backup.appVersion
        exportedAt = backup.exportedAt
        groups = GroupEntry.entries(of: StoredGroups(active: backup.groups, archived: backup.archivedGroups))
        preferences = PreferencesDocument(preferences: backup.preferences)
        templates = backup.templates.isEmpty ? nil : backup.templates
        // No application's code hash or signing data leaves this Mac in a backup.
        triggers = backup.triggers.isEmpty ? nil : LenientTriggers(backup.triggers.map(\.droppingImportedIdentity))
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, app, appVersion, exportedAt, groups, preferences, templates, triggers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        app = try container.decode(String.self, forKey: .app)
        // Informational only.
        appVersion = container.decodeLeniently(String.self, forKey: .appVersion) ?? ""
        exportedAt = container.decodeLeniently(Date.self, forKey: .exportedAt) ?? Date(timeIntervalSince1970: 0)
        groups = try container.decode([GroupEntry].self, forKey: .groups)
        preferences = try container.decode(PreferencesDocument.self, forKey: .preferences)
        templates = try container.decodeIfPresent([GroupTemplate].self, forKey: .templates)
        // Leniently: a backup whose triggers can't be read still restores its groups.
        triggers = container.decodeLeniently(LenientTriggers.self, forKey: .triggers)
    }

    /// The `triggers` list, an entry that can't be read left out (`TriggersDocument.LenientTrigger`).
    struct LenientTriggers: Codable {
        var triggers: [GroupTrigger]

        init(_ triggers: [GroupTrigger]) {
            self.triggers = triggers
        }

        init(from decoder: Decoder) throws {
            triggers = try [TriggersDocument.LenientTrigger](from: decoder).compactMap(\.trigger)
        }

        func encode(to encoder: Encoder) throws {
            try triggers.encode(to: encoder)
        }
    }
}
