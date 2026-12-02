# Design: Group switcher overlay (0.23.0)

- **Status:** implemented in slices 1–3 (0.23.0). Where this text and the code differ, the code and
  its tests win; the differences found at the end of slice 3 are noted inline.
- **Baseline:** `main` at `f6d8ca5` (version 0.22.0, `project.yml` `MARKETING_VERSION: "0.22.0"`),
  2756 `@Test` occurrences under `Tests/`, 1218 `en.lproj` keys, 26 `*.lproj` folders,
  `LocalizationTests.awaitingTranslation` empty.
- **Roadmap item:** `docs/design/feature-ideas-2026-12.md` §2 item 4 ("Group switcher overlay", M,
  "⌃⌥Tab-style HUD listing groups with Start/Open on release … Carbon hot key, no Accessibility")
  and §3 (release 0.23.0, together with the power source trigger, `power-source-trigger.md`).
- **Builds on:** the global hot keys (`group-shortcuts-and-templates-spec.md` §1.3–§1.5, §2.5–§2.7,
  §4.2; `shortcut-spike.md`), Start/Finish (`context-switching-spec.md` §2.2–§2.5, §2.8),
  quit authentication (`quit-authentication.md`), the session clock (`session-clock.md` D11).
- Paths are relative to `Sources/` unless they start with `Tests/`, `docs/` or name a root file.
  `file:line` references are at `f6d8ca5`.

---

## 1. Problem and scope

Starting another group today takes the mouse (popup, menu bar menu, group window) or one key per
group: the number shortcuts (⌃⌥1…9, `GroupShortcuts.group(forDigit:)`,
`DockGroupsCore/Shortcuts/GroupShortcuts.swift:60`) only show a popup, and a group's own shortcut
(`GroupShortcutAction.startOrFinish`) has to be set group by group and remembered. FlashSpace and
GroupTab offer a ⌘Tab-like switcher; Dock Groups doesn't.

**In scope:** one system-wide shortcut, **⌃⌥Tab**, that shows a list of the groups in the middle of
the screen; the user moves through it while holding ⌃⌥ and the chosen group is **started** when the
keys are released. The same list can be opened from the menu bar menu (**Show Groups**).

**Out of scope, and never done by this feature:**

- No new action: the switcher only reaches **Start** and **Open All**, which already exist behind a
  click. No Finish, Close All, Hide All or Force Quit from the switcher (Finish stays in the popup,
  the menus and the session clock notice).
- No link, CLI command, Siri/Shortcuts intent, Focus filter, trigger action or standalone-agent path
  that opens the switcher or picks a group in it (§5).
