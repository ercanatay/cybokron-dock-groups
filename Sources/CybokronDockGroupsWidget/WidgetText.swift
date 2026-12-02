import Foundation

/// The widget's own text. The extension is a bundle of its own and can't read the app's
/// `Localizable.strings`; its keys go in a `Widget.strings` table bundled with the extension
/// (design §6.3, W8). Until that table exists the English defaults below are shown.
enum WidgetText {
    static let table = "Widget"

    static var displayName: String {
        String(localized: "widget.displayName", defaultValue: "Dock Groups", table: table)
    }

    static var description: String {
        String(localized: "widget.description", defaultValue: "Start a group or show its popup.", table: table)
    }

    static var current: String {
        String(localized: "widget.current", defaultValue: "Current", table: table)
    }

    static var openApp: String {
        String(localized: "widget.openApp", defaultValue: "Open Dock Groups", table: table)
    }

    static var noGroups: String {
        String(localized: "widget.noGroups", defaultValue: "No groups yet", table: table)
    }

    static var start: String {
        String(localized: "widget.start", defaultValue: "Start", table: table)
    }

    static var chooseGroup: String {
        String(localized: "widget.control.chooseGroup", defaultValue: "Choose a group", table: table)
    }

    static func more(_ count: Int) -> String {
        String(format: String(localized: "widget.more", defaultValue: "+%ld more", table: table), count)
    }

    // The control's name and description in the Control Center gallery. (Its intents spell their
    // titles out where they're declared, so Xcode's metadata step can extract them.)
    static let controlDisplayName = LocalizedStringResource(
        "widget.control.displayName", defaultValue: "Start Group", table: "Widget"
    )
    static let controlDescription = LocalizedStringResource(
        "widget.control.description", defaultValue: "Starts the group you choose.", table: "Widget"
    )
}
