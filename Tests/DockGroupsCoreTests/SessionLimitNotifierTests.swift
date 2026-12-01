import Combine
import Foundation
import Testing
@testable import DockGroupsCore

/// A fake awake clock with a wall clock that moves with it.
@MainActor
private final class LimitClock {
    let base = SuspendingClock().now
    var offset: Duration = .zero
    var wall = Date(timeIntervalSince1970: 1_800_000_000)
    var now: SuspendingClock.Instant { base.advanced(by: offset) }

    func advance(_ duration: Duration) {
        offset += duration
        wall = wall.addingTimeInterval(TimeInterval(duration.components.seconds))
    }
}

/// Records the waits; `fireLast` runs the newest pending one as if its time came.
@MainActor
private final class LimitScheduler: SessionClockScheduling {
    final class Wait {
        let delay: Duration
        let action: @MainActor () -> Void
        var isCancelled = false

        init(delay: Duration, action: @escaping @MainActor () -> Void) {
            self.delay = delay
            self.action = action
        }
    }

    private(set) var waits: [Wait] = []
    var pending: [Wait] { waits.filter { !$0.isCancelled } }

    func schedule(after delay: Duration, tolerance: Duration, _ action: @escaping @MainActor () -> Void) -> AnyCancellable {
        let wait = Wait(delay: delay, action: action)
        waits.append(wait)
        return AnyCancellable { wait.isCancelled = true }
    }

    func fireLast() {
        guard let wait = pending.last else {
            Issue.record("no pending wait")
            return
        }
        wait.isCancelled = true
        wait.action()
    }
}

/// Shows nothing; holds each notice until the test answers it.
@MainActor
private final class FakeLimitPresenter: SessionLimitNoticePresenting {
    private(set) var shown: [SessionLimitNotice] = []
    private(set) var dismissCount = 0
    private var waiting: CheckedContinuation<SessionLimitAnswer, Never>?

    var isShowing: Bool { waiting != nil }

    func present(_ notice: SessionLimitNotice) async -> SessionLimitAnswer {
        shown.append(notice)
        return await withCheckedContinuation { waiting = $0 }
    }

    func answer(_ answer: SessionLimitAnswer) {
        let continuation = waiting
        waiting = nil
        continuation?.resume(returning: answer)
    }

    func dismiss() {
        dismissCount += 1
        answer(.dismissed)
    }
}

@MainActor
private final class LimitRig {
    let time = LimitClock()
    let scheduler = LimitScheduler()
    let presenter = FakeLimitPresenter()
    let session = ContextSession()
    let clock: SessionClock
    let driver: SessionClockDriver
    let notifier: SessionLimitNotifier
    private let recorded = Recorded()
    var blocker: SessionNoticeDeferral? {
        get { recorded.blocker }
        set { recorded.blocker = newValue }
    }
    var finished: [DockGroup.ID] { recorded.finished }
    let writing = DockGroup(name: "Writing", emoji: "🖋")
    let mail = DockGroup(name: "Mail", emoji: "📬")

    @MainActor
    final class Recorded {
        var blocker: SessionNoticeDeferral?
        var finished: [DockGroup.ID] = []
    }

    init(withPresenter: Bool = true) {
        let time = time
        let recorded = recorded
        clock = SessionClock(persistence: nil, isRecordingEnabled: { false }, awakeNow: { time.now }, wallNow: { time.wall })
        let groups = [writing, mail]
        driver = SessionClockDriver(
            clock: clock,
            session: session,
            showsTime: { false },
            emoji: { id in groups.first { $0.id == id }?.emoji },
            scheduler: scheduler
        )
        let notifier = SessionLimitNotifier(
            clock: clock,
            scheduler: scheduler,
            availability: { recorded.blocker },
            wallNow: { time.wall },
            groupName: { id in groups.first { $0.id == id }?.name },
            finish: { id in recorded.finished.append(id) }
        )
        self.notifier = notifier
        if withPresenter {
            notifier.presenter = presenter
        }
        driver.limits = notifier
    }

    var token: UUID { clock.session!.token }

    func start(_ group: DockGroup) {
        session.didStart(group.id, at: time.wall, by: .userAction)
        driver.sessionChanged()
    }

