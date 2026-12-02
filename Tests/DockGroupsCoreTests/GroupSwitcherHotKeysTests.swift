import Carbon.HIToolbox
import Foundation
import Testing
@testable import DockGroupsCore

/// The group switcher's keys (docs/design/group-switcher.md §3, §9.1): ⌃⌥Tab and ⌃⌥⇧Tab under their
/// own signature, all or none, W1 (a macOS shortcut) and W2 (macOS refuses) with no second attempt
/// for the same settings, the setting turning them off, recording, and routing while it's open.
@Suite("Group switcher: hot keys")
@MainActor
struct GroupSwitcherHotKeysTests {
    @MainActor
    private final class Presses {
        var switcher: [GroupSwitcherKey] = []
        var digits: [Int] = []
        var switcherDigits: [Int] = []
        var groups: [DockGroup.ID] = []
        var isOpen = false
    }

    @MainActor
    private struct Rig {
        let system = FakeHotKeys()
        let presses = Presses()
        let registrar: GroupHotKeyRegistrar

        init() {
            let clock = TestClock()
            registrar = GroupHotKeyRegistrar(system: system, clock: { clock.now })
            let presses = presses
            registrar.onSwitcher = { presses.switcher.append($0) }
            registrar.onShortcut = { presses.digits.append($0) }
            registrar.onSwitcherDigit = { presses.switcherDigits.append($0) }
            registrar.onGroupShortcut = { id, _ in presses.groups.append(id) }
            registrar.isSwitcherOpen = { presses.isOpen }
        }

        var switcherRegistrations: [FakeHotKeys.Registration] {
            system.registered(signature: GroupHotKeys.switcherSignature)
        }

        /// The switcher's `register` calls so far.
        var switcherCalls: Int {
            system.calls.filter { $0.hasPrefix("CDGw:") }.count
        }
    }

    private static let forward = combo(kVK_Tab, [.control, .option])
    private static let backward = combo(kVK_Tab, [.control, .option, .shift])

    // MARK: - Registering

