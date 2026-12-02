import Foundation

/// What the widgets may show about the groups (design widgets-and-controls.md §2.2, §3): the
/// active groups' identifiers, names and emoji in list order, which one is current and how many
/// there are. Never times, history, items, apps, paths or anything else.
///
/// Written by the main app only (`WidgetSnapshotWriter`) to `widget-snapshot.json` in the app group
/// container; read through `WidgetSnapshotReader`, which fails closed (§7).
public struct WidgetSnapshot: Equatable, Sendable {
    public static let currentFormatVersion = 1
    /// The most groups a snapshot lists; `totalGroups` keeps the true count.
    public static let maximumGroupCount = 24
    /// A name is cut to this many characters.
    public static let maximumNameLength = 64
    /// The file is never larger than this: a larger one isn't written, nor read.
    public static let maximumFileSize = 64 * 1024

    public struct Group: Equatable, Sendable {
        public var id: UUID
        public var name: String
        /// One grapheme cluster; `nil` when the group has none.
        public var emoji: String?

        public init(id: UUID, name: String, emoji: String?) {
            self.id = id
            self.name = name
            self.emoji = emoji
        }
    }

    /// What decides whether the file needs writing: everything except `writtenAt`.
    public struct Content: Equatable, Sendable {
        public var activeGroupID: UUID?
        public var groups: [Group]
        public var totalGroups: Int
    }

    public var formatVersion: Int
    /// When the main app wrote the file, in whole seconds.
    public var writtenAt: Date
    /// The current group (`ContextSession.current`); `nil` when none is.
    public var activeGroupID: UUID?
    /// At most `maximumGroupCount` groups, in list order.
    public var groups: [Group]
    /// How many active groups there are, listed or not.
    public var totalGroups: Int

    public init(writtenAt: Date, activeGroupID: UUID?, groups: [Group], totalGroups: Int) {
        formatVersion = Self.currentFormatVersion
        self.writtenAt = Date(timeIntervalSince1970: writtenAt.timeIntervalSince1970.rounded(.down))
        self.activeGroupID = activeGroupID
        self.groups = Array(groups.prefix(Self.maximumGroupCount))
        self.totalGroups = max(totalGroups, self.groups.count)
    }

    /// The snapshot of the active groups `groups` (in list order), with `activeGroupID` current
    /// when it's one of them. Names are cut to `maximumNameLength` characters and emoji to one
    /// grapheme cluster.
    public init(groups: [DockGroup], activeGroupID: UUID?, writtenAt: Date) {
        let listed = groups.prefix(Self.maximumGroupCount).map { group in
            Group(
                id: group.id,
                name: String(group.name.prefix(Self.maximumNameLength)),
                emoji: group.emoji.first.map(String.init)
            )
        }
        let active = activeGroupID.flatMap { id in groups.contains { $0.id == id } ? id : nil }
        self.init(writtenAt: writtenAt, activeGroupID: active, groups: listed, totalGroups: groups.count)
    }

    public var content: Content {
        Content(activeGroupID: activeGroupID, groups: groups, totalGroups: totalGroups)
    }

    /// Compact JSON with sorted keys; `writtenAt` is whole seconds since 1970.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(WidgetSnapshotDocument(self))
    }
}

/// The file's JSON shape. Decoding is tolerant per entry; `WidgetSnapshotReader` decides whether
/// the whole file can be used.
struct WidgetSnapshotDocument: Codable {
    struct Entry: Codable {
        var id: String?
        var name: String?
        var emoji: String?

        private enum CodingKeys: String, CodingKey { case id, name, emoji }

        init(_ group: WidgetSnapshot.Group) {
            id = group.id.uuidString
            name = group.name
            emoji = group.emoji
        }

        init(from decoder: Decoder) throws {
            // A row that isn't an object, or whose values have the wrong types, decodes as empty
            // and is dropped by the reader.
            guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            id = container.decodeLeniently(String.self, forKey: .id)
            name = container.decodeLeniently(String.self, forKey: .name)
            emoji = container.decodeLeniently(String.self, forKey: .emoji)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(id, forKey: .id)
            try container.encodeIfPresent(name, forKey: .name)
            try container.encodeIfPresent(emoji, forKey: .emoji)
        }
    }

    var formatVersion: Int?
    var writtenAt: Double?
    var activeGroupID: String?
    var groups: [Entry]?
    var totalGroups: Int?