    func finish(_ group: DockGroup) {
        session.didFinish(group.id, showing: nil)
        driver.sessionChanged()
    }

    @discardableResult
    func setLimit(_ minutes: Int?, by trigger: TransitionTrigger = .userAction) -> Bool {
        notifier.setLimit(minutes: minutes, token: token, by: trigger)
    }

    /// Lets the clock reach the limit and its wait fire.
    func reachLimit() {
        guard let remaining = clock.remaining() else {
            Issue.record("no limit")
            return
        }
        if remaining > .zero { time.advance(remaining) }
        scheduler.fireLast()
    }

    func answer(_ answer: SessionLimitAnswer) async {
        presenter.answer(answer)
        await settle { !self.notifier.isPresenting }
    }
}

// MARK: - Setting a limit

@Suite("Session clock: time limit")
@MainActor
struct SessionLimitTests {
    @Test func onlyTheUsersClickSetsALimit() {
        for trigger in TransitionTrigger.allCases where trigger != .userAction {
            let rig = LimitRig()
            rig.start(rig.writing)
            #expect(!rig.setLimit(25, by: trigger), "\(trigger) must not set a time limit")
            #expect(rig.clock.session?.limit == nil)
            #expect(rig.scheduler.pending.isEmpty)
        }
        let rig = LimitRig()
        rig.start(rig.writing)
        #expect(rig.setLimit(25))
        #expect(rig.clock.session?.limit == .seconds(25 * 60))
        #expect(rig.scheduler.pending.map(\.delay) == [.seconds(25 * 60)])
    }

    @Test func customRangeIsRefusedOutsideNeverClamped() {
        let rig = LimitRig()
        rig.start(rig.writing)
        #expect(!rig.setLimit(4))
        #expect(!rig.setLimit(481))
        #expect(!rig.setLimit(0))
        #expect(rig.clock.session?.limit == nil)
        #expect(rig.setLimit(5))
        #expect(rig.clock.session?.limit == .seconds(5 * 60))
        #expect(rig.setLimit(480))
        #expect(rig.clock.session?.limit == .seconds(480 * 60))
        #expect(rig.setLimit(nil))
        #expect(rig.clock.session?.limit == nil)
        #expect(rig.scheduler.pending.isEmpty)
        #expect(SessionTimeLimit.presetMinutes == [25, 50, 90])
        #expect(SessionTimeLimit.presetMinutes.allSatisfy { SessionTimeLimit.isValid(minutes: $0) })
    }

    @Test func noSessionOrAStaleTokenSetsNothing() {
        let rig = LimitRig()
        #expect(!rig.notifier.setLimit(minutes: 25, token: UUID(), by: .userAction))
        rig.start(rig.writing)
        let old = rig.token
        rig.time.advance(.seconds(10))
        rig.start(rig.mail)
        #expect(!rig.notifier.setLimit(minutes: 25, token: old, by: .userAction))
        #expect(rig.clock.session?.limit == nil)
    }

    @Test func limitCountsFromTheSessionsStart() {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.time.advance(.seconds(10 * 60))
        rig.setLimit(50)
        #expect(rig.scheduler.pending.last?.delay == .seconds(40 * 60))
    }

