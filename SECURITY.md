# Security Policy

## Supported versions

Cybokron Dock Groups is in early development. Security fixes are made on the `main` branch and
included in the next release; only the latest release is supported. Releases from v0.6.3 on are
Developer ID signed and notarized. Copies signed ad hoc (v0.6.2 and earlier) can't tell who signed
an update, so they accept any update with an intact signature; once a Developer ID release is
installed, updates must be signed with the same team's Developer ID. Releases after v0.23.0 also
require every update, whoever signed the running copy, to pass Gatekeeper's own assessment as
notarized Developer ID code (`spctl --assess --type execute`, `source=Notarized Developer ID`)
before it replaces the running app; a signature check that can't give a clear answer refuses the
update instead of falling back to a weaker one, and a refused copy is deleted from `staging/`.

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Report privately through GitHub:
[Security → Report a vulnerability](https://github.com/ercanatay/cybokron-dock-groups/security/advisories/new).

Include what you found, steps to reproduce, the affected version and macOS version, and the
impact you expect. You can expect an initial reply within a few days. Once a fix is available,
the advisory will be published and you'll be credited unless you prefer otherwise.

## Scope

The app runs locally and stores its data in `~/Library/Application Support/Cybokron/DockGroups/`.
Its only network traffic is over HTTPS to GitHub (the About panel's book covers are bundled in the app and load nothing from the web): unauthenticated GET requests to
`api.github.com` (update checks, Other Versions…, Settings → Changelog; answers redirected
elsewhere are refused) and the download of a release's disk image — from its download address or,
when GitHub keeps answering that with a server error, from the asset's `api.github.com` address —
which, whichever address served it, is checked against its published size and SHA-256 and, on a Developer ID signed copy, against the team's Developer ID
signature before it's mounted and again on the app inside, which Gatekeeper must also accept as
notarized. Nothing about you or your groups is
sent. The Dock Groups widget and the Control Center control read a small file with only your group names and emoji (and which group is current) from the app group container on this Mac (`~/Library/Group Containers/…`); it's never in a backup and is deleted when you turn off Settings → Popup → Show Groups in Widgets. The widget extension is sandboxed, its only entitlements are the sandbox and `application-groups`, and it has no network access; its buttons only open `cybokrondockgroups://` links, which follow the same rules as any link. Local Suggestions (off until you turn them on) are computed on this Mac only from the Most
Used history — launch counts, which apps were opened in the same session, and
`suggestions-state.json` (when they were turned on, days apps were opened, dismissed suggestions;
never in a backup) — and make no network traffic at all. The session clock's optional time per group
(Settings → Switching, off by default) is kept only on this Mac in `session-times.json` — per group
and day, for 90 days, with no app names or window titles, never in a backup, never sent anywhere,
and deleted by Clear History — and makes no network traffic either; the time limit and its notice are local too. A suggestion never creates a group, adds an
app or opens anything by itself: it only opens the review sheet, and nothing changes without a click there. Other apps and web pages can send it commands through its URL scheme
(`cybokrondockgroups://`): quitting asks first, and opening, hiding, starting or finishing groups
is rate limited; a start or finish link that would quit apps asks first too (or hides them
instead), and protected apps are never quit by Close All, Start or Finish, whoever asks. An app
chosen to open an item is kept by bundle identifier only and checked each time it's used: it must
be an app macOS lists for the item that doesn't run what it opens (Terminal and iTerm2 only for
folders, and never from a backup); otherwise the item isn't opened. An item's launch action (a browser profile or private window template, with no command, script, path or environment) is passed to its browser as launch arguments only when you open the item yourself in the app or in a standalone group's app, the browser isn't already running, and this Mac's approval file (`launch-action-approvals.json`, next to the groups, written only when you turn the action on) has the digest of exactly that action for that item; otherwise — a link, Siri or Shortcuts, a Focus, a trigger, the command-line tool, a keyboard shortcut, a running browser, an action from a backup, a groups file or standalone configuration written elsewhere, or one that fails its checks — the item isn't opened at all. The approval file only stops actions copied or written by mistake: a process running as you can write it too. A Shortcuts-app item's “Run a Shortcut” action (a shortcut name only, validated and approved the same way, with the approval bound to that exact name so a rename needs a new approval) is run through `shortcuts://run-shortcut?name=…` handed to the Shortcuts app only, never to another app or the default handler; no input, text, file, `x-callback-url` or other parameter is ever passed. The name is never written to the logs or the launch report, and the only accepted source is your own click on the item (in the app or a standalone group's app): links, Siri or Shortcuts, Focus, triggers, the command-line tool, keyboard shortcuts and the agent never run it. What the shortcut does is up to the shortcut and the permissions you gave Shortcuts. A group's keyboard shortcut is a
hot key the app takes only while it runs, and only a key press acts on it; keys that typing, editing
or macOS need (fewer than two of ⌃, ⌥ and ⌘; Escape, Return, Tab, Space, Delete; macOS's own
shortcuts) are refused wherever they come from, so a groups file or backup can't take ⌘C or ⌘Q,
and starting or finishing a group from one asks before quitting apps. Capturing the open apps into
a group asks for no permission and never opens, hides or quits an app: it reads the running apps and
the window list's owner, position, size and on-screen fields (never window titles), and adds app
items only as bundle identifiers or app bundle locations — the check every app item passes, from a
backup or any picker; a `capture` link only shows the review sheet, and nothing is added without a
click there. The Siri/Shortcuts New Group from Open Apps and Add Open Apps to Group intents create
a group or add items without a sheet, selecting only eligible, safe running apps through the same
app-item checks; they exclude protected apps and Shortcuts and never launch, hide or quit an app.
Triggers act only while the app runs, only on your groups' items through the same
checks, never quit apps, and triggers from a backup come in turned off; power source triggers read only whether the Mac runs on its battery or an adapter, through IOKit's power source notification, without asking for any permission and without polling; the group switcher (⌃⌥Tab) is a registered hot key and a panel of the app's own, so it uses neither Accessibility nor Input Monitoring nor an event tap; Wi-Fi triggers read only the name of the Wi-Fi network, and only after you allow Location Services for the app (macOS treats network names as location information; the app never reads, keeps or sends a location, never scans for networks and never reads the access point's address); no link, intent or launch
argument runs a trigger, and an archived or deleted group's triggers never run. The unreleased application-presence trigger matches running apps by bundle identifier; that identifier is not proof of an app's signature or publisher, so another process with the same identifier can be counted. Its configured action remains subject to the existing trigger protections. If macOS reports an unidentified running app, observation waits by default; the user may explicitly choose identified-app-only monitoring for the current session, with the risk of missed instances and incorrect close events.

In the unified log, personal data — group and app names, links, file paths and the home folder, bundle identifiers, hosts and titles — is logged `.private`, so macOS redacts it unless private logging is turned on; a source scan test (`LogPrivacyTests`) fails when such a value is logged `.public`.

Of particular interest are issues that let another process, a web page or link, a crafted
`groups.json` or `.dockgroups` backup, or a tampered update launch unintended apps or run code.
