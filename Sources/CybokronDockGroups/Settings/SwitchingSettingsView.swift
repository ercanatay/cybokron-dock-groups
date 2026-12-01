import AppKit
import DockGroupsCore
import SwiftUI

/// Settings → Switching (spec §2.8, §2.10, §4.4): the protected apps — which Start, Finish and Close
/// All never quit, and switching never hides — added with an open panel or from the running apps;
/// whether quitting apps asks for authentication first — and turning that off asks too
/// (`docs/design/quit-authentication.md`);
/// what Start and Finish do, with the current group and whether the menu bar shows how long it has
/// been current; time per group — kept only while "Keep Time per Group" is on, explained once
/// before it's first turned on, cleared on its own with Clear Time History… (session-clock.md §4);
/// and how a Focus starts a group: where its
/// filter is set up (System Settings → Focus), and what the current Focus asks for, read when the
/// pane appears. Each group's own Start and Finish settings are in its group window.
struct SwitchingSettingsView: View {
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var store: GroupStore
    @ObservedObject var session: ContextSession
    /// Redraws the pane when apps launch or quit, so "Add a Running App" lists the running ones.
    @ObservedObject var runningApps: RunningAppsMonitor
    let icons: AppIconProviding
    /// "Ask for authentication before quitting apps": turning it off asks for authentication
    /// first (`QuitAuthentication.change`), sharing the app's one-prompt-at-a-time rule.
    let quitAuthentication: QuitAuthentication
    /// Time per group: whether its file can be used, and Clear Time History.
    @ObservedObject var sessionClock: SessionClock
    /// What the current Focus's filter asks for (`FocusFilterBridge.currentRequest`).
    var readFocusRequest: () async -> FocusRequest? = FocusFilterBridge.currentRequest

    /// Why apps chosen in the open panel couldn't be added.
    @State private var problem: String?
    /// What the current Focus asked for when the pane appeared; `nil` until it's read.
    @State private var focusRequest: FocusRequest??
    /// The one-time explanation before time per group is first turned on.
    @State private var explainsSessionTimes = false
    @State private var confirmsClearingSessionTimes = false

    private var protectedApps: ProtectedApps { preferences.preferences.protectedApps }