    @Test func aLimitAlreadyPassedIsDueAtOnce() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.time.advance(.seconds(40 * 60))
        rig.setLimit(25)
        #expect(rig.scheduler.pending.last?.delay == .zero)
        rig.scheduler.fireLast()
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.count == 1)
        // "Time was up" is when the limit was reached, 15 minutes ago.
        #expect(rig.presenter.shown.first?.timeUpAt == rig.time.wall.addingTimeInterval(-15 * 60))
    }

    @Test func finishClearsTheLimitAndItsWait() {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.finish(rig.writing)
        #expect(rig.clock.session == nil)
        #expect(!rig.notifier.isWaiting)
        #expect(rig.scheduler.pending.isEmpty)
    }

    @Test func anotherStartBeginsWithoutALimit() {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(50)
        rig.time.advance(.seconds(60))
        rig.start(rig.mail)
        #expect(rig.clock.session?.groupID == rig.mail.id)
        #expect(rig.clock.session?.limit == nil)
        #expect(!rig.notifier.isWaiting)
    }

    @Test func aLimitIsNotCarriedToAnAutomationStart() {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.time.advance(.seconds(60))
        rig.session.didStart(rig.mail.id, at: rig.time.wall, by: .focus)
        rig.driver.sessionChanged()
        #expect(rig.clock.session?.limit == nil)
        #expect(!rig.setLimit(25, by: .focus))
    }

    @Test func remainingIsShownInWholeMinutesRoundedUp() {
        let english = Locale(identifier: "en_US")
        #expect(SessionTimeLimit.remainingText(.seconds(38 * 60), locale: english) == "38m")
        #expect(SessionTimeLimit.remainingText(.seconds(37 * 60 + 1), locale: english) == "38m")
        #expect(SessionTimeLimit.remainingText(.seconds(65 * 60), locale: english) == "1h 5m")
        #expect(SessionTimeLimit.remainingText(.seconds(-5), locale: english) == "0m")
        #expect(SessionTimeLimit.minutesText(25, locale: english) == "25 minutes")
        #expect(SessionTimeLimit.minutesText(90, locale: english) == "90 minutes")
    }
}

// MARK: - The notice

@Suite("Session clock: limit notice")
@MainActor
struct SessionLimitNoticeTests {
    @Test func oneNoticeExactlyAtTheLimit() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.time.advance(.seconds(25 * 60))
        rig.scheduler.fireLast()
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.count == 1)
        let notice = rig.presenter.shown[0]
        #expect(notice.groupName == "Writing")
        #expect(notice.groupID == rig.writing.id)
        #expect(notice.lateReason == nil)
        #expect(notice.timeUpAt == rig.time.wall)
        #expect(rig.clock.session?.noticeState == .shown)
        #expect(rig.clock.session?.timeUp?.at == rig.time.wall)
        #expect(rig.scheduler.pending.isEmpty, "nothing more waits for the same limit end")
        #expect(rig.finished.isEmpty)
        #expect(SessionLimitNotice.answerTimeout == .seconds(120))
    }

    @Test func aWaitThatFiresEarlyWaitsAgain() {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.time.advance(.seconds(24 * 60))
        rig.scheduler.fireLast()
        #expect(rig.presenter.shown.isEmpty)
        #expect(rig.scheduler.pending.last?.delay == .seconds(60))
    }

    @Test func moreTimeSetsANewEndAndAnotherNoticeEveryTime() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        for round in 1...4 {
            rig.reachLimit()
            await settle { rig.presenter.isShowing }
            #expect(rig.presenter.shown.count == round)
            // Answered a minute later: the new end is 5 minutes from the click.
            rig.time.advance(.seconds(60))
            await rig.answer(.moreTime)
            #expect(rig.clock.session?.noticeState == SessionNoticeState.none)
            #expect(rig.clock.session?.timeUp == nil)
            #expect(rig.clock.remaining() == SessionTimeLimit.moreTime)
            #expect(rig.scheduler.pending.last?.delay == SessionTimeLimit.moreTime)
        }
        #expect(rig.finished.isEmpty, "5 More Minutes never finishes")
    }

    @Test func ignoreRemovesTheLimitAndDoesNothingElse() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        await settle { rig.presenter.isShowing }
        await rig.answer(.ignore)
        #expect(rig.clock.session?.limit == nil)
        #expect(rig.clock.session?.noticeState == .answered)
        #expect(rig.clock.session?.timeUp?.wasMissed == false)
        #expect(rig.clock.session?.timeUp != nil, "the menu keeps “Time was up”")
        #expect(rig.scheduler.pending.isEmpty)
        #expect(rig.finished.isEmpty)
        #expect(rig.session.current == rig.writing.id)
    }

    @Test func noAnswerCountsAsMissedAndDoesNothing() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        await settle { rig.presenter.isShowing }
        await rig.answer(.timedOut)
        #expect(rig.clock.session?.timeUp?.wasMissed == true)
        #expect(rig.clock.session?.limit == nil)
        #expect(rig.clock.session?.noticeState == .answered)
        #expect(rig.scheduler.pending.isEmpty)
        #expect(rig.finished.isEmpty, "a notice closing by itself never finishes")
        #expect(rig.session.current == rig.writing.id)
    }

    @Test func finishRunsTheUsersFinishOnce() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        await settle { rig.presenter.isShowing }
        await rig.answer(.finish)
        #expect(rig.finished == [rig.writing.id])
        #expect(rig.clock.session?.noticeState == .answered)
    }

    @Test func noAnswerButFinishEverFinishes() async {
        for answer in [SessionLimitAnswer.moreTime, .ignore, .timedOut, .dismissed] {
            let rig = LimitRig()
            rig.start(rig.writing)
            rig.setLimit(25)
            rig.reachLimit()
            await settle { rig.presenter.isShowing }
            await rig.answer(answer)
            #expect(rig.finished.isEmpty, "\(answer) must not finish")
            #expect(rig.session.current == rig.writing.id)
            #expect(rig.clock.session != nil)
        }
    }

    @Test func aSessionThatEndedClosesItsNoticeAndAClickDoesNothing() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        await settle { rig.presenter.isShowing }
        rig.finish(rig.writing)
        #expect(rig.presenter.dismissCount == 1)
        await settle { !rig.presenter.isShowing }
        #expect(rig.finished.isEmpty)
    }

    @Test func aSessionThatEndsBeforeTheNoticeAppearsShowsNone() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        // Same main-actor turn: the notice's task hasn't run yet.
        rig.finish(rig.writing)
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.isEmpty)
        #expect(!rig.notifier.isPresenting)
        #expect(rig.finished.isEmpty)
    }

    @Test func aNewLimitClosesTheOldNotice() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        await settle { rig.presenter.isShowing }
        rig.setLimit(90)
        #expect(rig.presenter.dismissCount == 1)
        #expect(rig.clock.session?.noticeState == SessionNoticeState.none)
        #expect(rig.clock.session?.timeUp == nil)
        #expect(rig.scheduler.pending.last?.delay == .seconds(65 * 60))
        await settle { !rig.presenter.isShowing }
        #expect(rig.finished.isEmpty)
    }

    @Test func withoutAPanelTheMenuSaysSo() {
        let rig = LimitRig(withPresenter: false)
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        #expect(rig.clock.session?.timeUp?.couldNotShow == true)
        #expect(rig.clock.session?.noticeState == .answered)
        #expect(rig.finished.isEmpty)
    }
}

