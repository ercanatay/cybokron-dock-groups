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
        String(localized: "widget.description", defaultValue: "Shows your groups.", table: table)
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

    static func more(_ count: Int) -> String {
        String(format: String(localized: "widget.more", defaultValue: "+%ld more", table: table), count)
    }
}