    var body: some View {
        Form {
            protectedSection
            authenticationSection
            startSection
            sessionTimesSection
            focusSection
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .task { focusRequest = .some(await readFocusRequest()) }
        // Shown before time per group is first turned on: it doesn't turn on without it.
        .alert(SessionClockTexts.keepTimes, isPresented: $explainsSessionTimes) {
            Button(L10n.Suggestions.Settings.explainButton) { preferences.update { $0.turnOnSessionTimes() } }
            Button(L10n.Common.cancel, role: .cancel) {}
        } message: {
            Text(SessionClockTexts.explainMessage(AppInfo.name))
        }
        .confirmationDialog(SessionClockTexts.clearConfirmTitle, isPresented: $confirmsClearingSessionTimes) {
            Button(SessionClockTexts.clearConfirmButton, role: .destructive) { sessionClock.clearTimes() }
        } message: {
            Text(SessionClockTexts.clearConfirmMessage)
        }
        .alert(
            L10n.GroupWindow.addAppsProblemTitle,
            isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button(L10n.Common.ok) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    // MARK: - Protected apps

    private var protectedSection: some View {
        Section {
            if protectedApps.isEmpty {
                Text(L10n.Switching.Settings.protectedEmpty)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(protectedApps.apps) { app in
                    row(for: app)
                }
            }
            HStack {
                Button(L10n.Common.addApps, action: addApps)
                addRunningAppMenu
                Spacer()
            }
            .disabled(protectedApps.isFull)
            if protectedApps.isFull {
                Text(L10n.Switching.Settings.full(ProtectedApps.maximumCount))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.Switching.Settings.protectedHeader)
        } footer: {
            Text(L10n.Switching.Settings.protectedFooter(AppInfo.name))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func row(for app: GroupItem) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: icons.icon(for: app))
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text(app.name)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Button {
                remove(app)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help(L10n.Switching.Settings.remove(app.name))
            .accessibilityLabel(L10n.Switching.Settings.remove(app.name))
        }
    }

    /// The running apps that aren't protected yet, read when the pane draws (it does again when an
    /// app launches or quits).
    private var addRunningAppMenu: some View {
        let candidates = protectedApps.addable(from: Self.runningRegularApps())
        return Menu(L10n.Switching.Settings.addRunningApp) {
            if candidates.isEmpty {
                Text(L10n.Switching.Settings.noRunningApps)
            } else {
                ForEach(candidates) { app in
                    Button(app.name) { add([app]) }
                }
            }
        }
        .fixedSize()
    }

    /// The running apps with a Dock icon, as group items: by bundle identifier, or by location
    /// when they have none.
    private static func runningRegularApps() -> [GroupItem] {
        NSWorkspace.shared.runningApplications.compactMap { application in
            guard application.activationPolicy == .regular, !application.isTerminated, let url = application.bundleURL else {
                return nil
            }
            if let identifier = application.bundleIdentifier, !identifier.isEmpty {
                return GroupItem(bundleIdentifier: identifier, name: application.localizedName ?? identifier, path: url.path)
            }
            return try? GroupItem(applicationURL: url)
        }
    }

    private func addApps() {
        AppPicker.chooseApps(
            title: L10n.Switching.Settings.pickerTitle,
            message: L10n.Switching.Settings.pickerMessage,
            attachedTo: NSApp.keyWindow
        ) { urls in
            var apps: [GroupItem] = []
            var failures: [String] = []
            for url in urls {
                do {
                    apps.append(try GroupItem(applicationURL: url))
                } catch {
                    failures.append(error.localizedDescription)
                }
            }
            add(apps)
            if !failures.isEmpty {
                problem = failures.joined(separator: "\n")
            }
        }
    }

    private func add(_ apps: [GroupItem]) {
        guard !apps.isEmpty else { return }
        preferences.update { $0.protectedApps = $0.protectedApps.adding(apps) }
    }

    private func remove(_ app: GroupItem) {
        preferences.update { $0.protectedApps = $0.protectedApps.removing(identity: app.normalizedBundleIdentifier) }
    }

    // MARK: - Authentication

    /// "Ask for authentication before quitting apps", off by default. Turning it on needs nothing;
    /// turning it off asks for authentication first, and stays on unless that succeeds — or, on a
    /// Mac that can't authenticate, unless the user confirms (`QuitAuthentication.change`).
    private var authenticationSection: some View {
        Section {
            Toggle(L10n.Switching.Settings.quitAuthentication, isOn: Binding(
                get: { preferences.preferences.asksForAuthenticationBeforeQuitting },
                set: { newValue in
                    Task { @MainActor in await changeQuitAuthentication(to: newValue) }
                }
            ))
        } footer: {
            Text(L10n.Switching.Settings.quitAuthenticationFooter)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func changeQuitAuthentication(to isOn: Bool) async {
        let change = await quitAuthentication.change(
            to: isOn,
            confirmWithoutAuthentication: Self.confirmTurningOffWithoutAuthentication,
            apply: { value in preferences.update { $0.asksForAuthenticationBeforeQuitting = value } }
        )
        if case .keptOn = change {
            Self.presentKeptOn()
        }
    }

    /// This Mac can't authenticate: turn the setting off anyway? Cancel (and Escape) keeps it on.
    private static func confirmTurningOffWithoutAuthentication() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = QuitAuthenticationChange.turnOffWithoutAuthenticationQuestion
        alert.addButton(withTitle: L10n.Common.ok)
        alert.addButton(withTitle: L10n.Common.cancel)
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Authentication was cancelled or failed: the setting stays on, and says so.
    private static func presentKeptOn() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = QuitAuthenticationChange.turnOffRefusalMessage
        NSApp.activate()
        alert.runModal()
    }

    // MARK: - Start and Finish

    private var startSection: some View {
        let current = session.current.flatMap(store.group(withID:))
        let previous = session.previous.flatMap(store.group(withID:))
        let quitting = store.groups.filter(\.switching.quitsApps)
        return Section {
            Text(L10n.Switching.Settings.startSummary)
                .fixedSize(horizontal: false, vertical: true)
            LabeledContent(L10n.Switching.Settings.quittingGroups) {
                Text(quitting.isEmpty ? L10n.Switching.Settings.noCurrentGroup : quitting.map(\.name).joined(separator: ", "))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent(L10n.Switching.Settings.currentGroup) {
                Text(current.map(Self.title(of:)) ?? L10n.Switching.Settings.noCurrentGroup)
                    .foregroundStyle(.secondary)
            }
            if current != nil, let previous {
                LabeledContent(L10n.Switching.Settings.previousGroup) {
                    Text(Self.title(of: previous))
                        .foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: Binding(
                get: { preferences.preferences.showsSessionTimeInMenuBar },
                set: { isOn in preferences.update { $0.showsSessionTimeInMenuBar = isOn } }
            )) {
                Text(L10n.SessionClock.Settings.menuBarTime)
                Text(L10n.SessionClock.Settings.menuBarTimeDetail)
            }
        } header: {
            Text(L10n.Switching.Settings.startHeader)
        } footer: {
            Text(verbatim: "\(L10n.Switching.Settings.startAsking) \(L10n.Switching.Settings.currentDetail(AppInfo.name))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Time per group

    private typealias SessionClockTexts = L10n.SessionClock.Settings

    /// "Keep Time per Group" (off by default), what it keeps, Clear Time History… — which deletes
    /// `session-times.json` only, whether time per group is on or off — and where it's stored.
    private var sessionTimesSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { preferences.preferences.keepsSessionTimes },
                set: { isOn in setKeepsSessionTimes(isOn) }
            )) {
                Text(SessionClockTexts.keepTimes)
                Text(SessionClockTexts.keepTimesDetail)
            }
            if preferences.preferences.keepsSessionTimes, case .newerVersion = sessionClock.timesStatus {
                Label(SessionClockTexts.newerVersion(AppInfo.name), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(SessionClockTexts.clearEllipsis) { confirmsClearingSessionTimes = true }
            }
        } header: {
            Text(SessionClockTexts.keepTimesHeader)
        } footer: {
            Text(SessionClockTexts.storage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func setKeepsSessionTimes(_ isOn: Bool) {
        switch SessionTimesToggle.request(turningOn: isOn, preferences: preferences.preferences) {
        case .apply(let value): preferences.update { $0.keepsSessionTimes = value }
        case .explainFirst: explainsSessionTimes = true
        }
    }

    // MARK: - Focus

    /// What the current Focus asks for; a Focus naming an archived group does nothing, and says why.
    private func focusStatus(of request: FocusRequest?) -> String {
        let status = FocusFilterStatus(request, groups: store.groups)
        if status == .unknownGroup, let id = request?.groupID, let archived = store.archivedGroup(withID: id) {
            return L10n.GroupWindow.Archive.focusStatus(archived.group.name)
        }
        return status.text
    }

    private var focusSection: some View {
        Section {
            Text(L10n.Switching.Focus.howTo(AppInfo.name))
                .fixedSize(horizontal: false, vertical: true)
            LabeledContent {
                Button(L10n.Switching.Focus.openSettings, action: openFocusSettings)
            } label: {
                Text(L10n.Switching.Focus.now)
                if let focusRequest {
                    Text(focusStatus(of: focusRequest))
                }
            }
        } header: {
            Text(L10n.Switching.Focus.header)
        } footer: {
            Text(L10n.Switching.Focus.footer(AppInfo.name))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// System Settings → Focus.
    private func openFocusSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    private static func title(of group: DockGroup) -> String {
        "\(group.emoji)  \(group.name)"
    }
}