// MARK: - Lock and sleep

@Suite("Session clock: limit notice while locked or asleep")
@MainActor
struct SessionLimitDeferralTests {
    @Test func lockedAtTheLimitShowsOneLateNoticeAfterUnlock() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.blocker = .screenLocked
        rig.reachLimit()
        let timeUp = rig.time.wall
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.isEmpty, "no notice while the screen is locked")
        #expect(rig.clock.session?.noticeState == .deferred(.screenLocked))
        #expect(rig.clock.session?.timeUp?.deferral == .screenLocked)

        // Still locked: the display woke, nothing yet.
        rig.notifier.noticeMayShow()
        #expect(rig.presenter.shown.isEmpty)

        rig.time.advance(.seconds(30 * 60))
        rig.blocker = nil
        rig.notifier.noticeMayShow()
        rig.notifier.noticeMayShow()
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.count == 1, "one late notice, not one per event")
        #expect(rig.presenter.shown[0].lateReason == .screenLocked)
        #expect(rig.presenter.shown[0].timeUpAt == timeUp)

        await rig.answer(.ignore)
        rig.notifier.noticeMayShow()
        #expect(rig.presenter.shown.count == 1)
        #expect(rig.finished.isEmpty)
    }

    @Test func aDeferredNoticeIsDroppedWhenTheGroupIsNoLongerCurrent() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.blocker = .displaysAsleep
        rig.reachLimit()
        rig.finish(rig.writing)
        rig.blocker = nil
        rig.notifier.noticeMayShow()
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.isEmpty)
        #expect(rig.finished.isEmpty)
    }

    @Test func goingToSleepAtTheLimitShowsItAfterTheWake() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.driver.systemWillSleep()
        rig.reachLimit()
        #expect(rig.presenter.shown.isEmpty)
        #expect(rig.clock.session?.noticeState == .deferred(.displaysAsleep))
        rig.driver.systemDidWake()
        await settle { rig.presenter.isShowing }
        #expect(rig.presenter.shown.count == 1)
        #expect(rig.presenter.shown[0].lateReason == .displaysAsleep)
    }

    @Test func anotherUsersSessionDefersToo() {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.blocker = .sessionInactive
        rig.reachLimit()
        #expect(rig.clock.session?.noticeState == .deferred(.sessionInactive))
        #expect(rig.presenter.shown.isEmpty)
    }

    @Test func quittingClosesTheNoticeAndFinishesNothing() async {
        let rig = LimitRig()
        rig.start(rig.writing)
        rig.setLimit(25)
        rig.reachLimit()
        await settle { rig.presenter.isShowing }
        rig.driver.stop()
        #expect(rig.presenter.dismissCount == 1)
        #expect(!rig.notifier.isWaiting)
        #expect(rig.finished.isEmpty)
    }
}

