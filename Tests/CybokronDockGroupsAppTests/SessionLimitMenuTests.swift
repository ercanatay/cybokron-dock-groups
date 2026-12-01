import AppKit
import CoreGraphics
import Testing
@testable import CybokronDockGroups
@testable import DockGroupsCore

/// Time Limit ▸, the Custom… field, the limit notice's texts and when it can be shown
/// (session-clock.md §3.2–§3.4, §5.2).
@Suite("Session clock: time limit menu and notice")
@MainActor
struct SessionLimitMenuTests {
    private let token = UUID()

    private func items(hasLimit: Bool, minutes: Int?, line: String? = nil) -> [NSMenuItem] {
        StatusBarController.timeLimitItems(
            for: .init(token: token, hasLimit: hasLimit, minutes: minutes, line: line),
            target: nil, choose: nil, custom: nil
        )
    }

    private func checked(_ items: [NSMenuItem]) -> [Int?] {
        (items.first?.submenu?.items ?? []).filter { $0.state == .on }.compactMap { item in
            (item.representedObject as? TimeLimitChoice).map(\.minutes)
        }
    }

    @Test func choicesAreNoneThePresetsAndCustom() throws {
        let menu = try #require(items(hasLimit: false, minutes: nil).first?.submenu)
        let choices = menu.items.compactMap { $0.representedObject as? TimeLimitChoice }
        #expect(choices.map(\.minutes) == [nil, 25, 50, 90, nil])
        #expect(choices.allSatisfy { $0.token == token })
        #expect(menu.items.last?.title == L10n.SessionClock.MenuBar.custom)
    }

    @Test func theChosenLimitIsChecked() {
        #expect(checked(items(hasLimit: false, minutes: nil)) == [nil])
        #expect(checked(items(hasLimit: true, minutes: 50)) == [50])
        // A custom limit, and one moved off a whole minute by 5 More Minutes: Custom… is checked.
        let custom = items(hasLimit: true, minutes: 40)
        #expect(custom.first?.submenu?.items.last?.state == .on)
        #expect(custom.first?.submenu?.items.first?.state == .off)
        let extended = items(hasLimit: true, minutes: nil)
        #expect(extended.first?.submenu?.items.last?.state == .on)
        #expect(extended.first?.submenu?.items.first?.state == .off)
    }

    @Test func theLineIsDisabledAndOnlyWithALimit() {
        #expect(items(hasLimit: false, minutes: nil).count == 1)
        let withLine = items(hasLimit: true, minutes: 25, line: "12m left")
        #expect(withLine.count == 2)
        #expect(withLine[1].title == "12m left")
        #expect(!withLine[1].isEnabled)
    }

    @Test func customMinutesAreRefusedOutsideTheRange() {
        #expect(SessionLimitCustomPrompt.minutes(from: "4") == nil)
        #expect(SessionLimitCustomPrompt.minutes(from: "481") == nil)
        #expect(SessionLimitCustomPrompt.minutes(from: "abc") == nil)
        #expect(SessionLimitCustomPrompt.minutes(from: "12.5") == nil)
        #expect(SessionLimitCustomPrompt.minutes(from: "5") == 5)
        #expect(SessionLimitCustomPrompt.minutes(from: " 480 ") == 480)
    }

    @Test func noticeSaysNothingHappensUnlessFinishIsChosen() {
        let model = SessionLimitNoticeModel()
        model.configure(for: SessionLimitNotice(token: token, groupID: UUID(), groupName: "Writing", timeUpAt: Date(), lateReason: nil))
        #expect(model.title == "Finish “Writing”?")
        #expect(model.detail.contains("Nothing is finished or quit unless you choose Finish"))
        model.configure(for: SessionLimitNotice(token: token, groupID: UUID(), groupName: "Writing", timeUpAt: Date(), lateReason: .screenLocked))
        #expect(model.detail.contains("while the screen was locked"))
    }

    @Test func menuLineNamesWhyTheNoticeWaitedOrWasMissed() {
        var timeUp = SessionTimeUp(at: Date())
        #expect(L10n.SessionClock.MenuBar.timeUp("10:50", timeUp) == "Time was up at 10:50")
        timeUp.deferral = .screenLocked
        #expect(L10n.SessionClock.MenuBar.timeUp("10:50", timeUp) == "Time was up at 10:50 (screen locked)")
        timeUp.wasMissed = true
        #expect(L10n.SessionClock.MenuBar.timeUp("10:50", timeUp) == "Time was up at 10:50 (no answer)")
        timeUp.couldNotShow = true
        #expect(L10n.SessionClock.MenuBar.timeUp("10:50", timeUp) == "Time was up at 10:50 (the notice couldn't be shown)")
    }

    @Test func availabilityReadsLockDisplaysAndConsole() {
        let console = kCGSessionOnConsoleKey as String
        #expect(SessionNoticeAvailability.deferral(fromSession: nil, displaysAsleep: true) == nil, "unknown: shown")
        #expect(SessionNoticeAvailability.deferral(fromSession: [console: true], displaysAsleep: false) == nil)
        #expect(SessionNoticeAvailability.deferral(fromSession: [console: false], displaysAsleep: false) == .sessionInactive)
        #expect(SessionNoticeAvailability.deferral(fromSession: [console: true, "CGSSessionScreenIsLocked": true], displaysAsleep: false) == .screenLocked)
        #expect(SessionNoticeAvailability.deferral(fromSession: [console: true, "CGSSessionScreenIsLocked": false], displaysAsleep: true) == .displaysAsleep)
    }
}