    private enum CodingKeys: String, CodingKey { case formatVersion, writtenAt, activeGroupID, groups, totalGroups }

    init(_ snapshot: WidgetSnapshot) {
        formatVersion = snapshot.formatVersion
        writtenAt = snapshot.writtenAt.timeIntervalSince1970
        activeGroupID = snapshot.activeGroupID?.uuidString
        groups = snapshot.groups.map(Entry.init)
        totalGroups = snapshot.totalGroups
    }

    init(from decoder: Decoder) throws {
        // Requiring an object rejects files that aren't snapshots at all; within it every value
        // is optional and unknown keys are ignored.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = container.decodeLeniently(Int.self, forKey: .formatVersion)
        writtenAt = container.decodeLeniently(Double.self, forKey: .writtenAt)
        activeGroupID = container.decodeLeniently(String.self, forKey: .activeGroupID)
        groups = container.decodeLeniently([Entry].self, forKey: .groups)
        totalGroups = container.decodeLeniently(Int.self, forKey: .totalGroups)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(formatVersion, forKey: .formatVersion)
        try container.encodeIfPresent(writtenAt.flatMap { Int(exactly: $0.rounded(.down)) }, forKey: .writtenAt)
        try container.encodeIfPresent(activeGroupID, forKey: .activeGroupID)
        try container.encodeIfPresent(groups, forKey: .groups)
        try container.encodeIfPresent(totalGroups, forKey: .totalGroups)
    }
}

/// Reads a snapshot the way the widget extension will (design §7, W2, W7): anything it can't
/// trust is `stale` or `unusable`, and the widget then only offers to open the app.
public enum WidgetSnapshotReader {
    /// A snapshot older than this is stale (W2).
    public static let maximumAge: TimeInterval = 24 * 60 * 60
    /// A snapshot dated further in the future than this is stale too (a clock set back).
    public static let maximumFutureSkew: TimeInterval = 5 * 60

    public enum Result: Equatable, Sendable {
        /// Safe to show.
        case usable(WidgetSnapshot)
        /// No app group container (e.g. an ad hoc build).
        case unavailable
        /// No file: widget data is off, or the app hasn't written one yet.
        case missing
        /// Older than `maximumAge`, or dated more than `maximumFutureSkew` ahead of `now`.
        case stale
        /// Unreadable, larger than `WidgetSnapshot.maximumFileSize`, not a snapshot, or a newer
        /// format.
        case unusable
    }

    /// Reads the file at `url` (`nil`: no container) without reading more than the size cap.
    public static func read(from url: URL?, now: Date = Date()) -> Result {
        guard let url else { return .unavailable }
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= WidgetSnapshot.maximumFileSize,
              let handle = try? FileHandle(forReadingFrom: url)
        else { return .unusable }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: WidgetSnapshot.maximumFileSize + 1) else { return .unusable }
        return decode(data, now: now)
    }

    /// Decodes `data`. Rows whose `id` isn't a UUID or whose name is empty are left out; at most
    /// `WidgetSnapshot.maximumGroupCount` rows are kept.
    public static func decode(_ data: Data, now: Date = Date()) -> Result {
        guard data.count <= WidgetSnapshot.maximumFileSize,
              let document = try? JSONDecoder().decode(WidgetSnapshotDocument.self, from: data),
              let version = document.formatVersion,
              version == WidgetSnapshot.currentFormatVersion,
              let seconds = document.writtenAt, seconds.isFinite,
              let entries = document.groups
        else { return .unusable }
        let writtenAt = Date(timeIntervalSince1970: seconds)
        let age = now.timeIntervalSince(writtenAt)
        guard age <= maximumAge, age >= -maximumFutureSkew else { return .stale }
        let groups: [WidgetSnapshot.Group] = entries.compactMap { entry in
            guard let id = entry.id.flatMap(UUID.init(uuidString:)),
                  let name = entry.name, !name.isEmpty
            else { return nil }
            let emoji = entry.emoji.flatMap { $0.first.map(String.init) }
            return WidgetSnapshot.Group(id: id, name: String(name.prefix(WidgetSnapshot.maximumNameLength)), emoji: emoji)
        }
        let active = document.activeGroupID.flatMap(UUID.init(uuidString:))
        let snapshot = WidgetSnapshot(
            writtenAt: writtenAt,
            activeGroupID: active,
            groups: groups,
            totalGroups: max(document.totalGroups ?? 0, 0)
        )
        return .usable(snapshot)
    }
}
