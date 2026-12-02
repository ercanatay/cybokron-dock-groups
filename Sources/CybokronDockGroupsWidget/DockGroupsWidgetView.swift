import DockGroupsWidgetModel
import SwiftUI
import WidgetKit

/// The widget's three sizes (design §6.1) and its fallback (§7). Every click opens one of the
/// app's existing links, built by `WidgetLink` only: a group's popup (`open/`), Start
/// (`start/`) or the group window (`groups`). No button runs anything in the extension.
struct DockGroupsWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let display = WidgetDisplay(entry.result, size: size)
        content(display)
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(display.widgetLink(size: size).url)
    }

    @ViewBuilder
    private func content(_ display: WidgetDisplay) -> some View {
        switch display {
        case .openApp:
            FallbackView(text: WidgetText.openApp, detail: nil)
        case .noGroups:
            FallbackView(text: WidgetText.noGroups, detail: WidgetText.openApp)
        case .groups(let rows, let moreCount):
            if family == .systemSmall, let row = rows.first {
                SmallGroupView(row: row)
            } else {
                GroupListView(rows: rows, moreCount: moreCount)
            }
        }
    }

    private var size: WidgetDisplay.Size {
        switch family {
        case .systemSmall: .small
        case .systemLarge, .systemExtraLarge: .large
        default: .medium
        }
    }
}

/// "Open Dock Groups" (and, with no groups, "No groups yet" above it).
private struct FallbackView: View {
    let text: String
    let detail: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2")
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(text)
                .font(.headline)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The current group, or the first one.
private struct SmallGroupView: View {
    let row: WidgetDisplay.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupEmoji(emoji: row.emoji, font: .largeTitle)
            Spacer(minLength: 0)
            Text(row.name)
                .font(.headline)
                .lineLimit(2)
            if row.isCurrent {
                CurrentBadge()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Up to four (medium) or ten (large) groups, then "+N more". A row opens the group's popup; the
/// Start pill (not on the current group) starts it; "+N more" opens the group window.
private struct GroupListView: View {
    let rows: [WidgetDisplay.Row]
    let moreCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    Link(destination: row.openLink.url) {
                        HStack(spacing: 8) {
                            GroupEmoji(emoji: row.emoji, font: .title3)
                                .frame(width: 24)
                            Text(row.name)
                                .font(.body)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if row.isCurrent {
                                CurrentBadge()
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let start = row.startLink {
                        Link(destination: start.url) {
                            StartPill()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if moreCount > 0 {
                Link(destination: WidgetDisplay.moreLink.url) {
                    Text(WidgetText.more(moreCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct GroupEmoji: View {
    let emoji: String?
    let font: Font

    var body: some View {
        if let emoji, !emoji.isEmpty {
            Text(verbatim: emoji)
                .font(font)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "square.stack")
                .font(font)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}

private struct StartPill: View {
    var body: some View {
        Label(WidgetText.start, systemImage: "play.fill")
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.tint.opacity(0.25), in: Capsule())
    }
}

private struct CurrentBadge: View {
    var body: some View {
        Text(WidgetText.current)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.tint.opacity(0.2), in: Capsule())
    }
}
