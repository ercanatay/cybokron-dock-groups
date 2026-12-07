import Foundation
import Testing
@testable import DockGroupsCore

@Suite("Group lookup")
struct GroupLookupTests {
    @Test(arguments: [
        ("Work", "work"),
        ("  Deep   Work  ", "deep-work"),
        ("Çalışma Alanı", "calisma-alani"),
        ("İŞ ÜÇ", "is-uc"),
        ("Dev & Ops!", "dev-ops"),
        ("Café 2", "cafe-2"),
        ("Straße", "strasse"),
        ("🎮 Games", "games"),
        ("🎮", ""),
    ])
    func slugsAreLowercaseASCIIWithHyphens(name: String, slug: String) {
        #expect(GroupLookup.slug(for: name) == slug)
    }

    @Test func findsGroupsBySlugIdentifierOrExactEmojiName() {
        let work = DockGroup(name: "Work")
        let deep = DockGroup(name: "Çalışma Alanı")
        let games = DockGroup(name: "🎮")
        let groups = [work, deep, games]

        #expect(GroupLookup.group(matching: "work", in: groups)?.id == work.id)
        #expect(GroupLookup.group(matching: "WORK", in: groups)?.id == work.id)
        #expect(GroupLookup.group(matching: "calisma-alani", in: groups)?.id == deep.id)
        #expect(GroupLookup.group(matching: "Çalışma alanı", in: groups)?.id == deep.id)
        #expect(GroupLookup.group(matching: deep.id.uuidString, in: groups)?.id == deep.id)
        #expect(GroupLookup.group(matching: deep.id.uuidString.lowercased(), in: groups)?.id == deep.id)
        #expect(GroupLookup.group(matching: "🎮", in: groups)?.id == games.id)
        #expect(GroupLookup.group(matching: "play", in: groups) == nil)
        #expect(GroupLookup.group(matching: "  ", in: groups) == nil)
    }

    /// Two groups answering to one name: neither is chosen — no "first one wins".
    @Test func noGroupIsChosenWhenSlugsCollide() {
        let first = DockGroup(name: "Dev Ops")
        let second = DockGroup(name: "dev-ops")
        let other = DockGroup(name: "Work")
        let groups = [first, other, second]
        #expect(GroupLookup.resolve("dev-ops", in: groups) == .ambiguous(name: "dev-ops", matches: [first.id, second.id]))
        #expect(GroupLookup.group(matching: "dev-ops", in: groups) == nil)
        #expect(GroupLookup.group(matching: "Dev Ops", in: groups) == nil)
        // Their identifiers still tell them apart, and other names aren't affected.
        #expect(GroupLookup.resolve(second.id.uuidString, in: groups) == .found(second))
        #expect(GroupLookup.resolve("work", in: groups) == .found(other))
        // Exact names without letters or digits collide the same way.
        let games = DockGroup(name: "🎮")
        let more = DockGroup(name: "🎮")
        #expect(GroupLookup.resolve("🎮", in: [games, more]) == .ambiguous(name: "🎮", matches: [games.id, more.id]))
    }

    /// An identifier no group has finds nothing: it isn't tried as a name, even when a group's
    /// slug would be the identifier's.
    @Test func anUnknownIdentifierNeverFallsBackToAName() {
        let id = UUID()
        let lookalike = DockGroup(name: id.uuidString)
        #expect(GroupLookup.slug(for: lookalike.name) == GroupLookup.slug(for: id.uuidString))
        #expect(GroupLookup.resolve(id.uuidString, in: [lookalike]) == .notFound)
        #expect(GroupLookup.resolve(id.uuidString.lowercased(), in: [lookalike]) == .notFound)
        #expect(GroupLookup.resolve(lookalike.id.uuidString, in: [lookalike]) == .found(lookalike))
    }

