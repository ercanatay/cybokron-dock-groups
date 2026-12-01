import AppKit
import Testing
@testable import CybokronDockGroups
@testable import DockGroupsCore

/// The menu bar item's button for each session clock label (session-clock.md §3.1).
@Suite("Menu bar label")
@MainActor
struct MenuBarLabelTests {
    @Test func appIconIsTheTemplateSymbolWithoutTitle() {
        let button = NSButton()
        StatusBarController.apply(.emoji("🖋"), to: button)
        StatusBarController.apply(.appIcon, to: button)
        #expect(button.image?.isTemplate == true)
        #expect(button.title.isEmpty)
        #expect(button.accessibilityLabel() == AppInfo.name)
    }

    @Test func emojiReplacesTheSymbol() {
        let button = NSButton()
        StatusBarController.apply(.emoji("🖋"), to: button)
        #expect(button.image == nil)
        #expect(button.title == "🖋")
    }

    @Test func emojiAndTimeUseDigitsOfOneWidth() throws {
        let button = NSButton()
        StatusBarController.apply(.emojiAndTime(emoji: "🖋", time: "12m"), to: button)
        #expect(button.image == nil)
        #expect(button.attributedTitle.string == "🖋 12m")
        let font = try #require(button.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let features = font.fontDescriptor.object(forKey: .featureSettings) as? [[NSFontDescriptor.FeatureKey: Int]]
        #expect(features?.isEmpty == false, "monospaced digits come from a font feature")
        #expect(button.accessibilityLabel() == "\(AppInfo.name), 🖋 12m")
    }
}
