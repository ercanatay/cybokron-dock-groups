import Foundation

/// What a widget of a given size shows for a snapshot read (design widgets-and-controls.md §6.1,
/// §7). The links a display opens are in `WidgetLink.swift`.
public enum WidgetDisplay: Equatable, Sendable {
    /// No usable snapshot (none, unreadable, stale, a newer format, no container, widget data off):
    /// only "Open Dock Groups".
    case openApp
    /// The app has no groups.
    case noGroups
    /// The groups to list, in order, and how many more there are (large widgets only; otherwise 0).
    case groups([Row], moreCount: Int)

    public enum Size: Sendable, CaseIterable {
        case small, medium, large

        /// The most groups a widget of this size lists.
        public var limit: Int {
            switch self {
            case .small: 1
            case .medium: 4
            case .large: 10
            }
        }
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var emoji: String?
        public var isCurrent: Bool

        public init(id: UUID, name: String, emoji: String?, isCurrent: Bool) {
            self.id = id
            self.name = name
            self.emoji = emoji
            self.isCurrent = isCurrent
        }
    }

    /// - Small: the current group or, with none current (or the current one not listed), the
    ///   first group.
    /// - Medium: the first four groups in list order.
    /// - Large: the first ten, and how many of the app's groups aren't shown ("+N more").
    ///
    /// A snapshot that lists no group although the app has some (every row was dropped as
    /// unreadable) shows "Open Dock Groups".
    public init(_ result: WidgetSnapshotReader.Result, size: Size) {
        guard case .usable(let snapshot) = result else {
            self = .openApp
            return
        }
        guard !snapshot.groups.isEmpty else {
            self = snapshot.totalGroups == 0 ? .noGroups : .openApp
            return
        }
        let rows = snapshot.groups.map { group in
            Row(id: group.id, name: group.name, emoji: group.emoji, isCurrent: group.id == snapshot.activeGroupID)
        }
        switch size {
        case .small:
            self = .groups([rows.first(where: \.isCurrent) ?? rows[0]], moreCount: 0)
        case .medium:
            self = .groups(Array(rows.prefix(size.limit)), moreCount: 0)
        case .large:
            let shown = Array(rows.prefix(size.limit))
            self = .groups(shown, moreCount: max(snapshot.totalGroups - shown.count, 0))
        }
    }
}
