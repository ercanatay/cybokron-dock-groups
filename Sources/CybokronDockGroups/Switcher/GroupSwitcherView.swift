import AppKit
import DockGroupsCore
import SwiftUI

/// The switcher's list (docs/design/group-switcher.md §4.2): one row per active group — emoji,
/// name, a check mark on the current group, and the quick-select digit — with the selection
/// highlighted, and under it what Start does for the selection. When the quick-tap guard held, the
/// detail line is marked as a warning: the user reads it and presses Return or clicks again.
struct GroupSwitcherView: View {
    static let width: CGFloat = 380
    static let rowHeight: CGFloat = 34
    static let maxVisibleRows = 12
    static let padding: CGFloat = 10
    static let detailHeight: CGFloat = 52

    static func height(rowCount: Int) -> CGFloat {
        CGFloat(min(max(rowCount, 1), maxVisibleRows)) * rowHeight + detailHeight + padding * 2
    }

    @ObservedObject var model: GroupSwitcherModel
    let onClick: (DockGroup.ID, GroupSwitcherState.Choice) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = PanelPalette.forScheme(colorScheme)
        VStack(spacing: 0) {
            list(palette: palette)
            Divider().padding(.vertical, 4)
            detail(palette: palette)
        }
        .padding(Self.padding)
        .frame(width: Self.width, height: Self.height(rowCount: model.state.rows.count), alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.MenuBar.groupsHeader)
    }

    private func list(palette: PanelPalette) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: model.state.rows.count > Self.maxVisibleRows) {
                VStack(spacing: 0) {
                    ForEach(Array(model.state.rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, isSelected: index == model.state.selectedIndex, palette: palette)
                            .id(row.id)
                    }
                }
            }
            .frame(height: CGFloat(min(model.state.rows.count, Self.maxVisibleRows)) * Self.rowHeight)
            .onAppear { proxy.scrollTo(model.state.selection.id) }
            .onChange(of: model.state.selectedIndex) { _, _ in
                proxy.scrollTo(model.state.selection.id)
            }
        }
    }

    private func rowView(_ row: GroupSwitcherState.Row, isSelected: Bool, palette: PanelPalette) -> some View {
        HStack(spacing: 10) {
            Text(row.emoji.isEmpty ? DockGroup.defaultEmoji : row.emoji)
                .font(.system(size: 18))
                .frame(width: 26)
            Text(row.name)
                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if row.isCurrent {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(PanelPalette.teal)
                    .accessibilityHidden(true)
            }
            if let digit = row.digit {
                Text(String(digit))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? palette.pressed : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onClick(row.id, GroupSwitcherKeys.choice(for: NSEvent.modifierFlags))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.isCurrent ? "\(row.name), \(L10n.Switching.Popup.current)" : row.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onClick(row.id, .start) }
    }

    private func detail(palette: PanelPalette) -> some View {
        HStack(alignment: .top, spacing: 6) {
            if model.state.isQuitGuardShown {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(PanelPalette.warning)
                    .accessibilityHidden(true)
            }
            Text(model.detail)
                .font(.system(size: 12, weight: model.state.isQuitGuardShown ? .semibold : .regular))
                .foregroundStyle(model.state.isQuitGuardShown ? PanelPalette.warning : palette.secondaryText)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
