# Design: Widgets and Control Center controls (0.24.0)

- **Status:** implemented in slices 1–3 (0.24.0). Where the text below says "to verify" or
  describes a draft choice, the implementation notes at the end of this section list what the code
  does. The spike (§5) passed; the original plan said: slice 0 is a GO/NO-GO spike — if it fails,
  0.24.0 stops and 0.25.0 (share one group + Raycast/Alfred) moves up.

  **As built (corrections to the draft):**
  - A row opens the group's popup (`open/<uuid>`); the **Start** pill starts it (`start/<uuid>`).
    There is no `popup/` command: popups are `open/`.
  - The timeline never refreshes by itself (`.never`); the app reloads widgets and controls after
    each snapshot write (`WidgetCenter.reloadAllTimelines()`, `ControlCenter.reloadAllControls()`
    on macOS 26+). The 24 h stale rule is evaluated when the widget is rendered after a reload, not
    by a scheduled timeline entry.
  - Ad hoc builds don't use the app group (no `application-groups` entitlement), so the widget there
    can read no snapshot and shows "Open Dock Groups".
  - The `Widget` string table lives in `Resources/<lproj>/Widget.strings` and is copied into the
    `.appex` (`project.yml`, `build-app.sh`); `LocalizationTests` check all 26 languages.
- **Baseline:** `main` at `72243dd` (version 0.23.0, `project.yml` `MARKETING_VERSION: "0.23.0"`,
  `BUILD_NUMBER 2300`), 2900 `@Test` occurrences under `Tests/`, 1230 `en.lproj` keys, 26 `*.lproj`
  folders, `LocalizationTests.awaitingTranslation` empty.