// MARK: - One notice at a time

@Suite("Notice slot")
@MainActor
struct NoticeSlotTests {
    @Test func aSecondNoticeWaitsForTheFirst() async {
        let slot = NoticeSlot()
        let trigger = NoticeSlot.Ticket()
        let limit = NoticeSlot.Ticket()
        #expect(await slot.acquire(trigger))
        var granted: Bool?
        let waiter = Task { @MainActor in granted = await slot.acquire(limit) }
        await settle { slot.waitingCount == 1 }
        #expect(slot.holder == trigger)
        #expect(granted == nil)
        slot.release(trigger)
        await waiter.value
        #expect(granted == true)
        #expect(slot.holder == limit)
        slot.release(limit)
        #expect(slot.holder == nil)
    }

    @Test func aWithdrawnNoticeNeverShows() async {
        let slot = NoticeSlot()
        let first = NoticeSlot.Ticket()
        let second = NoticeSlot.Ticket()
        let third = NoticeSlot.Ticket()
        #expect(await slot.acquire(first))
        var results: [String: Bool] = [:]
        let a = Task { @MainActor in results["second"] = await slot.acquire(second) }
        await settle { slot.waitingCount == 1 }
        let b = Task { @MainActor in results["third"] = await slot.acquire(third) }
        await settle { slot.waitingCount == 2 }
        slot.release(second)
        await a.value
        #expect(results["second"] == false)
        slot.release(first)
        await b.value
        #expect(results["third"] == true)
        #expect(slot.holder == third)
    }

    @Test func releasingAnUnknownTicketChangesNothing() async {
        let slot = NoticeSlot()
        let held = NoticeSlot.Ticket()
        #expect(await slot.acquire(held))
        slot.release(NoticeSlot.Ticket())
        #expect(slot.holder == held)
    }
}

// MARK: - No automation surface

@Suite("Session clock: no automation surface")
struct SessionLimitAutomationSurfaceTests {
    @Test func linksCarryNoLimit() throws {
        let plain = try #require(LinkCommand(url: URL(string: "cybokrondockgroups://start/Writing")!))
        for query in ["?minutes=25", "?limit=25", "?timeLimit=25&answer=finish"] {
            let link = LinkCommand(url: URL(string: "cybokrondockgroups://start/Writing\(query)")!)
            #expect(link == nil || link == plain, "a link can't carry a time limit: \(query)")
        }
        for verb in ["limit", "timelimit", "time-limit", "extend", "more", "ignore", "sessiontimes", "notice"] {
            #expect(LinkCommand(url: URL(string: "cybokrondockgroups://\(verb)/Writing")!) == nil, "\(verb)/ isn't a link")
        }
    }

    @Test func theCLIHasNoLimitCommand() {
        #expect(CLICommand(arguments: ["limit", "Writing"]) == nil)
        #expect(CLICommand(arguments: ["start", "Writing", "25"]) == nil)
        #expect(CLICommand(arguments: ["extend", "Writing"]) == nil)
    }

    @Test func triggersHaveNoLimitAction() {
        let actions = TriggerAction.allCases.map(\.rawValue.localizedLowercase)
        #expect(!actions.contains { $0.contains("limit") || $0.contains("minute") || $0.contains("extend") })
    }
}
