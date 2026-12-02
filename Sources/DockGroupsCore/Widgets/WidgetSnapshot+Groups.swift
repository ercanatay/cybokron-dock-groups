import DockGroupsWidgetModel
import Foundation

extension WidgetSnapshot {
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
}