    @Test func bothKeysAreRegisteredUnderTheSwitcherSignature() {
        let rig = Rig()
        #expect(rig.registrar.applySwitcher(enabled: true, system: []) == .on)
        #expect(rig.switcherRegistrations == [
            .init(keys: Self.forward, signature: GroupHotKeys.switcherSignature, id: 1),
            .init(keys: Self.backward, signature: GroupHotKeys.switcherSignature, id: 2),
        ])
        #expect(GroupHotKeys.switcherSignature == 0x4344_4777) // "CDGw"
        #expect(Set([GroupHotKeys.switcherSignature, GroupHotKeys.signature, GroupHotKeys.groupSignature]).count == 3)
        #expect(GroupSwitcherKey.forward.keys == Self.forward)
        #expect(GroupSwitcherKey.backward.keys == Self.backward)
        #expect(GroupSwitcherKey.forward.keys.modifiers.carbonBits == UInt32(controlKey | optionKey))
    }

    @Test func pressesReportTheirKey() {
        let rig = Rig()
        rig.registrar.applySwitcher(enabled: true, system: [])
        #expect(rig.system.press(Self.forward))
        #expect(rig.system.press(Self.backward))
        #expect(rig.system.press(Self.forward), "no debounce: each Tab moves a row")
        #expect(rig.presses.switcher == [.forward, .backward, .forward])
        #expect(!rig.system.press(signature: GroupHotKeys.switcherSignature, id: 3), "no such key")
        #expect(rig.presses.digits.isEmpty && rig.presses.groups.isEmpty)
    }

    @Test func offRegistersNothingAndTurningItOffLetsGo() {
        let rig = Rig()
        #expect(rig.registrar.applySwitcher(enabled: false, system: []) == .off)
        #expect(rig.switcherRegistrations.isEmpty)
        #expect(rig.switcherCalls == 0)

        rig.registrar.applySwitcher(enabled: true, system: [])
        #expect(rig.switcherRegistrations.count == 2)
        #expect(rig.registrar.applySwitcher(enabled: false, system: []) == .off)
        #expect(rig.switcherRegistrations.isEmpty, "the toggle off unregisters both keys")
        #expect(!rig.system.press(signature: GroupHotKeys.switcherSignature, id: GroupSwitcherKey.forward.id))
        #expect(rig.presses.switcher.isEmpty)
    }

    // MARK: - W1, W2

    @Test func aMacOSShortcutOnEitherKeyKeepsBothOff() {
        for taken in [Self.forward, Self.backward] {
            let rig = Rig()
            #expect(rig.registrar.applySwitcher(enabled: true, system: [taken]) == .system)
            #expect(rig.switcherRegistrations.isEmpty)
            #expect(rig.switcherCalls == 0, "W1 is checked before registering")
        }
        // macOS's shortcut turned off again: registered once the list is read again.
        let rig = Rig()
        rig.registrar.applySwitcher(enabled: true, system: [Self.forward])
        #expect(rig.registrar.applySwitcher(enabled: true, system: []) == .on)
        #expect(rig.switcherRegistrations.count == 2)
    }

    @Test func aRefusedKeyLetsGoOfTheOtherOne() {
        let rig = Rig()
        rig.system.failures[Self.backward] = OSStatus(eventHotKeyExistsErr)
        #expect(rig.registrar.applySwitcher(enabled: true, system: []) == .unavailable(OSStatus(eventHotKeyExistsErr)))
        #expect(rig.switcherRegistrations.isEmpty, "all or none")
        #expect(!rig.system.press(Self.forward))

        let first = Rig()
        first.system.failures[Self.forward] = -9878
        #expect(first.registrar.applySwitcher(enabled: true, system: []) == .unavailable(-9878))
        #expect(first.switcherCalls == 1, "the backward key isn't tried after the forward one failed")
    }

    @Test func aRefusalIsNotTriedAgainForTheSameSettings() {
        let rig = Rig()
        rig.system.failures[Self.forward] = -9878
        rig.registrar.applySwitcher(enabled: true, system: [])
        #expect(rig.switcherCalls == 1)

        // Applying the same settings again (a preferences change elsewhere, a re-plan) doesn't retry.
        #expect(rig.registrar.applySwitcher(enabled: true, system: []) == .unavailable(-9878))
        #expect(rig.switcherCalls == 1)
        // Nor do the other sets being registered again, a recording, or its end.
        rig.registrar.apply(enabled: true, modifiers: .controlOption)
        rig.registrar.applyGroupShortcuts(.empty)
        rig.registrar.suspend()
        #expect(rig.registrar.switcherStatus == .unavailable(-9878))
        rig.registrar.resume()
        #expect(rig.switcherCalls == 1)
        #expect(rig.registrar.switcherStatus == .unavailable(-9878))

        // Turning it off and on again tries once more.
        rig.system.failures = [:]
        rig.registrar.applySwitcher(enabled: false, system: [])
        #expect(rig.registrar.applySwitcher(enabled: true, system: []) == .on)
        #expect(rig.switcherCalls == 3)
    }

    @Test func aChangedSystemListTriesAgain() {
        let rig = Rig()
        rig.system.failures[Self.forward] = -9878
        rig.registrar.applySwitcher(enabled: true, system: [])
        rig.system.failures = [:]
        // An unrelated macOS shortcut doesn't change W1, so nothing is tried.
        #expect(rig.registrar.applySwitcher(enabled: true, system: [combo(kVK_ANSI_C, [.control, .command])]) == .unavailable(-9878))
        #expect(rig.switcherCalls == 1)
        rig.registrar.applySwitcher(enabled: true, system: [Self.forward])
        #expect(rig.registrar.switcherStatus == .system)
        #expect(rig.registrar.applySwitcher(enabled: true, system: []) == .on)
    }

    // MARK: - The other sets

    @Test func theOtherSetsNeverTouchTheSwitcherKeys() {
        let rig = Rig()
        rig.registrar.applySwitcher(enabled: true, system: [])
        rig.registrar.apply(enabled: true, modifiers: .controlOption)
        rig.registrar.applyGroupShortcuts(GroupShortcutPlanner.plan(
            groups: [DockGroup.numbered(1, shortcut: makeShortcut(kVK_ANSI_C, [.control, .option]))],
            numbers: .off,
            system: []
        ))
        rig.registrar.apply(enabled: false, modifiers: .controlOption)
        #expect(rig.switcherRegistrations.count == 2)
        #expect(rig.switcherCalls == 2)

        rig.registrar.apply(enabled: true, modifiers: .controlOption)
        let numbers = rig.system.registered(signature: GroupHotKeys.signature).count
        let groups = rig.system.registered(signature: GroupHotKeys.groupSignature).count
        rig.registrar.applySwitcher(enabled: false, system: [])
        #expect(rig.system.registered(signature: GroupHotKeys.signature).count == numbers)
        #expect(rig.system.registered(signature: GroupHotKeys.groupSignature).count == groups)
        #expect(numbers == GroupHotKeys.all.count && groups == 1)
    }

    @Test func recordingLetsGoAndBringsThemBack() {
        let rig = Rig()
        rig.registrar.applySwitcher(enabled: true, system: [])
        rig.registrar.suspend()
        #expect(rig.switcherRegistrations.isEmpty)
        #expect(rig.registrar.switcherStatus == .paused)
        #expect(!rig.system.press(signature: GroupHotKeys.switcherSignature, id: 1))
        // Settings changed while recording are kept for the end.
        rig.registrar.applySwitcher(enabled: false, system: [])
        #expect(rig.registrar.switcherStatus == .off)
        rig.registrar.applySwitcher(enabled: true, system: [])
        #expect(rig.registrar.switcherStatus == .paused)
        #expect(rig.switcherRegistrations.isEmpty)
        rig.registrar.resume()
        #expect(rig.registrar.switcherStatus == .on)
        #expect(rig.switcherRegistrations.count == 2)
        #expect(rig.system.press(Self.forward))
    }

    // MARK: - While the switcher is open

    @Test func whileOpenNumberShortcutsSelectAndGroupShortcutsAreIgnored() {
        let rig = Rig()
        let group = DockGroup.numbered(1, shortcut: makeShortcut(kVK_ANSI_C, [.control, .option], .startOrFinish))
        rig.registrar.apply(enabled: true, modifiers: .controlOption)
        rig.registrar.applyGroupShortcuts(GroupShortcutPlanner.plan(groups: [group], numbers: .off, system: []))
        rig.registrar.applySwitcher(enabled: true, system: [])
        rig.presses.isOpen = true

        #expect(rig.system.press(combo(kVK_ANSI_3, [.control, .option])))
        #expect(rig.system.press(group.shortcut!.keys), "taken, not passed on")
        #expect(rig.presses.switcherDigits == [3])
        #expect(rig.presses.digits.isEmpty)
        #expect(rig.presses.groups.isEmpty)

        rig.presses.isOpen = false
        #expect(rig.system.press(combo(kVK_ANSI_3, [.control, .option])))
        #expect(rig.system.press(group.shortcut!.keys))
        #expect(rig.presses.digits == [3])
        #expect(rig.presses.groups == [group.id])
    }

    // MARK: - W3

    @Test func noGroupOrNumberShortcutCanHaveTheSwitcherKeys() {
        for key in GroupSwitcherKey.allCases {
            #expect(GroupShortcut(keys: key.keys, action: .showPopup) == nil, "rule K2 refuses Tab: \(key)")
            #expect(GroupShortcut(keys: KeyCombination(keyCode: key.keys.keyCode, modifiers: [.control, .option, .command]), action: .showPopup) == nil)
        }
        #expect(!GroupHotKeys.all.contains { $0.keyCode == UInt16(kVK_Tab) })
    }

    // MARK: - Status lines

    @Test func statusLines() {
        #expect(GroupSwitcherShortcutStatus.off.message == nil)
        #expect(GroupSwitcherShortcutStatus.on.message == "Works in every app while Cybokron Dock Groups is running.")
        #expect(GroupSwitcherShortcutStatus.paused.message == "Paused while a shortcut is being recorded.")
        #expect(GroupSwitcherShortcutStatus.system.message == "Off: macOS uses these keys (System Settings → Keyboard → Keyboard Shortcuts).")
        #expect(GroupSwitcherShortcutStatus.unavailable(-9878).message
            == "Off: macOS didn't accept these keys (error -9878). Another app may have reserved them.")
        #expect(GroupSwitcherShortcutStatus.on.isOn)
        #expect(!GroupSwitcherShortcutStatus.unavailable(-9878).isOn)
        #expect(GroupSwitcherShortcutStatus.on.diagnosticsDescription == "registered")
        #expect(GroupSwitcherShortcutStatus.unavailable(-9878).diagnosticsDescription == "failed(-9878)")
        #expect(GroupSwitcherShortcutStatus.system.diagnosticsDescription == "failed(macOS shortcut)")
    }
}

