import Foundation
import Security

/// Where the widget snapshot lives: `widget-snapshot.json` in the app group container
/// (design widgets-and-controls.md §2.2, W5). The app writes there and the widget extension reads
/// there; both find it the same way.
public enum WidgetSnapshotLocation {
    /// The team-prefixed macOS app group (W5, settled by the spike). Both bundles' entitlements
    /// (`Resources/CybokronDockGroups.entitlements`, `Resources/CybokronDockGroupsWidget.entitlements`)
    /// name it.
    public static let appGroupIdentifier = "GJ3Y762WQ9.com.cybokron.dockgroups"
    public static let fileName = "widget-snapshot.json"
    static let applicationGroupsEntitlement = "com.apple.security.application-groups"

    /// The file's location in the container `containerURL` gives for the group; `nil` — nothing
    /// is read or written — when the process isn't entitled to the group (`isEntitled`) or there's
    /// no container. The entitlement is checked first so that a build without it never touches
    /// another app group's folder (which macOS may guard with a prompt).
    public static func fileURL(
        isEntitled: (String) -> Bool,
        containerURL: (String) -> URL?
    ) -> URL? {
        guard isEntitled(appGroupIdentifier), let container = containerURL(appGroupIdentifier) else { return nil }
        return container.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// The file's location for this process: its own code signature must list the group and be
    /// made by the team the group's identifier starts with. An ad hoc or other team's build carries
    /// the entitlement but no such team, so it never touches the container (macOS would ask the
    /// user whether it may) and the widget falls back to "Open Dock Groups".
    public static func current() -> URL? {
        fileURL(
            isEntitled: { processHasAppGroup($0) && isSignedByTeam(of: $0, teamIdentifier: processTeamIdentifier()) },
            containerURL: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        )
    }

    /// Whether `teamIdentifier` (a signature's team; `nil` for ad hoc) is the prefix of the
    /// team-prefixed group `identifier` (`<team>.<name>`).
    public static func isSignedByTeam(of identifier: String, teamIdentifier: String?) -> Bool {
        guard let teamIdentifier, !teamIdentifier.isEmpty else { return false }
        return identifier.hasPrefix(teamIdentifier + ".")
    }

    /// Whether this process's signature carries `com.apple.security.application-groups` with
    /// `identifier`.
    static func processHasAppGroup(_ identifier: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, applicationGroupsEntitlement as CFString, nil),
              let groups = value as? [String]
        else { return false }
        return groups.contains(identifier)
    }

    /// The team identifier of this process's code signature; `nil` when it has none (ad hoc).
    static func processTeamIdentifier() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let dictionary = information as? [String: Any]
        else { return nil }
        return dictionary[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
