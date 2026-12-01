import DockGroupsCore
import SwiftUI

/// The group window's time per group (session-clock.md §2.2, §5.1): Today and This Week, whole
/// minutes by Foundation, "—" without an entry, and "*" with a short tooltip when some time
/// couldn't be counted. Shown only while Settings → Switching → Keep Time per Group is on; then the
/// totals follow the recorded times and are read again once a minute while the rows show (the
/// running session's time is part of them). Nothing shows, and nothing is read, while it's off.
struct GroupTimeTotalsRows: View {
    @ObservedObject var clock: SessionClock
    let groupID: DockGroup.ID

    var body: some View {
        if clock.displayedTimes() != nil {
            row(L10n.SessionClock.Totals.today, \.today)
            row(L10n.SessionClock.Totals.thisWeek, \.thisWeek)
        }
    }

    /// One total, worked out again at each minute (a Form row each, so each has its own timeline).
    private func row(_ title: String, _ part: KeyPath<SessionTimesTotals, SessionTimesTotal>) -> some View {
        TimelineView(.everyMinute) { context in
            let total = SessionTimesTotals.make(clock.displayedTimes(), group: groupID, now: context.date, calendar: .current)[keyPath: part]
            let note = total.isUnknown ? L10n.SessionClock.Totals.unknown : ""
            LabeledContent(title) {
                Text(total.text(locale: .autoupdatingCurrent))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help(note)
                    .accessibilityValue(note)
            }
        }
    }
}