    @Test func problemsSayWhyTheLinkOpenedNothing() {
        let work = DockGroup(name: "Work")
        #expect(GroupLookup.resolve("work", in: [work]).problemMessage == nil)
        #expect(GroupLookup.resolve("play", in: [work]).problemMessage
            == "The group this link opens doesn't exist anymore. It may have been deleted or archived, or renamed if the link names it by name.")
        #expect(GroupLookup.resolve(UUID().uuidString, in: [work]).problemMessage == GroupResolution.notFound.problemMessage)
        #expect(GroupLookup.resolve("WORK", in: [work, DockGroup(name: "work")]).problemMessage
            == "More than one group is named “WORK”, so the link didn't open any of them. Copy the group's link again from Settings → Shortcuts & Siri.")
    }

    @Test func searchIgnoresCaseAccentsAndPunctuation() {
        let work = DockGroup(name: "Work")
        let deep = DockGroup(name: "Deep Work")
        let cafe = DockGroup(name: "Café")
        let groups = [work, deep, cafe]

        #expect(GroupLookup.search("work", in: groups).map(\.id) == [work.id, deep.id])
        #expect(GroupLookup.search("cafe", in: groups).map(\.id) == [cafe.id])
        #expect(GroupLookup.search("deep-work", in: groups).map(\.id) == [deep.id])
        #expect(GroupLookup.search("", in: groups).count == 3)
        #expect(GroupLookup.search("music", in: groups).isEmpty)
    }
}

@Suite("URL commands")
struct URLCommandTests {
    private func command(_ string: String) -> URLCommand? {
        URL(string: string).flatMap(URLCommand.init(url:))
    }

    @Test func parsesGroupCommands() {
        #expect(command("cybokrondockgroups://open/work") == .showGroup("work"))
        #expect(command("cybokrondockgroups://show/Deep%20Work") == .showGroup("Deep Work"))
        #expect(command("CybokronDockGroups://OPEN/Work/") == .showGroup("Work"))
        #expect(command("cybokrondockgroups:open/work") == .showGroup("work"))
        #expect(command("cybokrondockgroups://open/Dev%2FOps") == .showGroup("Dev/Ops"))
        #expect(command("cybokrondockgroups://open/%C3%87al%C4%B1%C5%9Fma") == .showGroup("Çalışma"))
        #expect(command("cybokrondockgroups://launch/work") == .launchGroup("work"))
        #expect(command("cybokrondockgroups://quit/work") == .quitGroup("work", .graceful))
        #expect(command("cybokrondockgroups://quit/work?mode=force") == .quitGroup("work", .force))
        #expect(command("cybokrondockgroups://hide/work") == .hideGroup("work"))
        #expect(command("cybokrondockgroups://HIDE/Deep%20Work") == .hideGroup("Deep Work"))
        #expect(command("cybokrondockgroups://shortcut/3") == .showShortcut(3))
    }

    @Test func groupIdentifierInAURLFindsTheGroup() throws {
        let work = DockGroup(name: "Work")
        let play = DockGroup(name: "Play")
        let parsed = try #require(command("cybokrondockgroups://open/\(play.id.uuidString)"))
        guard case .showGroup(let token) = parsed else {
            Issue.record("Expected showGroup, got \(parsed)")
            return
        }
        #expect(GroupLookup.group(matching: token, in: [work, play])?.id == play.id)
        #expect(command("cybokrondockgroups://launch/\(work.id.uuidString.lowercased())") == .launchGroup(work.id.uuidString.lowercased()))
    }