- No Accessibility, Input Monitoring or any other permission; no event monitor fallback (§3.4).
- No window previews, no per-app switching inside a group (GroupTab's "within group" mode), no
  per-display lists (roadmap item 13).
- No change to the number shortcuts, the group shortcuts or their rules.

## 2. Words used here

| Word | Meaning |
| --- | --- |
| **Switcher** | The HUD panel listing the groups, plus its state while it's open. |
| **Chord mode** | The switcher opened by ⌃⌥Tab: it lives while ⌃ and ⌥ are held; releasing them commits. |
| **Click mode** | The switcher opened from the menu bar menu (or kept open by the quit guard, §4.4): no keys are held; Return, a click or Esc ends it. |
| **Selection** | The highlighted row. |
| **Commit** | Ending the switcher by running Start (or Open All) on the selection. |
| **Cancel** | Ending the switcher without running anything. |

## 3. The shortcut

### 3.1 Default and registration

- **⌃⌥Tab** opens the switcher in chord mode with the selection on the next group (§4.2).
  **⌃⌥⇧Tab** opens it with the selection on the previous group (the last one in the list when no
  group is current).
- Both are registered with Carbon's `RegisterEventHotKey`, as the existing hot keys are
  (`CybokronDockGroups/Shortcuts/CarbonHotKeys.swift`), under a **new signature `"CDGw"`**
  (`GroupHotKeys.signature` is `"CDGr"`, `groupSignature` is `"CDGs"`,
  `DockGroupsCore/Shortcuts/GroupHotKeys.swift:21-24`), so the switcher's keys are registered and let
  go without touching the other two sets (spec §2.5 of the shortcuts spec).
- The one `GroupHotKeyRegistrar` keeps owning `system.onPress` (`GroupHotKeys.swift:84-121`): it
  grows a third set, `applySwitcher(enabled:)`, and `handlePress` routes `"CDGw"` to a new
  `onSwitcher: (SwitcherKey) -> Void` (`.forward` / `.backward`). `suspend()` lets go of `"CDGw"`
  too (`GroupHotKeys.swift:152-157`) and `resume()` brings it back, so the shortcut recorder keeps
  receiving every key.
- No `kEventHotKeyExclusive` (K-6 of the shortcuts spec): another app's global hot key on ⌃⌥Tab
  still fires too.
- Hot keys don't repeat (spike §3), so holding Tab gives one step; each new Tab press while ⌃⌥ is
  held is a new hot key press and moves one row.

### 3.2 Conflict detection (before registering)

Checked at launch, when the setting changes, and whenever the number/group shortcut plan is made
again (the same moments `GlobalShortcutMonitor` re-plans):

| # | Check | Result | Status text |
| --- | --- | --- | --- |
| W1 | ⌃⌥Tab (or ⌃⌥⇧Tab) is an **enabled** macOS symbolic hot key (`SystemShortcuts`, `CopySymbolicHotKeys`, Carbon modifier bits; spike §1) | that key isn't registered | reuse `core.shortcut.status.system` ("Off: macOS uses these keys …") |
| W2 | `RegisterEventHotKey` returns anything but `noErr` | that key isn't registered | reuse `core.shortcut.status.unavailable` ("Off: macOS didn't accept these keys (error %@) …") |
| W3 | A group shortcut or a number shortcut uses the same keys | **cannot happen**: rule K2 refuses Tab in group shortcuts, number shortcuts are digits | — (asserted by a test, §9.1) |

- W1 must be checked by us because a conflicting registration **succeeds** (spike §2): macOS's own
  action and ours would both run.
- An app's own menu shortcut ⌃⌥Tab (an IDE, a terminal) can't be read without Accessibility
  (shortcuts spec R2). It's the residual risk of every hot key the app takes; the Settings footer
  says the app in front doesn't receive ⌃⌥Tab (§8, key 9). On this Mac
  (`defaults read com.apple.symbolichotkeys`) no symbolic hot key uses ⌃⌥Tab; whether common apps
  (Xcode, VS Code, Terminal, iTerm2, browsers) bind ⌃⌥Tab is **to be verified** in the manual gates.
- If ⌃⌥Tab fails, ⌃⌥⇧Tab isn't registered either (all or none for the pair): the switcher's keys are
  one feature, and a lone backward key would be confusing.

### 3.3 When registration fails: "Show Groups"

- The menu bar menu always has **Show Groups** (after the groups section, before Settings). With
  the shortcut on and registered, the item shows "⌃⌥Tab" as its key hint (tooltip, not a key
  equivalent, for the same reason as the group shortcuts: `StatusBarController.swift:171-224`
  alternates).
- When the shortcut is off or registration failed, **Show Groups is the only way** to open the
  switcher. The reason is shown in two places, never in an alert (as shortcut statuses,
  shortcuts spec §1.5): Settings → Shortcuts & Siri → **Group Switcher** status line, and the
  Show Groups item's tooltip (the same status text).
- Show Groups opens the switcher in **click mode** (§4.3).
- With no active group, Show Groups is disabled and the hot key does nothing (§6).

### 3.4 No fallback to event monitors

Unlike the number shortcuts (`GlobalShortcutMode.eventMonitors`, `GroupHotKeys.swift:64-74`), the
switcher **never** falls back to a global `keyDown` monitor, which needs Accessibility. A failed
registration is shown (§3.3) and the menu item remains. This keeps the switcher at "no permission"
(K-5 of the shortcuts spec).

## 4. The overlay (HUD)

### 4.1 Panel

- A new `SwitcherPanel: NSPanel`, built like `PopupPanel` (`Popup/PopupPanel.swift:10-37`):
  borderless, `.nonactivatingPanel`, `isFloatingPanel`, `hidesOnDeactivate = false`,
  `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]`,
  `canBecomeKey = true`, `canBecomeMain = false`, frosted background as the popup's option.
  Level: above the popup (`.popUpMenu` or `.modalPanel`; to be decided in slice 1 so it shows over a
  full-screen app, §11 S5).
- It **becomes key without activating the app** (`makeKeyAndOrderFront`, `becomesKeyOnlyIfNeeded =
  false`), so it receives Esc, Return, arrows, digits and modifier changes while the app the user
  was in stays frontmost. That a non-activating panel becomes key and receives `flagsChanged` this
  way while another app is active is how `PopupPanel` gets Escape today; for `flagsChanged` it is
  **to be verified** in slice 1.
- **Placement:** centred on the screen that contains the mouse pointer (`NSEvent.mouseLocation`),
  in that screen's `visibleFrame`. The focused window's screen would be better but can't be read
  without Accessibility. Whether `NSScreen.main` reports the screen of another app's key window is
  **to be verified**; if it does, it's preferred over the pointer.
- Opening the switcher closes an open group popup first; while the switcher is open, the popup's
  shortcuts don't open a popup (§4.5).

### 4.2 Content and order

- **Rows:** every group in `store.groups`, which never contains archived groups
  (`GroupShortcutPlanner`'s note, `GlobalShortcutMonitor.swift:25-27`), **in that order** — the
  order of the menu bar menu, the popup list and the number shortcuts. Standalone groups are
  listed (Start works for them as from the menu).
- **A row:** the group's emoji (or its tile image when it has no emoji, `actions.tileImage`), its
  name (one line, truncated in the middle), and on the trailing side its quick-select digit 1–9 for
  the first nine rows (the digit's key name from `KeyNames`, as the menu shows number shortcuts).
- **Current group:** marked with a check mark and "Current" (key 3), and announced as such to
  VoiceOver.
- **Detail line** under the list: the selection's `SwitchingOffer.start(group, current:).help`
  (`Switching/SwitchingOffer.swift:27`), the existing text that says which group's apps will be
  hidden or quit. No new key: it's what the menu's Start tooltip says
  (`StatusBarController.swift:431`).
- **Hint line** at the bottom: key 4 (chord mode) or key 5 (click mode).
- **Layout:** a **vertical list**, at most 12 rows visible; with more groups the list scrolls to
  keep the selection visible. A vertical list was chosen over a ⌘Tab-like row of icons because
  names matter (several groups share emoji) and because "next" (Tab, ↓) and "previous" (⇧Tab, ↑)
  don't flip in right-to-left languages.
- **Right-to-left (ar, fa):** rows mirror with the layout direction (emoji and name on the right,
  digit on the left); Tab still moves down. Digits are shown as the physical key's name (Western
  digits, as `KeyNames` names number shortcuts today), not localized numerals, because they are
  keys to press.
- **Initial selection** (chord mode, ⌃⌥Tab): the **previous group** (`ContextSession`'s history, the
  group started before the current one) if it's still active; otherwise the row after the current
  group; otherwise the first row. So a quick ⌃⌥Tab tap returns to the previous group, like ⌘Tab.
  ⌃⌥⇧Tab: the row before the current group, or the last row. Click mode: the current group's row,
  or the first row.

### 4.3 Click mode

Opened by Show Groups (§3.3) or by the quit guard (§4.4). No keys are held, so nothing commits on
release: **Return** or a **click** on a row commits Start; **⌥Return**, **⌘Return** (⌘ or ⌥ held)
or **⌥-click** commits Open All (the menu's ⌥ alternate, `StatusBarController.swift:391-404`); **Esc**, a click outside the
panel, or the panel losing key status cancels. ↑/↓/Tab/⇧Tab and 1–9 move the selection; a digit
selects and does **not** commit (one Return confirms).

### 4.4 Quick-tap quit guard

A quick ⌃⌥Tab tap commits before anyone could read the panel. Start from the switcher runs as the
user's click (`TransitionTrigger.userAction`, §5), which applies "Quit the previous group's apps"
without asking (`TransitionPlanner.swift:26-28`). So:

- *As built:* the guard is a **highlight, not a confirmation dialog**: the panel stays open (click
  mode), the detail line turns into a warning (triangle icon, semibold, warning colour) and the next
  Return or click commits at once. It holds once per opening.
- If the commit happens **less than 0.4 s after the panel appeared** and the selection's Start
  **would quit apps** (`group.switching` says "Quit the previous group's apps" and a group is
  current, i.e. `SwitchingOffer.start(...).switching` quits), the switcher **does not start**: it
  stays open in click mode with the detail line and key 7 ("This group quits apps. Press Return or
  click to start it."). Return/click then commits.
- Hiding settings (the default) are not affected: a quick tap starts the previous group at once.
- 0.4 s is the registrar's debounce interval (`GroupHotKeyRegistrar.repeatInterval`) reused as
  "too fast to have read it"; the value is decision S2.

### 4.5 What else happens while it's open

- `"CDGr"` presses (⌃⌥1…9 with the default number modifiers) select the row of that digit instead
  of toggling a popup; with other number modifiers, ⌃⌥ + digit reaches the panel as a key and does
  the same.
- `"CDGs"` presses (a group's own shortcut) are **ignored** while the switcher is open (logged,
  handled = true), so a stray chord can't start a second action under the HUD.
- The shortcut recorder can't be active at the same time: opening the recorder cancels the switcher,
  and the recorder suspends `"CDGw"` (§3.1).

## 5. Interaction

### 5.1 Chord mode

| Input | Effect |
| --- | --- |
| ⌃⌥Tab (hot key) | open, selection per §4.2; when open: next row (wraps from last to first) |
| ⌃⌥⇧Tab (hot key) / ⇧Tab while open | previous row (wraps) |
| ↓ / ↑ while open | next / previous (no wrap) |
| 1–9 while open | select that row (does not commit; release commits) |
| Mouse: hover | no change (a moving pointer must not change what release starts) |
| Mouse: click on a row | commit Start on that row at once (⌥-click: Open All) |
| **Release of ⌃ or ⌥** (either one) | **commit Start** on the selection, unless the quick-tap guard holds (§4.4) |
| **⌘ held at the moment of release** | **commit Open All** instead of Start (§11 S3) |
| Esc | cancel (nothing runs); the panel closes even though ⌃⌥ is still held |
| Panel loses key status, screen locks, Mac sleeps, displays sleep, fast user switch, display configuration changes, the group list changes (a group added, deleted, archived, renamed counts as changed) | cancel |
| No input while ⌃⌥ held | nothing: **no inactivity timeout** (§11 S4) |

**Detecting the release.** The panel, being key, receives `flagsChanged`; release = ⌃ or ⌥ is no
longer held (the first of the two to go up commits). As a guard against a missed event (the panel not becoming key, Secure
Event Input in another app), while the switcher is open in chord mode the modifier state is also
read every 50 ms from `CGEventSource.flagsState(.combinedSessionState)` — which reads state, needs
no permission and posts nothing; that it needs no permission and works under Secure Event Input is
**to be verified** in slice 2. The timer runs only while the switcher is open. If neither source can
be read (not expected), the switcher **cancels** rather than commits (§7).

### 5.2 Commit

- **Start:** `switcher.start(id, trigger: .userAction)`, the same call as the menu's Start
  (`App/AppDelegate.swift:636-645`). Everything Start does applies unchanged:
  protected apps are never hidden or quit; "Quit the previous group's apps" quits without asking
  (as a click) and, with **Ask for authentication before quitting apps** on, asks for Touch ID or
  the password first (`TransitionTrigger.canAuthenticate`, `TransitionPlanner.swift:34`); launch
  options and approved launch actions run (`LaunchSource.userAction.isUserPresent`,
  `LaunchActions/LaunchSource.swift:44`); a Start of the current group within 3 s does nothing
  (`ContextSession.isRepeatedStart`); the session clock opens a session (`session-clock.md` D11).
  Problems are reported by `LaunchReportPresenter`.
- **Open All:** `openAll(group, source: .userAction)` (`AppDelegate.swift:569`), as the menu's ⌥
  item. It never hides or quits anything.
- The panel is closed **before** the action starts, so the authentication prompt and launched apps
  aren't covered by it.
- **Finish isn't offered.** Committing the current group's row runs Start (it opens what isn't open
  yet), as the menu's ⌃⌥ alternate does (`StatusBarController.swift:420-433`).

## 6. Security and invariants

- **SW-1 Only the user.** The switcher opens only from a Carbon `kEventHotKeyPressed` of `"CDGw"`
  or from a click on Show Groups, and commits only from a key, modifier release or click in the
  panel. There is **no** link route, CLI command, App Intent, Focus filter parameter, trigger action
  or standalone-agent message that opens it, moves its selection or commits it. A test enumerates
  those surfaces (§9.1).
- **SW-2 Same rules as a click.** Its Start is `TransitionTrigger.userAction` and its Open All is
  `LaunchSource.userAction`: nothing it does is new capability (K-4 of the shortcuts spec).
  Protected apps, the quit authentication setting and launch-action approvals apply as for a click.
  **Automation never quits** is untouched: the switcher isn't automation, and no automatic path
  reaches it.
- **SW-3 Never closes anything by itself.** Cancel, timeout-free waiting, losing key status, lock,
  sleep and errors never run Start, Finish, quit, hide or close.
- **SW-4 No permission.** Carbon hot keys, a non-activating key panel and a modifier-state read: no
  Accessibility, no Input Monitoring, no event tap, no `PushSymbolicHotKeyMode`.
- **SW-5 No data.** Nothing is stored besides one preference (`switcherEnabled`, decoded leniently:
  only a boolean; a crafted value falls back to the default, security rule 5). No new file, no log
  of group names (IDs at `.private` only), Diagnostics gets one line `Group switcher: on/off,
  registered/failed(<status>)`.
- **SW-6 Backups.** The preference is a display/keyboard setting and is imported as is (like
  `showsSessionTimeInMenuBar`); it can't make anything run.

## 7. Fail-closed rules

- **Registration fails** → the shortcut doesn't work, the status says why (§3.2, §3.3), Show Groups
  stays. Never silently swallowed: the registrar records the status and `GlobalShortcutMonitor`
  publishes it.
- **No active group** → the hot key does nothing (logged at `.debug`, handled = true so the key
  isn't passed on as a half action) and the panel doesn't open; Show Groups is disabled.
- **Exactly one group** → the panel opens (so the user sees why nothing changes) with that group
  selected; release starts it (Start of the current group = opens what isn't open).
- **The selection's group disappears** while open (deleted, archived by another window, backup
  restore) → cancel; nothing runs.
- **Modifier state unknown** → cancel, never commit (§5.1).
- **A Start already running** (`ContextSwitcher.oneAtATime`) → the commit waits its turn as a
  click does; the panel is already closed.
- **Release while an alert or authentication prompt of the app is showing** → cancel (the app is
  already asking the user something).

## 8. Texts and translation budget

Budget **≤ 12** new keys. Prefixes: `switcher.`, `settings.switcher.`.

| # | Key | English |
| --- | --- | --- |
| 1 | `switcher.menu.showGroups` | Show Groups |
| 2 | `switcher.hud.label` | Groups (VoiceOver label of the panel) |
| 3 | `switcher.hud.current` | Current |
| 4 | `switcher.hud.hint.chord` | Release to start · Hold ⌘ to open all · Esc to cancel |
| 5 | `switcher.hud.hint.click` | Return or click to start · ⌥ to open all · Esc to cancel |
| 6 | `switcher.hud.selected` | %1$@, %2$d of %3$d (VoiceOver announcement of the selection) |
| 7 | `switcher.hud.quitGuard` | This group quits apps. Press Return or click to start it. |
| 8 | `settings.switcher.header` | Group Switcher |
| 9 | `settings.switcher.toggle` | Show Groups with %@ |
| 10 | `settings.switcher.footer` | Hold %1$@ and press Tab to go through your groups, ⇧Tab to go back; release to start the group. Works in every app without Accessibility access. The app in front doesn't receive %2$@. |
| 11 | `settings.switcher.status.on` | Works in every app while Cybokron Dock Groups is running. |

**11 new keys × 25 translations** (26 languages incl. English), under 12. Reused, not new:
`core.shortcut.status.system`, `core.shortcut.status.unavailable` (status reasons and the Show
Groups tooltip), `popup.switching.start` / the Open All title, `SwitchingOffer.help` texts (detail
line), the menu bar ⌥ "Open All in …" text if a hint is needed. Key glyphs (⌃⌥Tab) are formatted
from `KeyNames`, not translated. Whether each reused key's wording fits its new place is **to be
verified** in slice 3; a misfit costs one key (budget leaves one).

`awaitingTranslation`: slices 1–2 add their English keys and the two prefixes to
`LocalizationTests.awaitingTranslation` and to the "English only for now" section of
`docs/l10n-keys.md`; slice 3 translates them (one Haiku call per language, reviewed), empties the
list, updates the key count (1218 + 11 = 1229 if only this feature lands; 1229 + 7 with the power
source trigger). No release with a non-empty list.

## 9. Test plan

### 9.1 Unit tests (`Tests/DockGroupsCoreTests`, swift-testing, fake registrar, fake clock)

The switcher's logic lives in a pure Core type `GroupSwitcherState` (new,
`DockGroupsCore/Switching/GroupSwitcher.swift`): rows, selection, mode, events in, an outcome out
(`.none`, `.start(id)`, `.openAll(id)`, `.cancel`, `.guardQuit`).

- **Order:** rows equal `store.groups` order; archived groups never appear; standalone groups
  appear; digits 1–9 map to the first nine rows and match `GroupShortcuts.group(forDigit:)`.
- **Initial selection:** previous group; previous archived/deleted → after current; no current →
  first; ⌃⌥⇧Tab → before current / last; click mode → current / first; one group.
- **Cycle:** Tab wraps last→first, ⇧Tab wraps first→last, ↑/↓ don't wrap, digits beyond the row
  count are ignored, a digit doesn't commit in click mode.
- **Commit and cancel:** release → `.start`; release with ⌘ → `.openAll`; ⌥-click → `.openAll`;
  Esc, lost key status, lock, sleep, display change, list change, selected group gone, unknown
  modifier state → `.cancel`; no outcome ever is `.finish`, `.quit`, `.hide`.
- **Quit guard:** release at 0.39 s with a quitting plan → `.guardQuit` (stays open, click mode);
  at 0.4 s → `.start`; at 0.1 s with a hiding plan → `.start`; no current group → `.start`.
- **No inactivity timeout:** advancing the fake clock by an hour with ⌃⌥ held yields no outcome.
- **Registration (fake `HotKeyRegistering`):** `"CDGw"` registered for Tab and ⇧Tab with ⌃⌥ bits;
  W1 (symbolic hot key enabled) → not registered, status `.system`; W2 failure of either key → both
  unregistered, status `.unavailable(status)`; `suspend()` lets go of `"CDGw"`, `resume()` restores
  it; applying the number or group sets never unregisters `"CDGw"` and vice versa; `"CDGr"` press
  while open → selection, not popup; `"CDGs"` press while open → ignored.
- **W3:** every combination accepted by K1–K6 differs from ⌃⌥Tab and ⌃⌥⇧Tab (Tab is refused by
  K2); number hot keys never include Tab.
- **userAction gate:** the commit calls `start(_, trigger: .userAction)` / `openAll(_, source:
  .userAction)` only; a test enumerates `URLCommand` / `LinkCommand` cases (`Commands/URLCommand.swift:218`), App Intents' parameters, `TriggerAction`
  cases, CLI commands and agent messages and asserts none can open or drive the switcher.
- **Preference:** `switcherEnabled` decodes leniently (missing → default, non-boolean → default),
  backup round trip.
- `LocalizationTests` covers the new keys in 26 languages once slice 3 lands.

### 9.2 Manual gates (add to `10_MANUEL_TEST_KAPILARI.md` as "v0.23.0 — Group switcher")

- [ ] Installed `/Applications` copy, no Accessibility granted: ⌃⌥Tab in Safari, Terminal (Secure
      Keyboard Entry on and off), Xcode, with a password field focused (Secure Event Input):
      panel appears, Tab moves, release starts, the front app didn't receive ⌃⌥Tab.
- [ ] Release detection: release ⌃ first, then ⌥ first; release while the pointer is outside the
      panel; quick tap → previous group starts (hiding setting).
- [ ] Quick tap on a group set to "Quit the previous group's apps" → panel stays with the guard
      line; Return starts and quits; with quit authentication on, Touch ID is asked after the panel
      closed.
- [ ] ⌘ held at release → Open All, nothing hidden.
- [ ] Esc with ⌃⌥ still held → panel closes, nothing runs; releasing afterwards does nothing.
- [ ] **Full-screen app** in front (Safari full screen, a full-screen game if available): panel
      shows over it on that Space; after Start the group's apps come forward (macOS may switch
      Space — note what happens).
- [ ] **Two displays**: pointer on the second display → panel there; move the pointer while open →
      panel stays; disconnect a display while open → cancel.
- [ ] Lock (⌃⌘Q) and `pmset sleepnow` while open → cancel, nothing runs after unlock/wake.
- [ ] Turn on a macOS shortcut ⌃⌥Tab (System Settings → Keyboard → Keyboard Shortcuts, e.g.
      reassign "Move focus to next window") → status "Off: macOS uses these keys", Show Groups
      still works; turn it off → registered again without relaunch (when the list is read again).
- [ ] Another app registering ⌃⌥Tab (any hot key utility) → note whether both fire (hot keys aren't
      exclusive).
- [ ] VoiceOver: panel announced, selection announced on each Tab, Current announced.
- [ ] 26 languages: Settings footer and hints fit (de, ru, el, hu); ar and fa mirrored, Tab still
      moves down.
- [ ] Downgrade to 0.22.0: the `switcherEnabled` preference is ignored without errors.

## 10. Slices

One PR per slice, Conventional Commits, `scripts/test.sh` green, `xcodegen generate` when files are
added. Slices 1–2 merge behind `awaitingTranslation` and are **released only with slice 3**.

| # | Slice | Size | Content | Visible |
| --- | --- | --- | --- | --- |
| 1 | `feat: group switcher panel` (skeleton + HUD) | M | Core `GroupSwitcherState` (order, selection, cycle, click mode, quit guard, outcomes) + tests; App `SwitcherPanel` + SwiftUI list, RTL, VoiceOver; **Show Groups** menu item opening click mode; commit through the existing `start`/`openAll`; cancel paths (lock, sleep, display change, list change). Verifies key panel + `flagsChanged` (§4.1). | Yes (menu only) |
| 2 | `feat: ⌃⌥Tab opens the group switcher` (binding + shortcut) | M | `"CDGw"` set in `GroupHotKeyRegistrar` (apply/suspend/resume, W1–W2 statuses), `GlobalShortcutMonitor` publishing the status, chord mode (release detection, `flagsState` guard, ⌘ = Open All), `"CDGr"`/`"CDGs"` routing while open, `switcherEnabled` preference, Settings → Shortcuts & Siri → Group Switcher (toggle, status, footer), Show Groups tooltip, Diagnostics line. Tests §9.1 (registration, gate). | Yes |
| 3 | `feat: translate the group switcher` + docs | S | 11 keys × 25 languages, `awaitingTranslation` back to `[]`, `docs/l10n-keys.md`, README (Keyboard section), SECURITY.md (no permission), CHANGELOG, manual gates. | — |

Then (with the power source trigger) `build: version 0.23.0` (`project.yml`, `scripts/build-app.sh`,
`project.pbxproj`, build 2300).

**Effort:** M overall, about 4 working sessions (slice 1: 1.5, slice 2: 1.5–2, slice 3: 0.5) plus
translation review and the manual gates (≈ 1 session, needs a second display and a full-screen app).

## 11. DECISIONS

Proposed defaults, not yet decided by the user.

| # | Question | Proposed default | Alternatives | Why |
| --- | --- | --- | --- | --- |
| S1 | Which shortcut, on by default? | **⌃⌥Tab** (forward) + **⌃⌥⇧Tab** (back), **on by default**, one toggle in Settings → Shortcuts & Siri. | ⌥Tab (FlashSpace's; taken by many window switchers and types nothing, but ⌥ alone is K1-forbidden for group shortcuts); off by default (safer for apps that bind ⌃⌥Tab, hurts discovery) | Same ⌃⌥ family as the number shortcuts (on by default since I6, ⌃⌥1…9), so one chord to learn; no macOS symbolic hot key uses it on this Mac; W1 turns it off if macOS ever does. |
| S2 | Release starts, or an explicit confirm? | **Release = Start** (`.userAction`), with the **quick-tap quit guard**: a release < **0.4 s** after the panel appeared whose Start would quit apps keeps the panel open in click mode and needs Return/click. | (a) Release only selects; Return confirms (slower, unlike ⌘Tab); (b) Start as `.shortcut`, asking before quitting with the link alert (consistent with group shortcuts' Decision 1, but a second dialog after an explicit choice) | The panel shows the group and what Start will hide or quit (`SwitchingOffer.help`), which answers the reason behind Decision 1 of the shortcuts spec ("doesn't show what it does"); the guard covers the one case where it couldn't be read. Touch ID still applies when that setting is on. |
| S3 | How to Open All instead of Start? | **⌘ held at release** in chord mode; **⌥Return / ⌥-click** in click mode and for mouse clicks. | ⌥ at release, as the brief wrote — **not possible**: ⌥ is part of the ⌃⌥ chord and always held; a separate key (O) | ⌘ is the only modifier left free by ⌃⌥ and ⇧ (back); ⌥ keeps its menu meaning wherever no chord is held. |
| S4 | Close after inactivity (e.g. 2 s)? | **No timeout.** It stays while ⌃⌥ are held; Esc, release, losing key status, lock, sleep, display or list change end it. Click mode likewise waits. | Close after 2 s (cancel), or start after 2 s | A timer that starts would act without a choice (against SW-3); one that cancels would discard a choice being made while the keys are visibly held. Nothing runs and nothing is costly while it's open (the 50 ms modifier read runs only then). |
| S5 | Full-screen apps | **Show over the full-screen Space** (`.canJoinAllSpaces` + `.fullScreenAuxiliary`, as the popup) at a level above full-screen windows; Start then behaves as from the menu (macOS may leave the full-screen Space to show the group's apps). | Don't open over full screen (refuse, with a beep) | Users switch context from full-screen apps too; leaving the Space is macOS's normal reaction to activating another app. Level and behavior **to be verified** (manual gate). |
| S6 | Can the user change the keys? | **Not in 0.23.0:** fixed ⌃⌥Tab/⌃⌥⇧Tab with on/off. A recorder for it can come later through the existing `ShortcutRecording` and K rules (Tab would need a K2 exception for this one shortcut). | Recorder now | YAGNI: the K rules forbid Tab today; an exception needs its own review. Off + Show Groups covers users whose app needs ⌃⌥Tab. |

Decided 2026-12-02: S1–S6 accepted as proposed, with these changes — Open All is Command held at release (S3; Option is already held by the chord), a fast tap shows the confirmation instead of starting a group that would quit apps (S2), and the switcher is `.userAction` like a menu click, so approved launch actions run (S3).

## 12. Risks

- **Taking ⌃⌥Tab from the front app** (an IDE or terminal binding). Mitigations: Settings footer,
  README, the toggle; W1 only catches macOS's own shortcuts. Residual, like every hot key.
- **Modifier release missed** (panel not key, Secure Event Input): the 50 ms `flagsState` guard;
  if both fail, cancel. Worst case is "nothing happened", never a wrong Start. **To be verified.**
- **Quick tap quits apps**: covered by the quit guard for "quit" settings; with hiding settings a
  quick tap hides the current group's apps — the documented ⌘Tab-like behavior.
- **Launch actions:** a switcher Start is `userAction`, so approved launch actions run on release
  (as from a click). They need their per-Mac approval anyway (`launch-action-approvals.md`); worth
  stating in the README.
- **Full screen and Spaces:** panel level and Space behavior differ between macOS versions; manual
  gate on macOS 26.
- **Many groups:** the list scrolls past 12 rows; digits cover only the first nine (same as the
  number shortcuts).
- **26 languages:** long footer (de, ru, el, hu), RTL mirroring (ar, fa).

## Documents to update

- `docs/design/feature-ideas-2026-12.md` §2 item 4 says "Start/Open on release"; this design uses
  release = Start and ⌘-release = Open All (S3). The brief's "⌥ = Open All" can't work with a ⌃⌥
  chord; note on acceptance.
- `docs/design/group-shortcuts-and-templates-spec.md` §2.5 (third signature `"CDGw"` in the one
  registrar; `suspend`/`resume` cover it), §4.2 K-5/K-6 (the switcher follows them), §1.5 (status
  texts reused by the switcher).
- `docs/design/context-switching-spec.md` §2.5 table and `TransitionTrigger.userAction`'s doc
  comment (`TransitionPlanner.swift:6`) and `LaunchSource.userAction`'s
  (`LaunchActions/LaunchSource.swift:11`): "the user's click" now also covers a commit in the group
  switcher.
- `docs/design/session-clock.md` §5.3 lists "keyboard shortcuts" among paths that get no clock
  control: the switcher gets none either (no limit on Start from the switcher); D11 applies.
- `README.md` (Keyboard shortcuts), `SECURITY.md` (no new permission), `CHANGELOG.md`,
  `docs/l10n-keys.md` (11 keys).
- Project notes outside the repo: `06_GUVENLIK.md` "Entitlements ve TCC" (global shortcuts listed
  under optional Accessibility: the switcher never uses it), `10_MANUEL_TEST_KAPILARI.md` (§9.2).
