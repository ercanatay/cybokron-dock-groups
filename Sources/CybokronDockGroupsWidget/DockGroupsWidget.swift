import DockGroupsWidgetModel
import SwiftUI
import WidgetKit

/// The widget extension (design widgets-and-controls.md §2.1, §6): one widget kind that lists the
/// groups from `widget-snapshot.json` and, on macOS 26 and later, the Control Center control
/// "Start Group". It links `DockGroupsWidgetModel` and nothing else of the app; its only actions
/// are the app's existing links that `WidgetLink` builds (`start/`, `open/`, `groups`). The app
/// reloads the timelines and controls after writing the snapshot.
@main
struct DockGroupsWidgetBundle: WidgetBundle {
    var body: some Widget {
        DockGroupsWidget()
        if #available(macOS 26.0, *) {
            StartGroupControl()
        }
    }
}

struct DockGroupsWidget: Widget {
    static let kind = "com.cybokron.dockgroups.widget.groups"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotTimelineProvider()) { entry in
            DockGroupsWidgetView(entry: entry)
        }
        .configurationDisplayName(WidgetText.displayName)
        .description(WidgetText.description)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let result: WidgetSnapshotReader.Result
}

/// One entry from the snapshot as it is now. The timeline never refreshes by itself (`.never`):
/// the app reloads it after each write, and every six hours while it runs.
struct SnapshotTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), result: .missing)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(Self.read())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        completion(Timeline(entries: [Self.read()], policy: .never))
    }

    static func read() -> SnapshotEntry {
        let now = Date()
        return SnapshotEntry(date: now, result: WidgetSnapshotReader.read(from: WidgetSnapshotLocation.current(), now: now))
    }
}