    /// The links the app writes: `<uuid>/<slug>`. The command carries the identifier alone, so
    /// the slug — the name when the link was copied — never decides which group it opens.
    @Test func parsesIdentifierLinksAndIgnoresTheirSlug() {
        let id = UUID()
        let upper = id.uuidString
        let lower = upper.lowercased()
        #expect(command("cybokrondockgroups://open/\(upper)/work") == .showGroup(upper))
        #expect(command("cybokrondockgroups://show/\(upper)/anything-at-all") == .showGroup(upper))
        #expect(command("cybokrondockgroups://launch/\(lower)/work") == .launchGroup(lower))
        #expect(command("cybokrondockgroups://hide/\(upper)/work/") == .hideGroup(upper))
        #expect(command("cybokrondockgroups://quit/\(upper)/work") == .quitGroup(upper, .graceful))
        #expect(command("cybokrondockgroups://quit/\(upper)/work?mode=force") == .quitGroup(upper, .force))
        #expect(command("cybokrondockgroups://quit/\(upper)?mode=FORCE") == .quitGroup(upper, .force))
        #expect(command("cybokrondockgroups:open/\(upper)/work") == .showGroup(upper))
        #expect(command("cybokrondockgroups://settings/group/\(upper)/work") == .showGroupSettings(upper))
        #expect(command("cybokrondockgroups://capture/\(upper)/work") == .captureOpenApps(upper))
        #expect(LinkCommand(url: URL(string: "cybokrondockgroups://start/\(upper)/work")!) == .switching(.start(upper)))
        #expect(LinkCommand(url: URL(string: "cybokrondockgroups://switch/\(upper)/work")!) == .switching(.start(upper)))
        #expect(LinkCommand(url: URL(string: "cybokrondockgroups://finish/\(upper)/work")!) == .switching(.finish(upper)))
        // With or without the slug, it's the same request for the cooldown.
        #expect(command("cybokrondockgroups://open/\(upper)/work")?.throttleKey == command("cybokrondockgroups://open/\(upper)")?.throttleKey)
        #expect(command("cybokrondockgroups://open/\(upper)/work")?.throttleKey == command("cybokrondockgroups://open/\(upper)/play")?.throttleKey)
        // A name whose first part merely looks like something else is still a name.
        #expect(command("cybokrondockgroups://open/Dev/Ops") == .showGroup("Dev/Ops"))
    }

    /// Links are written in the identifier form and read back to the same group; older links,
    /// by name or identifier alone, are still read as they were. `?mode=force` is kept.
    @Test func linksRoundTripAndOlderLinksStillParse() throws {
        let deep = DockGroup(name: "Deep Work")
        let games = DockGroup(name: "🎮")
        let groups = [deep, games]
        for group in groups {
            let invocations = GroupInvocations.links(for: group) + GroupInvocations.switchingLinks(for: group) + [GroupInvocations.captureLink(for: group)]
            for invocation in invocations {
                let url = try #require(URL(string: invocation.text))
                let link = try #require(LinkCommand(url: url), "\(invocation.text)")
                let token: String
                switch link {
                case .command(.showGroup(let t)), .command(.launchGroup(let t)), .command(.hideGroup(let t)),
                     .command(.quitGroup(let t, _)), .command(.captureOpenApps(let t)):
                    token = t
                case .switching(let switching):
                    token = switching.group
                default:
                    Issue.record("unexpected \(link)")
                    continue
                }
                #expect(token == group.id.uuidString, "\(invocation.text)")
                #expect(GroupLookup.resolve(token, in: groups) == .found(group))
            }
        }
        let quit = try #require(GroupInvocations.links(for: deep).last?.text)
        #expect(command(quit + "?mode=force") == .quitGroup(deep.id.uuidString, .force))

        // Older links.
        #expect(command("cybokrondockgroups://open/deep-work") == .showGroup("deep-work"))
        #expect(command("cybokrondockgroups://quit/Deep%20Work?mode=force") == .quitGroup("Deep Work", .force))
        #expect(command("cybokrondockgroups://open/\(games.id.uuidString)") == .showGroup(games.id.uuidString))
        #expect(GroupLookup.resolve("deep-work", in: groups) == .found(deep))
        #expect(GroupLookup.resolve(games.id.uuidString, in: groups) == .found(games))
    }

    @Test func parsesAppCommands() {
        #expect(command("cybokrondockgroups://close") == .closePopup)
        #expect(command("cybokrondockgroups://settings") == .openSettings)
        #expect(command("cybokrondockgroups://groups") == .manageGroups)
    }