@Suite("Group switcher: preference and diagnostics")
struct GroupSwitcherPreferenceTests {
    private func decode(_ json: String) throws -> PopupPreferences {
        try JSONDecoder().decode(PopupPreferences.self, from: Data(json.utf8))
    }

    @Test func onByDefaultAndOnlyFalseTurnsItOff() throws {
        #expect(PopupPreferences().groupSwitcherEnabled)
        #expect(try decode("{}").groupSwitcherEnabled)
        for value in ["1", "0", "\"false\"", "null", "{}", "[]"] {
            #expect(try decode(#"{"groupSwitcher": \#(value)}"#).groupSwitcherEnabled, "\(value)")
        }
        #expect(try !decode(#"{"groupSwitcher": false}"#).groupSwitcherEnabled)
    }

    @Test func writtenOnlyWhileOff() throws {
        let on = String(decoding: try JSONEncoder().encode(PopupPreferences()), as: UTF8.self)
        #expect(!on.contains("groupSwitcher"))
        let off = String(decoding: try JSONEncoder().encode(PopupPreferences(groupSwitcherEnabled: false)), as: UTF8.self)
        #expect(off.contains(#""groupSwitcher":false"#))
        #expect(try !JSONDecoder().decode(PopupPreferences.self, from: Data(off.utf8)).groupSwitcherEnabled)
    }

