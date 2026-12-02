import AppIntents
import DockGroupsWidgetModel
import SwiftUI
import WidgetKit

/// The Control Center control "Start Group" (design widgets-and-controls.md §6.2, W4), macOS 26
/// and later only: the bundle adds it inside `if #available(macOS 26.0, *)`.
///
/// The user configures it with one of the groups in the widget snapshot. Its button opens the
/// app's own link — `cybokrondockgroups://start/<uuid>` for that group, or
/// `cybokrondockgroups://groups` when no group is chosen ("Choose a group") or the chosen one
/// isn't in a usable snapshot ("Open Dock Groups") — and the app carries it out like any other
/// link. Nothing runs in the extension but reading the snapshot and building that URL
/// (`WidgetControlState`).
@available(macOS 26.0, *)
struct StartGroupControl: ControlWidget {
    static let kind = "com.cybokron.dockgroups.widget.start-group"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: Self.kind, provider: StartGroupControlProvider()) { state in
            ControlWidgetButton(action: StartGroupControlIntent(groupID: state.groupID)) {
                switch state {
                case .chooseGroup:
                    Label(WidgetText.chooseGroup, systemImage: "square.grid.2x2")
                case .openApp:
                    Label(WidgetText.openApp, systemImage: "square.grid.2x2")
                case .group(let row):
                    Label(StartGroupControlProvider.title(of: row), systemImage: "play.fill")
                }
            }
        }
        .displayName(WidgetText.controlDisplayName)
        .description(WidgetText.controlDescription)
        .promptsForUserConfiguration()
    }
}

/// What the control shows, read from the snapshot each time the system asks; the app reloads the
/// controls after every write or removal of the snapshot.
@available(macOS 26.0, *)
struct StartGroupControlProvider: AppIntentControlValueProvider {
    func previewValue(configuration: StartGroupControlConfiguration) -> WidgetControlState {
        .chooseGroup
    }

    func currentValue(configuration: StartGroupControlConfiguration) async throws -> WidgetControlState {
        Self.state(selectedGroupID: configuration.group?.id)
    }

    static func state(selectedGroupID: UUID?) -> WidgetControlState {
        WidgetControlState(
            WidgetSnapshotReader.read(from: WidgetSnapshotLocation.current()),
            selectedGroupID: selectedGroupID
        )
    }

    static func title(of row: WidgetDisplay.Row) -> String {
        guard let emoji = row.emoji, !emoji.isEmpty else { return row.name }
        return "\(emoji) \(row.name)"
    }
}

/// The control's configuration: the group it starts.
@available(macOS 26.0, *)
struct StartGroupControlConfiguration: ControlConfigurationIntent {
    static let title = LocalizedStringResource("widget.control.displayName", defaultValue: "Start Group", table: "Widget")
    static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("widget.control.group", defaultValue: "Group", table: "Widget"))
    var group: ControlGroupEntity?

    init() {}
}

/// The button's action. It re-reads the snapshot when clicked, so a group deleted, archived or
/// gone stale since the control was drawn opens only the group window, and opens the app's link
/// through `OpenURLIntent`. `groupID` is only ever looked up in the snapshot; any other value
/// (including one a caller made up) opens `groups`. Not offered in Shortcuts or Spotlight.
@available(macOS 26.0, *)
struct StartGroupControlIntent: AppIntent {
    static let title = LocalizedStringResource("widget.control.displayName", defaultValue: "Start Group", table: "Widget")
    static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("widget.control.group", defaultValue: "Group", table: "Widget"))
    var groupID: String

    init() {}

    init(groupID: UUID?) {
        self.groupID = groupID?.uuidString ?? ""
    }

    func perform() async throws -> some IntentResult & OpensIntent {
        let state = StartGroupControlProvider.state(selectedGroupID: UUID(uuidString: groupID))
        return .result(opensIntent: OpenURLIntent(state.link.url))
    }
}

/// A group the control can be configured with: the snapshot's groups, nothing else.
@available(macOS 26.0, *)
struct ControlGroupEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("widget.control.group", defaultValue: "Group", table: "Widget"))
    }

    static var defaultQuery: ControlGroupQuery { ControlGroupQuery() }

    let id: UUID
    let title: String

    init(_ row: WidgetDisplay.Row) {
        id = row.id
        title = StartGroupControlProvider.title(of: row)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

@available(macOS 26.0, *)
struct ControlGroupQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ControlGroupEntity] {
        Self.choices().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ControlGroupEntity] {
        Self.choices()
    }

    static func choices() -> [ControlGroupEntity] {
        WidgetControlState.choices(WidgetSnapshotReader.read(from: WidgetSnapshotLocation.current()))
            .map(ControlGroupEntity.init)
    }
}