    @Test func parsesGroupSettingsCommands() {
        #expect(command("cybokrondockgroups://settings/group/work") == .showGroupSettings("work"))
        #expect(command("cybokrondockgroups://settings/group/Deep%20Work") == .showGroupSettings("Deep Work"))
        #expect(command("CybokronDockGroups://SETTINGS/Group/Work/") == .showGroupSettings("Work"))
        #expect(command("cybokrondockgroups:settings/group/work") == .showGroupSettings("work"))
        #expect(command("cybokrondockgroups://settings/group/Dev%2FOps") == .showGroupSettings("Dev/Ops"))
        #expect(command("cybokrondockgroups://settings/group/Dev/Ops") == .showGroupSettings("Dev/Ops"))
        // Not a quit: no question, and not limited like opening or hiding a group's apps.
        #expect(URLCommand.showGroupSettings("work").groupActionKey == nil)
    }

    /// The link a standalone group's own app opens for Group Settings (its popup's gear and its
    /// Dock menu) names the group by identifier, which finds it whatever its name.
    @Test func theGroupSettingsLinkFindsItsGroup() throws {
        let work = DockGroup(name: "Work")
        let play = DockGroup(name: "🎮")
        let url = URLCommand.groupSettingsURL(for: play.id)
        #expect(url.absoluteString == "cybokrondockgroups://settings/group/\(play.id.uuidString)")
        let parsed = try #require(URLCommand(url: url))
        #expect(parsed == .showGroupSettings(play.id.uuidString))
        guard case .showGroupSettings(let token) = parsed else { return }
        #expect(GroupSettingsDestination(request: token, current: work.id, in: [work, play]) == .group(play.id))
    }

    /// The gear and every "Group Settings…" menu item run the same action: in the popup the
    /// popup's `showGroupSettings`, in a standalone group's app (popup and Dock menu) the link above.
    @Test func groupSettingsMenuItemsRunTheGearsAction() throws {
        func source(_ components: String...) throws -> String {
            try String(contentsOf: components.reduce(LocalizationTests.root.appending(path: "Sources")) { $0.appending(path: $1) }, encoding: .utf8)
        }
        let popup = try source("CybokronDockGroups", "Popup", "PopupContentView.swift")
        #expect(popup.components(separatedBy: "Button(L10n.GroupSettings.menuItem, action: showGroupSettings)").count - 1 == 3,
                "the header's and the grid's context menus, and the minimal popup's menu")
        #expect(popup.contains("GroupSettingsButton(palette: palette, groupName: content.group.name, action: showGroupSettings)"))
        let agent = try source("CybokronDockGroups", "Agent", "AgentAppDelegate.swift")
        #expect(agent.contains("showGroupSettings: { [weak self] _ in self?.openGroupSettings() }"))
        #expect(agent.contains("#selector(groupSettingsFromDockMenu(_:))"))
        #expect(agent.contains("NSWorkspace.shared.open(URLCommand.groupSettingsURL(for: groupID))"))
        let app = try source("CybokronDockGroups", "App", "AppDelegate.swift")
        #expect(app.contains("case .showGroupSettings(let name):"))
        #expect(app.contains("mainWindowController.showSettings(ofGroup: group.id.uuidString)"))
    }

    @Test(arguments: [
        "https://open/work",
        "dockgroups://showPanel",
        "cybokrondockgroups://",
        "cybokrondockgroups://open",
        "cybokrondockgroups://open/",
        "cybokrondockgroups://launch",
        "cybokrondockgroups://hide",
        "cybokrondockgroups://hide/",
        "cybokrondockgroups://shortcut/0",
        "cybokrondockgroups://shortcut/10",
        "cybokrondockgroups://shortcut/two",
        "cybokrondockgroups://close/work",
        "cybokrondockgroups://delete/work",
        "cybokrondockgroups://settings/work",
        "cybokrondockgroups://settings/group",
        "cybokrondockgroups://settings/group/",
        "cybokrondockgroups://settings/groups/work",
    ])
    func rejectsOtherSchemesAndMalformedCommands(url: String) {
        #expect(command(url) == nil)
    }

    @Test func spellingsOfTheSameGroupShareACooldownKey() {
        #expect(URLCommand.showGroup("Work").throttleKey == URLCommand.showGroup("work").throttleKey)
        #expect(URLCommand.showGroup("Deep Work").throttleKey == URLCommand.showGroup("deep-work").throttleKey)
        #expect(URLCommand.showGroup("work").throttleKey != URLCommand.launchGroup("work").throttleKey)
        #expect(URLCommand.quitGroup("work", .graceful).throttleKey != URLCommand.quitGroup("work", .force).throttleKey)
        #expect(URLCommand.hideGroup("Deep Work").throttleKey == URLCommand.hideGroup("deep-work").throttleKey)
        #expect(URLCommand.hideGroup("work").throttleKey != URLCommand.quitGroup("work", .graceful).throttleKey)
        #expect(URLCommand.showGroupSettings("Deep Work").throttleKey == URLCommand.showGroupSettings("deep-work").throttleKey)
        #expect(URLCommand.showGroupSettings("work").throttleKey != URLCommand.showGroup("work").throttleKey)
        #expect(URLCommand.showGroupSettings("work").throttleKey != URLCommand.openSettings.throttleKey)
    }
}

