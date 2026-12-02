import Foundation

/// The only links the widgets and the Control Center control open (design widgets-and-controls.md
/// §1, §2.4, W3). They are the app's existing links, carried out by its existing handler with its
/// existing rules (cooldown, group lookup, the problem and quit alerts); a widget adds no command
/// and no privilege, and nothing from the snapshot file becomes part of a URL except a parsed
/// `UUID`.
///
/// | Link | URL | App command |
/// | --- | --- | --- |
/// | `start` | `cybokrondockgroups://start/<uuid>` | `SwitchingURLCommand.start` |
/// | `showGroup` | `cybokrondockgroups://open/<uuid>` | `URLCommand.showGroup` (the popup) |
/// | `openApp` | `cybokrondockgroups://groups` | `URLCommand.manageGroups` |
///
/// There's no finish, quit, hide, close, launch, capture or settings link, and none can be built.
public enum WidgetLink: Hashable, Sendable {
    /// Start the group.
    case start(UUID)
    /// Show the group's popup.
    case showGroup(UUID)
    /// Open the group window ("Open Dock Groups").
    case openApp

    public static let scheme = "cybokrondockgroups"
    /// Every command a widget link names.
    public static let verbs: Set<String> = ["start", "open", "groups"]

    public var verb: String {
        switch self {
        case .start: "start"
        case .showGroup: "open"
        case .openApp: "groups"
        }
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = verb
        switch self {
        case .start(let id), .showGroup(let id):
            components.path = "/" + id.uuidString
        case .openApp:
            break
        }
        // A scheme, a fixed host and a UUID always make a URL.
        return components.url!
    }
}

extension WidgetDisplay {
    /// The link for a click anywhere on the widget outside its own links (`widgetURL`):
    /// - small, showing a group: the current group's popup, or — no group current — Start for the
    ///   first group (design §6.1);
    /// - otherwise, and for every fallback ("Open Dock Groups", "No groups yet"): the group window.
    public func widgetLink(size: Size) -> WidgetLink {
        guard size == .small, case .groups(let rows, _) = self, let row = rows.first else { return .openApp }
        return row.isCurrent ? row.openLink : .start(row.id)
    }

    /// The link of "+N more" (large widget): the group window.
    public static let moreLink = WidgetLink.openApp
}

extension WidgetDisplay.Row {
    /// A row's own link: the group's popup.
    public var openLink: WidgetLink { .showGroup(id) }

    /// The row's Start pill; `nil` for the current group, which has none.
    public var startLink: WidgetLink? { isCurrent ? nil : .start(id) }
}

/// What the Control Center control "Start Group" shows and opens (design §6.2, W4; macOS 26+).
/// The control is configured with a group; its button only ever opens `start/<uuid>` for that
/// group or, when it can't, `groups`.
public enum WidgetControlState: Equatable, Sendable {
    /// The user hasn't chosen a group: "Choose a group", opens the app.
    case chooseGroup
    /// The chosen group isn't in a usable snapshot (deleted or archived, or no container, no
    /// file, stale, unreadable, widget data off): "Open Dock Groups", opens the app.
    case openApp
    /// The chosen group, as the snapshot lists it.
    case group(WidgetDisplay.Row)

    /// - Parameters:
    ///   - result: The snapshot as read now.
    ///   - selectedGroupID: The group the control is configured with; `nil` when none is.
    public init(_ result: WidgetSnapshotReader.Result, selectedGroupID: UUID?) {
        guard let selectedGroupID else {
            self = .chooseGroup
            return
        }
        guard case .usable(let snapshot) = result,
              let group = snapshot.groups.first(where: { $0.id == selectedGroupID })
        else {
            self = .openApp
            return
        }
        self = .group(WidgetDisplay.Row(
            id: group.id,
            name: group.name,
            emoji: group.emoji,
            isCurrent: group.id == snapshot.activeGroupID
        ))
    }

    /// The group the button starts; `nil` when it only opens the app.
    public var groupID: UUID? {
        guard case .group(let row) = self else { return nil }
        return row.id
    }

    /// What the button opens.
    public var link: WidgetLink {
        groupID.map(WidgetLink.start) ?? .openApp
    }

    /// The groups the user can choose from when configuring the control: those of a usable
    /// snapshot, in list order; none otherwise.
    public static func choices(_ result: WidgetSnapshotReader.Result) -> [WidgetDisplay.Row] {
        guard case .usable(let snapshot) = result else { return [] }
        return snapshot.groups.map { group in
            WidgetDisplay.Row(id: group.id, name: group.name, emoji: group.emoji, isCurrent: group.id == snapshot.activeGroupID)
        }
    }
}
