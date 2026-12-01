import Foundation

/// What the menu bar item shows (design session-clock.md §3.1, D1): the app's symbol while no
/// group is current, else the current group's emoji — with how long it has been current when
/// "Show Time in the Menu Bar" is on and the group has a clock session. Never the group's name.
public enum MenuBarClockLabel: Hashable, Sendable {
    /// The app's symbol, as before the session clock.
    case appIcon
    case emoji(String)
    /// "🖋 12m": the emoji and the elapsed whole minutes, formatted by Foundation.
    case emojiAndTime(emoji: String, time: String)

    /// The item's title; `nil` for the app's symbol.
    public var title: String? {
        switch self {
        case .appIcon: nil
        case .emoji(let emoji): emoji
        case .emojiAndTime(let emoji, let time): "\(emoji) \(time)"
        }
    }

    /// The label for the current group's `emoji` (`nil`: no group is current), the elapsed time of
    /// its clock session (`nil`: it has none, e.g. it was shown again by Finish) and the setting.
    public static func make(emoji: String?, elapsed: Duration?, showsTime: Bool, locale: Locale) -> MenuBarClockLabel {
        guard let emoji = emoji?.trimmingCharacters(in: .whitespacesAndNewlines), !emoji.isEmpty else {
            return .appIcon
        }
        guard showsTime, let elapsed else { return .emoji(emoji) }
        return .emojiAndTime(emoji: emoji, time: elapsedText(elapsed, locale: locale))
    }

    /// Whole elapsed minutes in the locale's abbreviated hours and minutes ("0m", "12m", "1h 5m"):
    /// seconds are dropped, never rounded up, so under a minute reads "0m" and the text changes
    /// exactly when the next minute is reached.
    public static func elapsedText(_ elapsed: Duration, locale: Locale) -> String {
        let minutes = max(elapsed.components.seconds, 0) / 60
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute]
        formatter.zeroFormattingBehavior = .dropAll
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: TimeInterval(minutes * 60)) ?? "\(minutes)"
    }

    /// How long until the elapsed time reaches its next whole minute — when the label's text
    /// changes next. Always more than zero and at most a minute.
    public static func delayUntilNextMinute(after elapsed: Duration) -> Duration {
        let minute = Duration.seconds(60)
        guard elapsed > .zero else { return minute }
        let parts = elapsed.components
        let intoMinute = Duration.seconds(parts.seconds % 60) + Duration(secondsComponent: 0, attosecondsComponent: parts.attoseconds)
        let remaining = minute - intoMinute
        return remaining > .zero ? remaining : minute
    }
}