/// `GroupSettingsDestination`: the group window opens on the requested group's settings, or as it
/// was when no group matches.
@Suite("Group settings destination")
struct GroupSettingsDestinationTests {
    private let work = DockGroup(name: "Work")
    private let deep = DockGroup(name: "Çalışma Alanı")
    private let games = DockGroup(name: "🎮")
    private var groups: [DockGroup] { [work, deep, games] }

    @Test func findsTheGroupByIdentifierOrName() {
        #expect(GroupSettingsDestination(request: deep.id.uuidString, current: work.id, in: groups) == .group(deep.id))
        #expect(GroupSettingsDestination(request: deep.id.uuidString.lowercased(), current: nil, in: groups) == .group(deep.id))
        #expect(GroupSettingsDestination(request: "calisma-alani", current: work.id, in: groups) == .group(deep.id))
        #expect(GroupSettingsDestination(request: "🎮", current: work.id, in: groups) == .group(games.id))
        #expect(GroupSettingsDestination(request: "work", current: games.id, in: groups).selection == work.id)
    }

    @Test func anUnknownGroupKeepsTheGroupShown() {
        let destination = GroupSettingsDestination(request: UUID().uuidString, current: deep.id, in: groups)
        #expect(destination == .unmatched(keeping: deep.id))
        #expect(destination.selection == deep.id)
        #expect(GroupSettingsDestination(request: "music", current: games.id, in: groups) == .unmatched(keeping: games.id))
        #expect(GroupSettingsDestination(request: "  ", current: games.id, in: groups) == .unmatched(keeping: games.id))
    }

    @Test func anUnknownGroupWithoutAShownGroupFallsBackToTheFirst() {
        // Nothing shown yet, or the shown group was deleted meanwhile.
        #expect(GroupSettingsDestination(request: "music", current: nil, in: groups) == .unmatched(keeping: work.id))
        #expect(GroupSettingsDestination(request: "music", current: UUID(), in: groups) == .unmatched(keeping: work.id))
        #expect(GroupSettingsDestination(request: "music", current: nil, in: []) == .unmatched(keeping: nil))
        #expect(GroupSettingsDestination(request: "music", current: nil, in: []).selection == nil)
    }
}

