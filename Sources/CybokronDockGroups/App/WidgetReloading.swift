import WidgetKit

/// Asks the widget extension to redraw from the snapshot the app just wrote or removed (design
/// widgets-and-controls.md §2.3). Only the main app calls it, through `WidgetSnapshotWriter`'s
/// `filesChanged`; the extension never reloads anything itself.
enum WidgetReloading {
    /// The widgets' timelines and, on macOS 26 and later, the Control Center controls (whose value
    /// — the chosen group's name, or "Open Dock Groups" once it's gone — comes from the snapshot).
    @MainActor
    static func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(macOS 26.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }
}