- **Roadmap item:** `docs/design/feature-ideas-2026-12.md` §2 item 3 ("Widgets and Control Center
  controls", M) and §3 (release 0.24.0: "own release: new extension target, pbxproj and
  notarization impact, macOS 26 availability gates").
- **Builds on:** the link scheme (`DockGroupsCore/Commands/URLCommand.swift`,
  `SwitchingURLCommand`), the link gate and cooldown (`URLCommandGate`, `groupActionKey`), the
  link rules for Start (`docs/design/context-switching-spec.md` §2.5), the current group
  (`DockGroupsCore/Switching/ContextSession.swift`, memory only), the packaging scripts
  (`scripts/build-app.sh`, `scripts/make-dmg.sh`, `scripts/notarize.sh`,
  `.github/workflows/swift.yml`) and `project.yml`.
- Paths are relative to `Sources/` unless they start with `Tests/`, `docs/`, `scripts/`,
  `Resources/` or name a root file.
- **Verified environment (given, not re-measured here):** macOS 27.2.1, Xcode 27.2; the SDK has
  `WidgetKit` and SwiftUI's `ControlWidget`. Developer ID (non–App Store) notarized apps can carry a
  sandboxed widget `.appex` inside a non-sandboxed app; the `s00d/tauri-plugin-widgets` build copies
  the `.appex` into `Contents/PlugIns/`, signs it with its own entitlements, then re-signs the outer
  bundle, and shares data through a JSON file in the App Group container.
- Items marked **(to verify)** are assumptions this document does not prove; each has a spike or
  manual gate that settles it.

---

## 1. Scope and principle

Widgets and Control Center controls are **thin launchers**. They show a read-only list of groups
and open the existing links; they add no command, no handler and no privilege.

| Surface | Opens | Existing handler |
|---|---|---|
| Start on a group | `cybokrondockgroups://start/<uuid>` | `SwitchingURLCommand.start`, trigger `.link` |
| Tap on a group row | `cybokrondockgroups://open/<uuid>` (the group's popup) | `URLCommand.showGroup` |
| Fallback ("Open Dock Groups") | `cybokrondockgroups://groups` | `URLCommand.manageGroups` |

Rules:

- **No quit path from a widget or control.** No `quit/`, `finish/`, `hide/`, `launch/`, `close`,
  `capture` or `settings/` link is ever built by the extension. The extension builds links from a
  fixed verb list (above) and a group UUID only (§2.4); nothing from the snapshot file becomes part
  of a URL except a value that parses as a `UUID`.
- **Link rules apply unchanged.** A widget Start is a `start/` link like one from a web page: same
  cooldown (`groupActionKey`), same lookup (`GroupLookup`, the UUID never falls back to a name),
  same problem alert for a missing or archived group, and — if the Start plan would quit apps of
  the previous group — the same app alert as every `start/` link (context-switching-spec §2.5;
  with "Ask for authentication before quitting apps" on, a link's quitting plan does nothing).
  The widget adds no confirmation of its own and skips none. See W3 for the stricter alternative.
- **No new privileged path.** The app cannot tell a widget's link from any other link and does not
  try to; nothing trusts "came from the widget".
- **Product invariants hold:** no network (the extension has no network entitlement), automation
  never quits, Accessibility stays optional (nothing here needs it).

Out of scope: interactive widget buttons that run App Intents in the extension, configurable
widgets that pick a group (W6 alternative), time or history in a widget, iOS, Lock Screen.

## 2. Architecture

### 2.1 Parts

| Part | Where | Notes |
|---|---|---|
| (a) `CybokronDockGroupsWidget` app extension | new target, `Sources/CybokronDockGroupsWidget/` | SwiftUI + WidgetKit, macOS 14.0+, bundle id `com.cybokron.dockgroups.widget`, extension point `com.apple.widgetkit-extension`, sandboxed |
| (b) `ControlWidget` | same extension | only in `if #available(macOS 26.0, *)` inside the `WidgetBundle` (to verify: `WidgetBundleBuilder` limited availability on macOS) |
| (c) Snapshot model | new tiny target `DockGroupsWidgetModel` (Foundation only, extension-safe) | `WidgetSnapshot` Codable, tolerant decoder, link builder; linked by the app (through Core) and the extension. The extension does **not** link `DockGroupsCore` |
| (d) Snapshot writer | `DockGroupsCore/Widgets/WidgetSnapshotWriter.swift` + app wiring | observes groups and `ContextSession.current`; debounce 1 s; writes only on content change; asks WidgetKit to reload |

### 2.2 The snapshot file

Location: `<App Group container>/widget-snapshot.json`, the container from
`FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` (app group id: W5). Written
atomically (temp file + rename) by the main app only; the extension only reads.

```json
{
  "schemaVersion": 1,
  "writtenAt": "2026-12-02T10:15:00Z",
  "groupCount": 7,
  "currentGroupID": "6F1C…-…",
  "groups": [
    { "id": "6F1C…", "name": "Writing", "emoji": "✍️", "isCurrent": true },
    { "id": "A2D9…", "name": "Coding",  "emoji": "💻", "isCurrent": false }
  ]
}
```

- `groups`: active (not archived) groups in the user's list order, at most **24** entries; names
  truncated to 64 characters, emoji to one grapheme cluster. `groupCount` is the true count, so a
  large widget can say "+N more".
- `currentGroupID` / `isCurrent`: `ContextSession.current`. It is memory only in the app; the writer
  sets it to `null` in `applicationWillTerminate` and on every launch (nothing is current after a
  launch, context-switching-spec DECISION 6). A crash leaves a stale flag until the next launch;
  the only effect is a "current" badge (§7).
- **No** times, history, items, apps, paths, URLs, tile colors, triggers or shortcuts.
- File size cap on read: 64 KB; larger → treated as unreadable (§7).

### 2.3 Writer and reload

- Inputs: the groups store (add, delete, rename, emoji, reorder, archive) and
  `ContextSession.current`. A change schedules a write **1 s** later; further changes inside that
  second restart the wait (trailing debounce).
- The writer encodes, compares with the last written bytes, and writes only if they differ. Only
  after a successful write it calls `WidgetCenter.shared.reloadAllTimelines()` (one widget kind and,
  on macOS 26, the control kinds; `ControlCenter.shared.reloadAllControls()` on macOS 26+ — to
  verify the macOS spelling).
- Heartbeat: while the app runs it rewrites `writtenAt` every **6 h** (W2), so a running app never
  lets the widget go stale.
- Only the main app writes. Standalone group apps (`AgentInstaller`, ad hoc signed copies of the
  main executable without entitlements) and the CLI never write; the writer is wired in
  `AppDelegate`, not in `AgentAppDelegate`, and checks the role at start.
- Widget timeline: the provider returns one entry from the snapshot with policy `.never` (as built;
  the draft used `.after(writtenAt + 24 h)`). Refreshes come from the app's reloads.
- Reload budget: whether reloads from a menu bar (`LSUIElement`) app count against WidgetKit's
  budget is **to verify**; write-only-on-change plus the 1 s debounce keep reloads to user actions.

### 2.4 Links built by the extension

`DockGroupsWidgetModel.WidgetLink` builds exactly three URL shapes from a parsed `UUID`:
`cybokrondockgroups://start/<uuid>`, `…://open/<uuid>`, `…://groups`. `URLCommand` already accepts
a bare UUID (the slug is only for reading). A unit test pins that every built URL parses back to
`SwitchingURLCommand.start` / `URLCommand.showGroup` / `.manageGroups` and to nothing else.

How the click reaches the app:

- Widget: `Link(destination:)` for rows and the Start pill, `widgetURL` for the small family. That
  macOS opens a custom-scheme URL from a widget through LaunchServices (launching the app if it
  isn't running) is **to verify** in the spike; so is whether several `Link`s per medium/large
  widget work on macOS 14.
- Control (macOS 26+): `ControlWidgetButton(action:)` with an `AppIntent` in the extension whose
  `perform()` returns `.result(opensIntent: OpenURLIntent(url))`. `OpenURLIntent` availability on
  macOS and whether a control may open a custom scheme are **to verify**; fallback: an intent with
  `openAppWhenRun` that opens `…://groups`.

## 3. Privacy

- The snapshot lives only in this user's App Group container (`~/Library/Group Containers/<id>/`).
  The group names it holds already exist in `~/Library/Application Support/Cybokron/DockGroups/`.
- No network: the extension's entitlements are App Sandbox + App Group only.
- Retention: only the last written file; no history. Turning widget data off (W1) **deletes** the
  file; the widget then shows "Open Dock Groups".
- Backups: the snapshot is not in backups. The W1 setting is a per-Mac preference that backup
  import leaves unchanged (it holds no group data); after an import the writer simply rewrites the
  snapshot from the imported groups.
- Clear History: not involved (the snapshot is no history).
- Diagnostics: one line, `Widget data: on|off (N groups)`, N = `groups.count` written. No names,
  IDs, dates or emoji.
- `SECURITY.md` gets the new file, the extension, its entitlements and "the extension only opens
  links".

## 4. Signing and packaging (GATE)

### 4.1 Build: the extension needs Xcode

The release app is built by SwiftPM (`scripts/build-app.sh`); SwiftPM cannot build an app
extension bundle. Decision for this design: **the extension is built by `xcodebuild` from the
XcodeGen project and copied in by `build-app.sh`.** Xcode also extracts the extension's App Intents
metadata (needed for the control's intent) — the same reason the app's metadata step already needs
Xcode.

- With Xcode: `build-app.sh` runs
  `xcodebuild -project CybokronDockGroups.xcodeproj -target CybokronDockGroupsWidget -configuration
  Release ARCHS="arm64 x86_64" (when UNIVERSAL=1) CODE_SIGNING_ALLOWED=NO
  SYMROOT="$WORK_DIR/xcbuild" build`, then `ditto`s the `.appex` to
  `$APP/Contents/PlugIns/CybokronDockGroupsWidget.appex`.
- Command Line Tools only: no extension; prints a note (as the App Intents step does). The app
  works without widgets.
- Release (CI, `release` job): a missing `.appex` is an **error**, like the existing
  `extract.actionsdata` check.

### 4.2 Signing order

`codesign --deep` (used today for the app in `build-app.sh`) would re-sign the `.appex` with the
app's entitlements and drop its sandbox. The new order, inside-out, no `--deep` when signing:

1. CLI: unchanged (`--options runtime --timestamp`).
2. Extension: `codesign --force --sign "$ID" --options runtime --timestamp --entitlements
   "$WORK_DIR/widget.entitlements" "$APP/Contents/PlugIns/CybokronDockGroupsWidget.appex"`.
3. App: `codesign --force --sign "$ID" --options runtime --timestamp --entitlements
   "$WORK_DIR/app.entitlements" "$APP"` (no `--deep`).
4. Verify: `codesign --verify --deep --strict "$APP"`; `codesign -d --entitlements - <appex>` must
   contain `com.apple.security.app-sandbox` and the group; the app's must contain the group and
   `com.apple.security.personal-information.location` (unchanged).

Entitlements:

| Bundle | Entitlements |
|---|---|
| App (not sandboxed, as today) | existing `Resources/CybokronDockGroups.entitlements` + `com.apple.security.application-groups = [<W5 id>]` |
| Extension | `com.apple.security.app-sandbox = true`, `com.apple.security.application-groups = [<W5 id>]` — nothing else (no network, no files) |

Because the W5 id carries the team id, `build-app.sh` generates both entitlement files from
templates (`Resources/CybokronDockGroupsWidget.entitlements` with a placeholder) using
`TEAM_ID` (new CI variable, or read from the identity with `security find-certificate`). Ad hoc
builds (`--sign -`, no team): the group entitlement is still written; whether the container then
works is **to verify** — if not, ad hoc builds show only "Open Dock Groups" (fail closed, §7).
`project.yml` uses `$(TeamIdentifierPrefix)` for the Xcode build (empty with `DEVELOPMENT_TEAM: ""`,
also to verify).

### 4.3 Notarization, stapling, DMG

No script change is needed beyond the above: CI zips the signed app (`ditto`), `notarize.sh`
submits it, `stapler staple` the app; `make-dmg.sh` packs the stapled app, signs, notarizes and
staples the DMG. Notarization checks every nested Mach-O (the `.appex` must have hardened runtime
and a secure timestamp — step 2). The stapled ticket on the app covers the nested code.

CI additions (`.github/workflows/swift.yml`): after "Build universal release app" in both jobs,
`test -d ".../Contents/PlugIns/CybokronDockGroupsWidget.appex"`, `lipo -archs` on its executable
(both architectures), the entitlement checks of §4.2 step 4; after stapling,
`spctl -a -vv -t exec "$APP"`. The `xcodebuild` job builds the new target through the scheme.

### 4.4 Other affected code and scripts

- `scripts/check-version.sh`: the extension's `CFBundleShortVersionString`/`CFBundleVersion` must
  equal the app's; check the built `.appex` Info.plist when `APP_PATH` is set.
- `project.yml`: new targets `DockGroupsWidgetModel` (static lib) and `CybokronDockGroupsWidget`
  (`type: app-extension`, embedded by the app target into PlugIns, `ENABLE_HARDENED_RUNTIME`,
  `CODE_SIGN_ENTITLEMENTS`, `APPLICATION_EXTENSION_API_ONLY: YES`); regenerate the pbxproj.
- `Package.swift`: `DockGroupsWidgetModel` target (so Core and tests build without Xcode); the
  extension itself is not a SwiftPM product.
- `UpdateInstaller`: verifies the staged app with `codesign --verify --strict` and the Developer ID
  requirement on the outer bundle; nested code is covered by the outer seal. Gatekeeper must then
  accept the staged copy as notarized (`spctl --assess --type execute`, `source=Notarized Developer
  ID`), so the stapled app ticket also vouches for the extension; a `codesign -R` answer other than
  0 or 3 refuses the update (no fallback). An update from 0.23.x
  (no PlugIns) to 0.24.0 and back (downgrade safety) is a manual gate; whether pluginkit drops the
  extension after a downgrade is **to verify**.
- Several app copies (build folders, DMG mount, `/Applications`) each register the extension;
  the gallery may list duplicates. Manual gate; `pluginkit -m -v -p com.apple.widgetkit-extension`.

## 5. Spike (slice 0, GO/NO-GO)

Outside the repository, a throwaway Xcode project (or a copy of this repo's packaging on a branch
that is never merged):

1. A non-sandboxed SwiftPM-built macOS app with the URL scheme, plus a WidgetKit extension built by
   `xcodebuild`, copied into `Contents/PlugIns/` as in §4.1.
2. App Group `<TEAMID>.com.cybokron.dockgroups.spike`; the app writes a JSON file, the widget shows
   its contents. Also try `group.com.cybokron.dockgroups.spike` without a provisioning profile to
   settle W5.
3. Signing per §4.2 with the Developer ID identity, then `notarize.sh` on a zip, stapling, a DMG.
4. A `ControlWidget` (macOS 26) whose button opens `spike://start/<uuid>`.

**Success criteria (all must pass on a clean user account, app in `/Applications`):**

| # | Criterion | How |
|---|---|---|
| i | The widget appears in the widget gallery (desktop and Notification Center) | manual; `pluginkit -m -p com.apple.widgetkit-extension` lists it |
| ii | The widget reads the app group file the app wrote, and updates after a reload | manual: change the file through the app, see it within seconds |
| iii | Notarization `Accepted` for the zip and the DMG | `notarize.sh` output, notary log without warnings about the `.appex` |
| iv | `spctl -a -vv -t exec` accepts the app (stapled, after a quarantined download of the DMG) | command output: `accepted`, `source=Notarized Developer ID` |
| v | (record, not gate) a widget `Link` and the control open the custom-scheme URL in the app | manual |
| vi | (record, not gate) a `codesign --verify --deep --strict` after an update-style replace | command output |

i–iv are the gate. If any fails and cannot be fixed within the spike's time box (2 days),
**0.24.0 stops**; 0.25.0 (share one group + Raycast/Alfred) becomes the next release and this
document records the failure. v failing alone keeps the widget display-only with a single
`widgetURL` to `…://groups` (re-decide W3/W4).

## 6. UX

### 6.1 Widget (one kind, "Dock Groups")

| Family | Shows | Click |
|---|---|---|
| Small | The current group (emoji, name, "Current"); with none current, the first group in list order | whole widget (`widgetURL`): current group → `open/<uuid>` (its popup); otherwise `start/<uuid>` |
| Medium | Up to 4 groups: emoji, name, "Current" badge, a **Start** pill on non-current rows | row → `open/<uuid>`; Start pill → `start/<uuid>` |
| Large | Up to 10 groups as medium, then "+N more" | as medium; "+N more" → `…://groups` |

- Empty states: no snapshot, unreadable, stale or widget data off → app icon + "Open Dock Groups"
  → `…://groups`. Zero groups → "No groups yet" + "Open Dock Groups".
- No Finish, Quit, Hide or Close anywhere, even for the current group.
- Layout uses SwiftUI leading/trailing so RTL (ar, fa) mirrors; emoji is never mirrored.
- Accent: system tint; widget rendering modes (accented/vibrant on the desktop) must keep the
  Start pill legible — manual gate.

### 6.2 Control Center (macOS 26+)

- **One control kind** (W4): "Start Group", configured by the user with a group
  (`AppIntentControlConfiguration` + an extension-side `AppEntity` backed by the snapshot). Its
  button opens `start/<uuid>`. Users add one control per group they want.
- Label: the group's emoji and name; missing group (deleted or not in the snapshot) → "Open Dock
  Groups" and `…://groups`.
- Whether an extension-side entity query reading the snapshot is allowed and whether it needs its
  own App Intents metadata in the `.appex` is **to verify** (spike item 4). Fallback: a static
  control "Dock Groups" that opens `…://groups`.

### 6.3 Texts and localization

The extension is its own bundle; it cannot read the app's `Localizable.strings` through
`Bundle.main`, and there is no WidgetKit localization API of its own (no `WidgetLocalization`).
Decision W8: a **separate table `Widget.strings`** in each existing `Resources/<lang>.lproj/`,
copied into the extension only (Xcode: target resources; `build-app.sh`: the `.appex` comes from
Xcode already). The extension uses `Text("widget.start", tableName: "Widget")` /
`LocalizedStringResource("widget.start", table: "Widget")`. `LocalizationTests` reads the new table
with the same rules (English word for word, same keys and placeholders in 26 languages).

Keys (~12, 25 translations each):

| Key | English |
|---|---|
| `widget.displayName` | Dock Groups |
| `widget.description` | Start a group or show its popup. |
| `widget.start` | Start |
| `widget.current` | Current |
| `widget.more` | +%ld more |
| `widget.openApp` | Open Dock Groups |
| `widget.noGroups` | No groups yet |
| `widget.control.displayName` | Start Group |
| `widget.control.description` | Starts the group you choose. |
| `widget.control.group` | Group |
| `settings.widgets.share` (app table) | Show Groups in Widgets |
| `settings.widgets.share.footer` (app table) | Widgets and Control Center show your group names and emoji from a file on this Mac. Turn off to remove it. |

## 7. Fail-closed rules

| Condition | Widget shows | Control shows |
|---|---|---|
| App group container unavailable (e.g. ad hoc build) | "Open Dock Groups" only | "Open Dock Groups" |
| No file, unreadable, > 64 KB, invalid JSON | "Open Dock Groups" only | same |
| `schemaVersion` greater than known | "Open Dock Groups" only | same |
| `writtenAt` older than 24 h, or more than 5 min in the future | "Open Dock Groups" only (W7) | same |
| An entry whose `id` isn't a UUID, or empty name | that row hidden | — |
| Group deleted/archived since the last write | row absent after the next write; a click before that hits the app's existing link problem alert, nothing happens | same |
| Widget data off (W1) | "Open Dock Groups" only | same |

Unknown JSON fields are ignored. No condition makes the extension build any other link than the
three of §2.4, and no path quits, hides or finishes anything.

## 8. Test plan

### 8.1 Unit tests (`Tests/DockGroupsCoreTests`, swift-testing, fake clocks)

- Snapshot encoding: fields, list order, archived groups excluded, 24-entry cap with true
  `groupCount`, name/emoji truncation, no extra keys (golden JSON).
- Tolerant reading: unknown fields, missing optional fields, wrong types, newer `schemaVersion`,
  oversize, future and stale `writtenAt`, non-UUID ids → the states of §7.
- Writer: 1 s trailing debounce (burst of changes → one write), unchanged content → no write and
  no reload, heartbeat 6 h, current cleared on terminate and on launch, widget data off → file
  deleted and no further writes, write failure → no reload and a log line (no crash).
- Role: standalone/agent role never constructs the writer.
- Links: `WidgetLink` builds only `start/<uuid>`, `open/<uuid>`, `groups`; each parses back to the
  expected `SwitchingURLCommand`/`URLCommand`; `start/` keeps `groupActionKey` (same cooldown).
- Diagnostics line format (counts only).
- `LocalizationTests` covers `Widget.strings`; `ScriptTests` cover the new `build-app.sh` branches
  where feasible (missing Xcode → note, release without `.appex` → error).

No UI tests of the extension: WidgetKit views are covered by the model tests plus manual gates.

### 8.2 Manual gates (to add to `10_MANUEL_TEST_KAPILARI.md` as "v0.24.0 — Widgets")

1. Gallery lists "Dock Groups" (small/medium/large); add to desktop and Notification Center.
2. Rename, emoji change, reorder, archive, delete → widget updates within a few seconds.
3. Start from medium → group starts; a Start whose plan quits apps shows the app's link alert;
   with quit authentication on, nothing is quit.
4. Row click → popup; small widget click → start or popup per §6.1.
5. Quit the app → no "Current" after relaunch; app not running → widget click launches it.
6. Widget data off → file gone, widget "Open Dock Groups"; on → list back.
7. macOS 26+: add the control, configure a group, start it; delete the group → "Open Dock Groups".
8. macOS 14 (VM or second Mac): widgets work, no control, no crash.
9. Two displays: widget on the second display; popup placement as for other links.
10. RTL (Arabic, Persian) and a long-text language (German) in all three families.
11. Update 0.23.x → 0.24.0 through the in-app updater, then downgrade; extension registers/unregisters
    cleanly; no duplicate gallery entries from `/Applications`.
12. Downloaded DMG (quarantine) → `spctl` accepted, widget works on first launch.

## 9. Slices

| # | Slice | Size | Content | Visible |
|---|---|---|---|---|
| 0 | spike (outside the repo) | S (≤ 2 days) | §5; result appended here; W5 settled | No |
| 1 | `feat: widget snapshot and read-only widget` | M | `DockGroupsWidgetModel`; writer + debounce + heartbeat; app group entitlement; extension target (three families, display only, `…://groups` everywhere); `project.yml`/pbxproj; `build-app.sh` build/embed/sign order; CI checks; check-version; "Show Groups in Widgets" setting; Diagnostics line; tests §8.1 except links. Keys behind `awaitingTranslation` | Yes |
| 2 | `feat: start and show groups from widgets and Control Center` | M | Links per §6.1/§2.4; `ControlWidget` (macOS 26+, configured group); link tests | Yes |
| 3 | `feat: translate widgets` + docs + 0.24.0 | S/M | ~12 keys × 25 languages, `awaitingTranslation` back to `[]`; README, SECURITY.md, CHANGELOG, `docs/l10n-keys.md`, manual gates; version bump 0.24.0 / 2400 | — |

Effort estimate: slice 0 ≈ 1–2 days; slices 1–3 ≈ one release (M), most of it packaging and the
CI path, not views. Total M, with a real risk of M+ if §4.2 needs iteration with the notary.

## 10. DECISIONS

| # | Question | Proposed default | Alternatives |
|---|---|---|---|
| W1 | Can the user turn widget data off? | **Yes, "Show Groups in Widgets", on by default**; off deletes the snapshot and the widget shows "Open Dock Groups". Per-Mac preference, not changed by backup import | Off by default; write only while `WidgetCenter.getCurrentConfigurations` reports a widget (to verify for controls) |
| W2 | Snapshot freshness | **24 h** limit; app heartbeat every **6 h** while running; timeline `.after(writtenAt + 24 h)`; > 5 min in the future = stale | 7 days; no limit |
| W3 | Which actions | **Start (`start/`), Show popup (`open/`), Open app (`groups`) only.** Start follows link rules (cooldown; quitting plan → the app's alert; with quit authentication → nothing quits) | Popup only (no `start/` at all: zero quit plans can come from a widget); a new `.widget` trigger that acts as hiding like a Focus (rejected: the app can't authenticate the source of a URL) |
| W4 | Control Center controls | **One kind, "Start Group", user-configured per group** (users add several) | Static "Dock Groups" control only; a second "Show Group" kind |
| W5 | App group id | **`<TEAMID>.com.cybokron.dockgroups`** — Apple's macOS format that needs no registration and is checked against the signature's team. The plain `group.com.cybokron.dockgroups` is the registered (iOS-style) format, which Apple's docs tie to registration in the developer account; using it in a Developer ID build without a provisioning profile is **to verify** (spike step 2) and may trigger a container access prompt on macOS 15+ | `group.com.cybokron.dockgroups` with a Developer ID provisioning profile embedded in both bundles |
| W6 | Widget families | **Small, medium, large; static configuration** (current/first group, list order) | Configurable widget picking groups (needs extension-side entities; later) |
| W7 | Stale snapshot behavior | **"Open Dock Groups" only** | Dimmed list with a "may be out of date" line |
| W8 | Localization mechanism | **Separate `Widget.strings` table in the existing `<lang>.lproj` folders**, bundled into the extension, checked by `LocalizationTests` | Extension-specific `.lproj` folders; a String Catalog (`.xcstrings`; the project has none today) |

Note on the brief: it suggested the plain app group name on the ground that macOS doesn't restrict
app groups. Apple's "Configuring app groups" page describes two macOS formats, and only
`<team id>.<name>` is the one that needs no registration; W5 therefore proposes the team-prefixed
id and lets the spike decide.

## 11. Risks and acceptance

| Risk | Mitigation |
|---|---|
| `build-app.sh` now needs Xcode for a complete release; open-source CLT builds lose widgets | release job errors without `.appex`; CLT builds print a note; README says so |
| `--deep` signing silently strips the extension sandbox | inside-out order without `--deep`; entitlement checks in CI |
| Notary rejects the `.appex` (missing runtime/timestamp, wrong entitlements) | spike gate iii; same flags as the CLI |
| App group prompt or denial on macOS 15+ | W5 team-prefixed id; spike step 2; fail closed |
| Widget link can lead to a quitting Start | only through the existing link alert / quit authentication; W3 alternative "popup only" if review wants zero |
| Duplicate gallery entries from several app copies | manual gate 11; documented |
| Reload budget throttles updates | write only on change, 1 s debounce; to verify |
| Downgrade leaves a registered extension | manual gate 11; to verify |
| Group names in a second file | same user, same disk as `groups.json`; setting W1 deletes it |

Acceptance:

- AC1 No extension code path builds a link other than `start/<uuid>`, `open/<uuid>`, `groups`.
- AC2 The `.appex` is sandboxed with only the app group entitlement; the app keeps its entitlements
  plus the group; `codesign --verify --deep --strict`, notarization and `spctl` pass in CI.
- AC3 Every §7 condition shows "Open Dock Groups" or hides the row; none crashes the widget.
- AC4 Widget data off → no snapshot file on disk.
- AC5 Diagnostics shows counts only.
- AC6 All new keys translated in 26 languages; `awaitingTranslation` empty at release.

## Documents to update

- `docs/design/feature-ideas-2026-12.md` §2 item 3: "Start or Open a group through the existing
  App Intents" → through the existing links (this design avoids running intents in the extension,
  except the control's open-URL intent).
- `docs/design/context-switching-spec.md` §2.5: note that widgets and controls are links.
- `README.md` (features; build requirements: Xcode for widgets; Group Containers file),
  `SECURITY.md` (extension, entitlements, `widget-snapshot.json`), `CHANGELOG.md`,
  `CONTRIBUTING.md` (building the extension), `docs/l10n-keys.md` (new `Widget.strings` table).
- `scripts/build-app.sh` header comment (Xcode now also builds the widget; signing order),
  `scripts/make-dmg.sh` header (unchanged behavior, mention PlugIns), `.github/workflows/swift.yml`
  comments.
- Project notes outside the repo: `06_GUVENLIK.md` (new file, new signed bundle, "widgets only open
  links"), `10_MANUEL_TEST_KAPILARI.md` (§8.2).
