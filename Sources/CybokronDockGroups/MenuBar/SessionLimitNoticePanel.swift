import AppKit
import DockGroupsCore
import SwiftUI

/// The session clock's notice when a time limit is reached (session-clock.md §3.3): "Finish
/// “Writing”?" with Finish, 5 More Minutes and Ignore, in the trigger notice's panel and place (top
/// right, never key, VoiceOver announced). It takes the app's `NoticeSlot` first, so it never shows
/// over a trigger notice; it waits for it to close. After `SessionLimitNotice.answerTimeout` without
/// an answer it closes by itself and answers `.timedOut`: closing never finishes anything.
@MainActor
final class SessionLimitNoticePanel: SessionLimitNoticePresenting {
    private let model = SessionLimitNoticeModel()
    private let slot: NoticeSlot
    private var panel: TriggerNoticeWindow?
    private var waiting: CheckedContinuation<SessionLimitAnswer, Never>?
    private var timer: Task<Void, Never>?
    private var ticket: NoticeSlot.Ticket?

    init(slot: NoticeSlot) {
        self.slot = slot
    }

    func present(_ notice: SessionLimitNotice) async -> SessionLimitAnswer {
        finish(.dismissed)
        let ticket = NoticeSlot.Ticket()
        self.ticket = ticket
        guard await slot.acquire(ticket), self.ticket == ticket else {
            slot.release(ticket)
            return .dismissed
        }
        model.configure(for: notice)
        model.answer = { [weak self] answer in self?.finish(answer) }
        show()
        announce()
        return await withCheckedContinuation { continuation in
            waiting = continuation
            timer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: SessionLimitNotice.answerTimeout)
                guard !Task.isCancelled else { return }
                self?.finish(.timedOut)
            }
        }
    }

    func dismiss() {
        finish(.dismissed)
    }

    private func finish(_ answer: SessionLimitAnswer) {
        timer?.cancel()
        timer = nil
        panel?.orderOut(nil)
        if let ticket {
            self.ticket = nil
            slot.release(ticket)
        }
        let continuation = waiting
        waiting = nil
        continuation?.resume(returning: answer)
    }

    private func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.showAtTopRight()
    }

    private func makePanel() -> TriggerNoticeWindow {
        let panel = TriggerNoticeWindow()
        let hosting = FirstMouseHostingView(rootView: SessionLimitNoticeView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        return panel
    }

    private func announce() {
        let text = L10n.Triggers.Notice.announcement(model.title, model.detail)
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }
}

/// What the notice shows.
@MainActor
final class SessionLimitNoticeModel: ObservableObject {
    @Published var title = ""
    @Published var detail = ""
    var answer: (SessionLimitAnswer) -> Void = { _ in }

    func configure(for notice: SessionLimitNotice) {
        typealias Texts = L10n.SessionClock.Notice
        title = Texts.title(notice.groupName)
        if let reason = notice.lateReason {
            let time = notice.timeUpAt.formatted(date: .omitted, time: .shortened)
            detail = Texts.late(time, reason: reason)
        } else {
            detail = Texts.detail
        }
    }
}

private struct SessionLimitNoticeView: View {
    @ObservedObject var model: SessionLimitNoticeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "timer")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(verbatim: model.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Button(L10n.SessionClock.Notice.ignore) { model.answer(.ignore) }
                Spacer()
                Button(L10n.SessionClock.Notice.moreTime) { model.answer(.moreTime) }
                Button(L10n.Triggers.Editor.finish) { model.answer(.finish) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
        .accessibilityElement(children: .contain)
    }
}