@Suite("Command cooldown")
struct CommandThrottleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// Feeds `requests` (key, seconds after `start`) to `throttle` and returns which were accepted.
    private func accepted(_ requests: [(String, TimeInterval)], by throttle: CommandThrottle = CommandThrottle()) -> [Bool] {
        var throttle = throttle
        return requests.map { key, offset in throttle.accept(key, at: start.addingTimeInterval(offset)) }
    }

    @Test func swallowsRepeatsWithinFiveSeconds() {
        #expect(CommandThrottle().interval == 5)
        let results = accepted([("show/work", 0), ("show/work", 0.2), ("show/work", 4.9), ("show/work", 5)])
        #expect(results == [true, false, false, true])
    }

    @Test func swallowedRepeatsDoNotExtendTheCooldown() {
        let results = accepted([("show/work", 0), ("show/work", 3), ("show/work", 5.5)], by: CommandThrottle(interval: 5))
        #expect(results == [true, false, true])
    }

    @Test func differentRequestsHaveTheirOwnCooldown() {
        let results = accepted([("show/work", 0), ("show/play", 1), ("close", 1), ("show/play", 2)])
        #expect(results == [true, true, true, false])
    }

    @Test func clockGoingBackwardsEndsTheCooldown() {
        #expect(accepted([("show/work", 0), ("show/work", -60)]) == [true, true])
    }

    @Test func wouldAcceptStartsNoCooldown() {
        var throttle = CommandThrottle(interval: 5)
        let now = start
        #expect(throttle.wouldAccept("show/work", at: now))
        #expect(throttle.wouldAccept("show/work", at: now), "asking twice changes nothing")
        let accepted = throttle.accept("show/work", at: now)
        #expect(accepted)
        #expect(!throttle.wouldAccept("show/work", at: now.addingTimeInterval(4.9)))
        #expect(throttle.wouldAccept("show/work", at: now.addingTimeInterval(5)))
    }
}

/// `URLCommandGate`: links that open or hide a group's apps share one cooldown, whichever group
/// they name; other links keep only their own.
@Suite("URL command gate")
struct URLCommandGateTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func decisions(_ requests: [(String, TimeInterval)], gate: URLCommandGate = URLCommandGate()) -> [URLCommandGate.Decision] {
        var gate = gate
        return requests.map { address, offset in
            gate.accept(URLCommand(url: URL(string: address)!)!, at: start.addingTimeInterval(offset))
        }
    }

    @Test func onlyOneGroupIsOpenedOrHiddenPerCooldown() {
        let results = decisions([
            ("cybokrondockgroups://launch/work", 0),
            ("cybokrondockgroups://launch/play", 0.1),
            ("cybokrondockgroups://hide/mail", 0.2),
            ("cybokrondockgroups://launch/news", 4.9),
            ("cybokrondockgroups://launch/play", 5),
            ("cybokrondockgroups://hide/mail", 9.9),
            ("cybokrondockgroups://hide/mail", 10),
        ])
        #expect(results == [.accepted, .groupActionLimited, .groupActionLimited, .groupActionLimited, .accepted, .groupActionLimited, .accepted])
    }

    @Test func aDroppedLinkStartsNoCooldownOfItsOwn() {
        // play was turned away at 1 s; it isn't held back past the end of work's cooldown at 5 s.
        let results = decisions([
            ("cybokrondockgroups://launch/work", 0),
            ("cybokrondockgroups://launch/play", 1),
            ("cybokrondockgroups://launch/play", 5.5),
        ])
        #expect(results == [.accepted, .groupActionLimited, .accepted])
    }

    @Test func repeatsAreStillRepeats() {
        let results = decisions([
            ("cybokrondockgroups://launch/work", 0),
            ("cybokrondockgroups://launch/Work", 1),
            ("cybokrondockgroups://open/work", 1),
            ("cybokrondockgroups://open/work", 2),
        ])
        #expect(results == [.accepted, .repeated, .accepted, .repeated])
    }

    @Test func otherLinksDontCountTowardsTheGroupLimit() {
        let results = decisions([
            ("cybokrondockgroups://open/work", 0),
            ("cybokrondockgroups://settings", 0),
            ("cybokrondockgroups://quit/play", 0),
            ("cybokrondockgroups://launch/work", 0.5),
            ("cybokrondockgroups://quit/mail", 1),
            ("cybokrondockgroups://shortcut/1", 1),
            ("cybokrondockgroups://settings/group/work", 1),
            ("cybokrondockgroups://settings/group/play", 1.5),
        ])
        #expect(results == [.accepted, .accepted, .accepted, .accepted, .accepted, .accepted, .accepted, .accepted])
    }

    @Test func onlyLaunchAndHideShareTheGroupKey() {
        #expect(URLCommand.launchGroup("a").groupActionKey == URLCommand.hideGroup("b").groupActionKey)
        #expect(URLCommand.launchGroup("a").groupActionKey != nil)
        for command in [URLCommand.showGroup("a"), .quitGroup("a", .graceful), .quitGroup("a", .force), .showShortcut(1), .closePopup, .openSettings, .showGroupSettings("a"), .manageGroups] {
            #expect(command.groupActionKey == nil, "\(command)")
        }
    }

    @Test func restartingACooldownSwallowsRepeatsAgain() {
        var gate = URLCommandGate(interval: 5)
        let quit = URLCommand.quitGroup("work", .graceful)
        let first = gate.accept(quit, at: start)
        // The question was answered at 20 s.
        gate.restartCooldown(for: quit, at: start.addingTimeInterval(20))
        let soonAfter = gate.accept(quit, at: start.addingTimeInterval(21))
        let later = gate.accept(quit, at: start.addingTimeInterval(25))
        #expect([first, soonAfter, later] == [.accepted, .repeated, .accepted])
    }

    @Test func theQuitButtonWaitsBeforeItCanBeClicked() {
        #expect(QuitConfirmation.confirmButtonDelay == 0.7)
        #expect(!QuitConfirmation.isConfirmButtonEnabled(after: 0))
        #expect(!QuitConfirmation.isConfirmButtonEnabled(after: 0.69))
        #expect(QuitConfirmation.isConfirmButtonEnabled(after: 0.7))
        // The alert wires the delay in: the button starts disabled and a timer enables it.
        let source = try? String(
            contentsOf: LocalizationTests.root.appending(components: "Sources", "CybokronDockGroups", "Support", "QuitConfirmationAlert.swift"),
            encoding: .utf8
        )
        #expect(source?.contains("quit.isEnabled = false") == true)
        #expect(source?.contains("QuitConfirmation.confirmButtonDelay") == true)
    }
}

