import Foundation
import Testing
@testable import DockGroupsCore
import DockGroupsWidgetModel

/// The widgets' and the Control Center control's links (widgets-and-controls.md §1, §2.4, §6, §7,
/// W3, W4): only `start/<uuid>`, `open/<uuid>` and `groups`, carried out by the app's existing
/// link handler, and none at all from a snapshot that can't be trusted.
struct WidgetLinkTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func snapshot(_ count: Int, current: Int? = nil, total: Int? = nil, writtenAt: Date = Date()) -> (WidgetSnapshot, [WidgetSnapshot.Group]) {
        let groups = (0..<count).map { WidgetSnapshot.Group(id: UUID(), name: "Group \($0)", emoji: "🧪") }
        let snapshot = WidgetSnapshot(
            writtenAt: writtenAt,
            activeGroupID: current.map { groups[$0].id },
            groups: groups,
            totalGroups: total ?? count
        )
        return (snapshot, groups)
    }

    static let untrusted: [WidgetSnapshotReader.Result] = [.unavailable, .missing, .stale, .unusable]

    // MARK: URLs

    @Test func everyLinkIsAnExistingLinkTheAppCarriesOut() throws {
        let id = UUID()
        #expect(WidgetLink.start(id).url.absoluteString == "cybokrondockgroups://start/\(id.uuidString)")
        #expect(WidgetLink.showGroup(id).url.absoluteString == "cybokrondockgroups://open/\(id.uuidString)")
        #expect(WidgetLink.openApp.url.absoluteString == "cybokrondockgroups://groups")

        #expect(LinkCommand(url: WidgetLink.start(id).url) == .switching(.start(id.uuidString)))
        #expect(LinkCommand(url: WidgetLink.showGroup(id).url) == .command(.showGroup(id.uuidString)))
        #expect(LinkCommand(url: WidgetLink.openApp.url) == .command(.manageGroups))
        // The UUID is looked up as an identifier, never as a name: a deleted group's link opens
        // no other group, even one named like it.
        let group = DockGroup(name: "Writing")
        let impostor = DockGroup(name: id.uuidString)
        guard case .switching(.start(let token))? = LinkCommand(url: WidgetLink.start(group.id).url),
              case .switching(.start(let deleted))? = LinkCommand(url: WidgetLink.start(id).url)
        else {
            Issue.record("expected start links")
            return
        }
        #expect(GroupLookup.group(matching: token, in: [impostor, group])?.id == group.id)
        #expect(GroupLookup.group(matching: deleted, in: [impostor, group]) == nil)
    }

    @Test func aWidgetStartKeepsTheLinkCooldown() {
        let id = UUID()
        let start = LinkCommand(url: WidgetLink.start(id).url)
        #expect(start?.groupActionKey == URLCommand.groupAppsKey, "same cooldown as launch/, hide/ and every start/")
        #expect(LinkCommand(url: WidgetLink.showGroup(id).url)?.groupActionKey == nil)
        #expect(LinkCommand(url: WidgetLink.openApp.url)?.groupActionKey == nil)
    }

    @Test func noLinkFinishesQuitsHidesOrCloses() {
        #expect(WidgetLink.verbs == ["start", "open", "groups"])
        let id = UUID()
        for link in [WidgetLink.start(id), .showGroup(id), .openApp] {
            #expect(WidgetLink.verbs.contains(link.verb))
            #expect(link.url.host() == link.verb)
            switch LinkCommand(url: link.url) {
            case .switching(.start)?, .command(.showGroup)?, .command(.manageGroups)?:
                break
            default:
                Issue.record("\(link.url) isn't start/, open/ or groups")
            }
        }
    }

    // MARK: Widget

    @Test func untrustedSnapshotsOnlyOpenTheApp() {
        for result in Self.untrusted {
            for size in WidgetDisplay.Size.allCases {
                let display = WidgetDisplay(result, size: size)
                #expect(display == .openApp)
                #expect(display.widgetLink(size: size) == .openApp, "\(result) \(size)")
            }
        }
        let empty = WidgetSnapshot(writtenAt: Date(), activeGroupID: nil, groups: [], totalGroups: 0)
        for size in WidgetDisplay.Size.allCases {
            #expect(WidgetDisplay(.usable(empty), size: size).widgetLink(size: size) == .openApp, "no groups")
        }
        let dropped = WidgetSnapshot(writtenAt: Date(), activeGroupID: nil, groups: [], totalGroups: 4)
        #expect(WidgetDisplay(.usable(dropped), size: .small).widgetLink(size: .small) == .openApp, "every row unreadable")
    }

    @Test func staleOrBrokenFilesBuildNoGroupLink() throws {
        let (fresh, _) = Self.snapshot(3, current: 1)
        let data = try fresh.encoded()
        let now = fresh.writtenAt
        #expect(WidgetDisplay(WidgetSnapshotReader.decode(data, now: now), size: .medium) != .openApp)
        let old = WidgetSnapshotReader.decode(data, now: now.addingTimeInterval(WidgetSnapshotReader.maximumAge + 1))
        let future = WidgetSnapshotReader.decode(data, now: now.addingTimeInterval(-WidgetSnapshotReader.maximumFutureSkew - 1))
        let broken = WidgetSnapshotReader.decode(Data(data.prefix(data.count / 2)), now: now)
        for result in [old, future, broken] {
            #expect(WidgetDisplay(result, size: .small).widgetLink(size: .small) == .openApp)
            #expect(WidgetDisplay(result, size: .large) == .openApp)
            #expect(WidgetControlState(result, selectedGroupID: fresh.groups[0].id).link == .openApp)
            #expect(WidgetControlState.choices(result).isEmpty)
        }
    }

    @Test func smallOpensTheCurrentGroupsPopupOrStartsTheFirst() {
        let (none, list) = Self.snapshot(3)
        #expect(WidgetDisplay(.usable(none), size: .small).widgetLink(size: .small) == .start(list[0].id))
        let (current, others) = Self.snapshot(3, current: 2)
        #expect(WidgetDisplay(.usable(current), size: .small).widgetLink(size: .small) == .showGroup(others[2].id))
    }

    @Test func rowsOpenThePopupAndStartOnlyGroupsThatArentCurrent() {
        let (snapshot, list) = Self.snapshot(30, current: 1)
        for size in [WidgetDisplay.Size.medium, .large] {
            let display = WidgetDisplay(.usable(snapshot), size: size)
            guard case .groups(let rows, _) = display else {
                Issue.record("expected groups")
                continue
            }
            #expect(display.widgetLink(size: size) == .openApp, "outside the rows: the group window")
            #expect(rows.map(\.openLink) == list.prefix(size.limit).map { .showGroup($0.id) })
            #expect(rows.map(\.startLink) == list.prefix(size.limit).enumerated().map { $0.offset == 1 ? nil : .start($0.element.id) })
        }
        #expect(WidgetDisplay.moreLink == .openApp)
    }

    @Test func noGroupCurrentStartsAnyRow() {
        let (snapshot, list) = Self.snapshot(4)
        guard case .groups(let rows, _) = WidgetDisplay(.usable(snapshot), size: .medium) else {
            Issue.record("expected groups")
            return
        }
        #expect(rows.compactMap(\.startLink) == list.map { .start($0.id) })
    }

    @Test func aDeletedGroupGetsNoLink() {
        // The app removes a deleted (or archived) group from the next snapshot; nothing links to
        // an identifier the snapshot doesn't list.
        let (snapshot, list) = Self.snapshot(2)
        let deleted = UUID()
        let links = WidgetDisplay.Size.allCases.flatMap { size -> [WidgetLink] in
            let display = WidgetDisplay(.usable(snapshot), size: size)
            guard case .groups(let rows, _) = display else { return [display.widgetLink(size: size)] }
            return [display.widgetLink(size: size)] + rows.flatMap { [$0.openLink] + ($0.startLink.map { [$0] } ?? []) }
        }
        for link in links {
            switch link {
            case .start(let id), .showGroup(let id): #expect(list.map(\.id).contains(id))
            case .openApp: break
            }
        }
        #expect(WidgetControlState(.usable(snapshot), selectedGroupID: deleted) == .openApp)
    }

    // MARK: Control

    @Test func theControlStartsTheChosenGroup() {
        let (snapshot, list) = Self.snapshot(3, current: 0)
        let state = WidgetControlState(.usable(snapshot), selectedGroupID: list[1].id)
        #expect(state == .group(WidgetDisplay.Row(id: list[1].id, name: "Group 1", emoji: "🧪", isCurrent: false)))
        #expect(state.groupID == list[1].id)
        #expect(state.link == .start(list[1].id))
        #expect(WidgetControlState(.usable(snapshot), selectedGroupID: list[0].id).link == .start(list[0].id), "the current group too: a start/ link like any other")
    }

    @Test func withNoGroupChosenTheControlOnlyOpensTheApp() {
        let (snapshot, _) = Self.snapshot(3)
        for result in [WidgetSnapshotReader.Result.usable(snapshot)] + Self.untrusted {
            let state = WidgetControlState(result, selectedGroupID: nil)
            #expect(state == .chooseGroup)
            #expect(state.groupID == nil)
            #expect(state.link == .openApp)
        }
    }

    @Test func aMissingGroupOrUntrustedSnapshotOpensTheApp() {
        let (snapshot, list) = Self.snapshot(3)
        for result in Self.untrusted {
            let state = WidgetControlState(result, selectedGroupID: list[0].id)
            #expect(state == .openApp)
            #expect(state.link == .openApp)
        }
        #expect(WidgetControlState(.usable(snapshot), selectedGroupID: UUID()).link == .openApp)
    }

    @Test func theControlOffersOnlyTheSnapshotsGroups() {
        let (snapshot, list) = Self.snapshot(5, current: 3)
        let choices = WidgetControlState.choices(.usable(snapshot))
        #expect(choices.map(\.id) == list.map(\.id))
        #expect(choices.map(\.isCurrent) == [false, false, false, true, false])
        for result in Self.untrusted {
            #expect(WidgetControlState.choices(result).isEmpty)
        }
    }

    // MARK: Sources

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private static func swiftFiles(in directory: String) throws -> [(String, String)] {
        let folder = root.appending(path: directory)
        return try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { ("\(directory)/\($0)", try String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// The extension and its model build URLs only through `WidgetLink`: no URL literal, no
    /// `URL(string:)`, no link verb other than start, open and groups.
    @Test func theExtensionBuildsNoOtherLink() throws {
        let files = try Self.swiftFiles(in: "Sources/CybokronDockGroupsWidget")
            + Self.swiftFiles(in: "Sources/DockGroupsWidgetModel")
        #expect(files.count >= 7)
        let forbidden = try Regex(#"(?i)\b(finish|quit|hide|close|launch|capture|settings|switch|shortcut|show)/"#)
        for (path, text) in files {
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            #expect(!code.contains("URL(string:"), "\(path)")
            #expect(!code.contains("://"), "\(path): URLs come from WidgetLink's components")
            #expect(code.firstMatch(of: forbidden) == nil, "\(path)")
            #expect(!code.contains("openURL"), "\(path): the extension opens nothing itself")
            for line in code.split(separator: "\n") where line.contains("Link(destination:") || line.contains(".widgetURL(") || line.contains("OpenURLIntent(") {
                #expect(line.contains(".url"), "\(path): \(line)")
            }
        }
        let link = try Self.source("Sources/DockGroupsWidgetModel/WidgetLink.swift")
        #expect(link.contains("case .start: \"start\""))
        #expect(link.contains("case .showGroup: \"open\""))
        #expect(link.contains("case .openApp: \"groups\""))
    }

    @Test func theControlIsOnlyOnMacOS26() throws {
        let bundle = try Self.source("Sources/CybokronDockGroupsWidget/DockGroupsWidget.swift")
        #expect(bundle.contains("""
                if #available(macOS 26.0, *) {
                    StartGroupControl()
                }
        """))
        let control = try Self.source("Sources/CybokronDockGroupsWidget/StartGroupControl.swift")
        let declarations = control.split(separator: "\n").enumerated().filter { $0.element.hasPrefix("struct ") }
        #expect(declarations.count == 6)
        let lines = control.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in control.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.hasPrefix("struct ") {
            #expect(lines[index - 1] == "@available(macOS 26.0, *)", "\(line)")
        }
        #expect(control.contains("static let isDiscoverable = false"))
        #expect(control.contains(".result(opensIntent: OpenURLIntent(state.link.url))"))

        let reload = try Self.source("Sources/CybokronDockGroups/App/WidgetReloading.swift")
        #expect(reload.contains("WidgetCenter.shared.reloadAllTimelines()"))
        #expect(reload.contains("""
                if #available(macOS 26.0, *) {
                    ControlCenter.shared.reloadAllControls()
                }
        """))
        let delegate = try Self.source("Sources/CybokronDockGroups/App/AppDelegate.swift")
        #expect(delegate.contains("filesChanged: { WidgetReloading.reloadAll() }"))
    }

    @Test func theTextsAreEnglishKeysInTheWidgetTable() throws {
        let text = try Self.source("Sources/CybokronDockGroupsWidget/WidgetText.swift")
        let control = try Self.source("Sources/CybokronDockGroupsWidget/StartGroupControl.swift")
        for (key, english) in [
            ("widget.start", "Start"),
            ("widget.control.chooseGroup", "Choose a group"),
            ("widget.control.displayName", "Start Group"),
            ("widget.control.description", "Starts the group you choose."),
            ("widget.description", "Start a group or show its popup."),
            ("widget.openApp", "Open Dock Groups"),
        ] {
            #expect(text.contains("\"\(key)\", defaultValue: \"\(english)\", table: "), "\(key)")
        }
        #expect(control.contains("LocalizedStringResource(\"widget.control.group\", defaultValue: \"Group\", table: \"Widget\")"))
        #expect(control.contains("LocalizedStringResource(\"widget.control.displayName\", defaultValue: \"Start Group\", table: \"Widget\")"))
        // No widget strings table yet: the translations come with slice 3.
        #expect(!FileManager.default.fileExists(atPath: Self.root.appending(path: "Resources/en.lproj/Widget.strings").path))
    }
}