    @Test func aBackupKeepsIt() throws {
        let backup = SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences(groupSwitcherEnabled: false))
        #expect(!backup.preferences.groupSwitcherEnabled)
        #expect(try !SettingsBackup.decode(from: backup.encoded()).preferences.groupSwitcherEnabled)
        #expect(try SettingsBackup.decode(from: SettingsBackup(appVersion: "1.0", groups: [], preferences: PopupPreferences()).encoded()).preferences.groupSwitcherEnabled)
    }

    @Test func diagnosticsLine() {
        func text(_ preferences: PopupPreferences, _ status: GroupSwitcherShortcutStatus?) -> String {
            DiagnosticsReport.text(
                for: DiagnosticsInfo(
                    app: .init(version: "0.23.0", build: "1", path: "/Applications/Cybokron Dock Groups.app"),
                    system: .init(macOSVersion: "Version 26.0", hardwareModel: "Mac15,6", architecture: "arm64"),
                    isAccessibilityTrusted: false,
                    isStatusItemShown: true,
                    preferences: preferences,
                    updates: .init(lastCheckDate: nil, lastResult: "", offeredVersion: nil, skippedVersions: []),
                    groups: [],
                    groupSwitcherStatus: status,
                    recentErrors: []
                ),
                homeDirectory: "/Users/jane"
            )
        }
        #expect(text(PopupPreferences(), .on).contains("Group switcher: on, registered"))
        #expect(text(PopupPreferences(), .unavailable(-9878)).contains("Group switcher: on, failed(-9878)"))
        #expect(text(PopupPreferences(groupSwitcherEnabled: false), .off).contains("Group switcher: off, off"))
        #expect(text(PopupPreferences(), nil).contains("Group switcher: on, unknown"))
    }

    @Test func powerSourceDiagnosticsLine() {
        func text(_ status: PowerSourceStatus?) -> String {
            DiagnosticsReport.text(
                for: DiagnosticsInfo(
                    app: .init(version: "0.23.0", build: "1", path: "/Applications/Cybokron Dock Groups.app"),
                    system: .init(macOSVersion: "Version 26.0", hardwareModel: "Mac15,6", architecture: "arm64"),
                    isAccessibilityTrusted: false,
                    isStatusItemShown: true,
                    preferences: PopupPreferences(),
                    updates: .init(lastCheckDate: nil, lastResult: "", offeredVersion: nil, skippedVersions: []),
                    groups: [],
                    powerSourceStatus: status,
                    recentErrors: []
                ),
                homeDirectory: "/Users/jane"
            )
        }
        #expect(text(.settled(.battery)).contains("Power source: battery"))
        #expect(text(.settled(.adapter)).contains("Power source: adapter"))
        #expect(text(.settled(.unknown)).contains("Power source: unknown"))
        #expect(text(.noBattery).contains("Power source: no internal battery"))
        #expect(text(nil).contains("Power source: unknown"))
    }
}