@Suite("Report summaries")
struct ReportSummaryTests {
    private static let safari = AppReference(bundleIdentifier: "com.apple.Safari", name: "Safari")
    private static let mail = AppReference(bundleIdentifier: "com.apple.mail", name: "Mail")

    @Test func launchSummaries() {
        #expect(LaunchReport(groupName: "Work", entries: []).summary == "“Work” has no apps yet.")
        #expect(LaunchReport(groupName: "Work", entries: [
            .init(app: Self.safari, outcome: .launched), .init(app: Self.mail, outcome: .activated),
        ]).summary == "Opened all 2 apps in “Work”.")
        #expect(LaunchReport(groupName: "Work", entries: [
            .init(app: Self.safari, outcome: .launched), .init(app: Self.mail, outcome: .notFound),
        ]).summary == "Opened 1 of 2 apps in “Work”. Couldn't open Mail.")
        #expect(LaunchReport(groupName: "Work", entries: [
            .init(app: Self.mail, outcome: .failed(reason: "Damaged")),
        ]).summary == "Couldn't open the apps in “Work”: Mail.")
    }

    @Test func quitSummaries() {
        #expect(QuitReport(groupName: "Work", mode: .graceful, quit: [], refused: []).summary
            == "None of the apps in “Work” are running.")
        #expect(QuitReport(groupName: "Work", mode: .graceful, quit: [Self.safari, Self.mail], refused: []).summary
            == "Asked 2 apps in “Work” to quit.")
        #expect(QuitReport(groupName: "Work", mode: .force, quit: [Self.safari], refused: [Self.mail]).summary
            == "Force quit 1 app in “Work”. Couldn't quit Mail.")
    }
}
