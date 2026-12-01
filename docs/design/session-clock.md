# Design: Session clock (0.22.0)

- **Status:** implemented in slices 1–5 (2026-12-01). The decisions in §9 were built as written
  there, with the changes noted "as built" in §3.1 and D3.
- **Baseline:** `main` at `c575b39` (version 0.21.1, `project.yml` `MARKETING_VERSION: "0.21.1"`),
  2624 `@Test` occurrences under `Tests/`, 1182 `en.lproj` keys, 26 `*.lproj` folders,
  `LocalizationTests.awaitingTranslation` empty.
- **Roadmap item:** `docs/design/feature-ideas-2026-12.md` §2 item 2 ("Session clock", S/M, no
  permission) and §3 (release 0.22.0). Revision §4.2 merged the old items 2–4 into this one core.
- **Builds on:** Start/Finish and the current group (`docs/design/context-switching-spec.md`,
  `DockGroupsCore/Switching/ContextSession.swift`), the trigger notice
  (`docs/design/triggers-spec.md` §1.7, §1.10, `CybokronDockGroups/Triggers/TriggerNoticePanel.swift`)
  and the Local Suggestions storage and consent pattern (`docs/design/local-suggestions.md` §2.2–§2.4,
  `DockGroupsCore/Persistence/SuggestionStatePersistence.swift`).
- Paths are relative to `Sources/` unless they start with `Tests/`, `docs/` or name a root file.
  `file:line` references are at `c575b39`.

---

## 1. Problem and scope

Start makes a group current (`ContextSession.didStart`, `ContextSession.swift:44`), but after the
click nothing on screen says which group is current or for how long, unless the user opens the menu
(`StatusBarController.addCurrentGroupSection`, `MenuBar/StatusBarController.swift:194`). Users who
work in blocks ("write for 50 minutes") have to keep a separate timer, and nothing tells them
afterwards how much time went to each group.

**One core, three surfaces.** All three read the same state: the current group and the moment its
session started.

| Surface | What the user gets | Default |
|---|---|---|
| (a) Menu bar label | The current group's emoji in the menu bar item; optionally emoji + elapsed time | Emoji, no time |
| (b) Time limit | An optional limit on the current session ("Writing, 50 minutes"). When it's reached a notice **offers** Finish | No limit |
| (c) Time per group | Local totals of Start→Finish time per group, by day, kept up to 90 days | **Off** |

**Out of scope, and never done by this feature:**

- **No automatic Finish.** Nothing in this feature calls `ContextSwitcher.finish`; only the user's
  click on Finish (in the notice or the existing menus) does.
- **No automatic quitting, hiding or closing** of any app or window.
- No telemetry, no network, no iCloud, no sync between Macs. The totals file never leaves this Mac
  and isn't part of backups.
- No new link, CLI command, Siri/Shortcuts intent, Focus filter parameter or trigger action (§5.3).
- No calendar export, no charts, no per-app time.

## 2. Core state

### 2.1 Current session (memory only)

`ContextSession` already holds `current` (`ContextSession.swift:20`), `startedAt` (`:24`, a wall
`Date`) and `startTrigger` (`:26`), memory only, empty at each launch (`:8-9`). The session clock
does **not** change that rule: when the app quits, the session is forgotten, and after a relaunch no
group is current until one is started (D6).

New, memory only, owned by a Core type `SessionClock` (`DockGroupsCore/SessionClock/`, new):

```swift
struct ClockSession {
    let token: UUID            // new for every didStart; a stale notice or click compares it
    let groupID: DockGroup.ID
    let startedAwake: SuspendingClock.Instant   // elapsed and limit are measured on this clock
    let startedWall: Date                       // only for day attribution and "started at" text
    var limit: Duration?       // nil = no time limit
    var limitEnd: SuspendingClock.Instant?      // startedAwake + limit, moved by "5 More Minutes"
    var noticeState: NoticeState                // .none / .due / .shown / .deferred(reason) / .answered
    var openSegment: Segment?  // §2.3, only while surface (c) is on
}
```

- A clock session **begins** at `ContextSession.didStart` (`ContextSwitcher.swift:116`) and **ends**
  at `didFinish` of the current group (`:159`), at `prune` dropping it (deleted or archived group,
  `ContextSwitcher.swift:69` → `ContextSession.swift:66`), at another group's Start, and at app quit.
- Starting the current group again within `ContextSession.repeatInterval` (3 s) does nothing, as
  today. Starting it again later is a new Start: the old session ends (its time is recorded) and a
  new one begins with no limit.
- When Finish shows the previous group again, that group becomes current with `startedAt == nil`
  (`ContextSession.swift:24`, `:60-62`). It has **no clock session**: the label shows its emoji
  without a time, no limit, nothing is counted for it (D11).
- To observe a Start reliably (a same-group restart doesn't change `current`), `ContextSession`
  gets one memory-only field, `sessionToken: UUID?`, set in `didStart` and cleared with `startedAt`.
  No other change to `ContextSession` or `ContextSwitcher`.

**Elapsed and limit use `SuspendingClock`**, which by its documentation doesn't advance while the
system is asleep, and isn't affected by changes to the wall clock or time zone. The label, the limit
and the totals therefore agree: "50 minutes" means the label reaches 0:50 (D4). Whether
`SuspendingClock` stands still across real sleep on both Apple Silicon and Intel Macs is
**to be verified** (manual gate §7.2 with `pmset sleepnow`).

### 2.2 Totals file: `session-times.json` (only while surface (c) is on)

Location `JSONFileSupport.directoryURL` (`~/Library/Application Support/Cybokron/DockGroups/`),
written with `JSONFileSupport.write` (atomic, pretty-printed, sorted keys), read leniently, with a
`JSONFileSessionTimesPersistence` that mirrors `JSONFileSuggestionStatePersistence`
(`loadTimes`, `saveTimes`, `deleteTimes`, `preserveUnreadableTimes`).

```json
{
  "formatVersion": 1,
  "days": {
    "2026-12-01": {
      "6F1C…-UUID": { "seconds": 3000 },
      "A92B…-UUID": { "seconds": 1260, "unknown": true }
    }
  }
}
```

- **Meaning:** `seconds` is the sum of the *counted* awake time of Start→Finish sessions of that
  group on that local calendar day. Nothing else is counted: not time a group was current because
  Finish showed it again, not Open All, not popup use, not app usage.
- `unknown: true` (written only when true) marks that some time of that group on that day couldn't
  be attributed safely and was **left out** (§2.3, §5.1). It's never a number.
- Keys: day `yyyy-MM-dd` in the local calendar at the time the segment closed (same format as
  `SuggestionState.lastActiveDay`); group by `DockGroup.ID` (UUID), never by name (D9).
- **Bounds, enforced on load and on save:** at most 90 day keys (D5); `seconds` an integer
  `0 … 90_000` per group and day (25 h, the longest DST day); the sum of a day over all groups also
  `≤ 90_000` (only one group is current at a time). A value out of range, negative, non-integer or
  of the wrong type is dropped (the entry is ignored, not clamped). Unknown fields are ignored and
  not written back (security rule 5, `06_GUVENLIK.md`).
- **Day pruning:** at launch and before every save, days older than 90 local calendar days before
  today are removed; so are day keys in the future by more than one day (clock moved back, crafted
  file). Groups that no longer exist (neither active nor archived) are removed from every day.
- **Version:** a newer `formatVersion` → the file is neither used nor overwritten; surface (c)
  records nothing and Settings says "Time per group was saved by a newer version" (fail closed). An
  unreadable file is moved aside (`JSONFileSupport.moveAside`) and totals start empty, as Most Used
  does.
- **Not in backups, not read by standalone agents, not read by the CLI.**

### 2.3 Counting: segments

While surface (c) is on and a clock session exists, time is counted in **segments**. A segment has
`(awakeStart, wallStart, dayKey, timeZone)` and is closed — its seconds added to `days[dayKey][group]`
— at Finish / another Start / prune / quit, at `NSWorkspace.willSleepNotification`, at the local day
change (`NSCalendarDayChanged`), at `NSSystemClockDidChange` and `NSSystemTimeZoneDidChange` (the
same notifications `TriggerSources.swift:35` observes), and at the checkpoint interval (D10). A new
segment opens right after, except after willSleep (it opens at `didWakeNotification`).

At close: `awake = awakeEnd − awakeStart` (never negative: `SuspendingClock` is monotonic) and
`wall = wallEnd − wallStart`. The segment is **counted** only when all of these hold:

1. no clock or time zone change was observed inside it;
2. `wall ≥ awake − 60 s` (the wall clock didn't go back);
3. `wall ≤ awake + 60 s`, or a willSleep/didWake pair explains the difference (sleep);
4. `wallStart` and `wallEnd` fall on the same local calendar day (`dayKey`).

Otherwise its seconds are **not added**, and `unknown: true` is set on the day of `wallEnd` (the day
of `wallStart` too if it differs). Rules that follow:

- **Sleep:** not counted (segments close at willSleep, `SuspendingClock` doesn't advance). A wake
  without a prior willSleep is still correct for the duration; it's counted only if rule 4 holds.
- **Clock moved back or forward by the user or NTP:** the segment around it is unknown, never
  negative and never inflated.
- **DST:** the day key is the local calendar day; a segment never spans midnight (closed at day
  change), so the 23 h and 25 h days need no special case.
- **Time zone travel:** the segment closes at the change; each segment uses one zone.

## 3. Behavior

### 3.1 Menu bar label (surface a)

Today the item always shows the `square.grid.2x2` template symbol (`StatusBarController.swift:76-80`).

As built (slice 2): there is no three-way "Menu Bar Shows" picker but one toggle,
`PopupPreferences.showsSessionTimeInMenuBar` (Settings → Switching, "Show Time in the Menu Bar",
off by default). With no group current the item shows the symbol; with a current group it always
shows the group's emoji (never its name); with the toggle on and a clock session, the emoji and the
elapsed whole minutes, formatted by Foundation (`DateComponentsFormatter`, `.abbreviated`, units
`[.hour, .minute]`, e.g. `0m`, `12m`, `1h 5m`; never seconds, no translated strings of our own,
monospaced digits), refreshed once a minute at the next whole elapsed minute (tolerance 5 s) and
only while it shows time — otherwise no periodic timer runs for the label.

- When the limit's notice is due or waiting (§3.3), the label is unchanged; the menu's current-group
  section says it. The label never blinks or animates.
- The group name is **not** shown in the label (width; D1). The item's frame changes width, so the
  popup that hangs from it (`itemFrame`, `StatusBarController.swift:90`) is placed from the frame at
  the time it opens; to be verified in the manual gates.

### 3.2 Time limit (surface b)

- **Where it's set:** the current-group section of the menu bar menu gets **Time Limit ▸** with
  `No Time Limit`, `25 minutes`, `50 minutes`, `90 minutes`, `Custom…` (D2). The chosen item has a
  check mark; with a limit, a disabled line under Finish says "38 min left" (refreshed when the menu
  opens; no timer for it).
- **Custom…** opens a small sheet with a minutes field and a stepper, `5 … 480`; values outside are
  refused in the field (button disabled), never clamped silently.
- A limit is set only for the current group's live clock session, only by the user's click in this
  app's own menu or sheet. Choosing a limit counts from the session's start (a 50-minute limit set 10
  minutes after Start is due 40 minutes later). Choosing a limit already passed shows the notice at
  once.
- The limit belongs to that session only: it isn't saved, isn't a group setting, and disappears with
  the session (Finish, another Start, quit).

### 3.3 When the limit is reached

A one-shot wait on `SuspendingClock` until `limitEnd` (`Task.sleep(until:tolerance:clock:)`), no
polling. At `limitEnd`, if the session is still the same (`token`):

- If a notice **can be shown** (screen not locked, displays awake, session on console, see §5.2):
  a notice panel, built like the trigger notice (non-activating, never key, top right under the menu
  bar, VoiceOver announced; `TriggerNoticePanel.swift:4-15`):
  - Title: **Finish “Writing”?**
  - Detail: "The time you set is up. Nothing is finished or quit unless you choose Finish."
  - Buttons: **Finish** · **5 More Minutes** · **Ignore**.
- **Finish** runs the same Finish as the menu's Finish, as the user's click
  (`TransitionTrigger.userAction`): the group's own settings, protected apps and the quit
  authentication setting apply exactly as today. Before running, the `token` is compared; if the
  group isn't current any more or another session began, the click does nothing and the panel
  closes.
- **5 More Minutes:** the limit ends 5 minutes of awake time **from now** (`limitEnd = now + 5 min`,
  not the old `limitEnd + 5 min`); another notice comes at the new end (D3). Decided in slice 3: a
  notice shown late (after lock or display sleep) or answered late would otherwise be due again at
  once, as `limitEnd + 5 min` may already have passed.
- **Ignore:** closes the notice; the session goes on with no limit; the menu line says "Time was up
  at 10:50". Nothing else happens.
- **No answer:** the panel closes after 2 minutes (D10), the same as Ignore, and the menu line says
  "Time was up at 10:50". The panel never runs anything when it closes by itself.
- **One notice per limit end.** A notice is never repeated for the same `limitEnd`; only
  "5 More Minutes" (a new end) can bring another.
- Finish (from anywhere), another Start or quitting cancels the pending wait and closes a showing
  notice; their time is recorded as in §2.3.
- One notice panel at a time across the app: while a trigger notice is showing, the limit notice
  waits for it to close, and the other way round (to be verified against
  `TriggerCoordinator`'s queueing).

### 3.4 Lock, display sleep and sleep

- Elapsed time and the limit don't advance during system sleep (§2.1), so a limit can't run out
  *while the Mac sleeps*. It can run out while the screen is locked or the displays are asleep with
  the Mac awake, or in the moment the Mac goes to sleep.
- In that case the notice is **deferred** and shown **once** at the first moment it can be shown
  (unlock, display wake, session becoming active, `didWake`). Its detail then reads "Time was up at
  10:50, while the screen was locked." and the menu line keeps "Time was up at 10:50 (screen
  locked)". This is the catch-up idea of triggers (`triggers-spec.md` §1.10) without its 30-minute
  cut-off: nothing automatic follows a missed notice, so showing it late is harmless, and it's
  shown only once.
- If the group stopped being current before the notice could be shown, the deferred notice is
  dropped. Nothing else happens.
- Lock and display sleep **don't** pause the count (D4): the session is Start→Finish time while the
  Mac is awake.

## 4. Privacy and retention

- **Surface (c) is off by default** (D7). New preference `PopupPreferences.keepsSessionTimes`,
  decoded leniently: only `true` turns it on and it's encoded only when true (the
  `showsSuggestions` pattern, `PopupPreferences.swift:45`, `:214`, `:259`). A crafted or older
  `preferences.json` can't turn it on.
- **Turning it on** shows a one-time explanation (Turn On / Cancel; Cancel leaves it off): what is
  kept ("how long each group was started, per day, from Start to Finish, for 90 days"), where
  ("only on this Mac, in `session-times.json`"), what isn't ("no app names, no window titles, nothing
  about what you do in the group"), and that Clear History deletes it.
- **While off:** nothing is counted, no segment exists, `session-times.json` is **never created or
  written**. Turning it off stops counting at once (the open segment is dropped, not saved); the
  file is kept until Clear History (as Most Used keeps its history, `local-suggestions.md` D4).
- **Clear History…** (Settings → Most Used, `UsageStore.clearHistory`, `Store/UsageStore.swift:143`)
  also deletes `session-times.json` and drops the open segment; its confirmation message names it
  when the feature is on or the file exists. As built (slice 4) there is also a separate **Clear Time
  History…** (Settings → Switching) that deletes only `session-times.json`; the Most Used history is
  not changed.
- **Backups:** the file isn't exported; importing a backup sets `keepsSessionTimes = false`, as it
  does `showsSuggestions` (`SettingsBackup.swift:87`, `:172`). "Show Time in the Menu Bar" is a harmless display
  setting and is imported as is.
- **Diagnostics** (`DiagnosticsReport`, English only, `Diagnostics/DiagnosticsReport.swift:199` for
  the pattern): one line, `Session times: on/off (12 days, 4 groups)` plus `Menu bar shows: emoji`.
  No group names or IDs, no seconds, no dates (D8).
- **Logs:** counts and outcomes only ("closed segment: counted", "segment unknown: clock changed").
  Never group names; group IDs only at `.private`.
- **Agents, CLI, links, Siri, Focus, triggers** don't read the file or the session.
- **Retention:** 90 local calendar days, pruned at launch and before each save (D5).

## 5. Fail-closed rules and limits

### 5.1 Time that can't be known isn't counted

- A segment that fails any rule of §2.3 adds **nothing** and sets `unknown`; Settings shows the
  known total with "some time unknown" for that row. Time is never estimated, interpolated,
  carried to another day or made negative.
- The label's elapsed time comes from `SuspendingClock`, which wall clock changes don't affect, so
  the label never jumps back or forward with the clock. If the app can't read an instant (not
  expected), the label falls back to the emoji without time rather than showing a wrong time.
- A crash loses at most the open segment (up to the checkpoint interval, D10). A quit closes it
  normally.
- A newer-format or unreadable file: §2.2. Recording stops; it never overwrites a newer file.

### 5.2 A notice that can't be shown isn't swallowed

- "Can be shown" = screen not locked (`ScreenLockSource.sessionDictionaryReading()`,
  `Triggers/TriggerSources.swift`), main display awake (`CGDisplayIsAsleep`), session active. This
  reads the state when needed and listens to the same distributed/workspace notifications; it
  doesn't depend on the trigger controller's `ScreenLockSource` instance, which runs only while a
  trigger needs it (`TriggerController.swift:384-385`).
- Deferred → shown once later (§3.4). Unknown lock state → the notice is shown, and the menu line
  "Time was up at 10:50" stays until the session ends, so even an unseen notice leaves a visible
  record. The menu line is the durable record in every case; the panel is best effort.
- Reasons in the menu line: screen locked, displays asleep, another user active. (A trigger notice
  showing only delays it; it isn't a "missed" reason.)

### 5.3 Who can change the three surfaces

- **Only the user's click in this app's own UI** sets or changes a time limit, answers the notice,
  turns "Show Time in the Menu Bar" on or off and turns time per group on or off.
- Links, the CLI (which sends links), Siri/Shortcuts intents, Focus filters, triggers, keyboard
  shortcuts and standalone agents get **no new parameter or action** for any of this: no
  `?minutes=`, no "Start for…" intent parameter, no trigger action that sets a limit or answers a
  notice, no way to turn on or read the totals.
- They keep doing what they do today, Start and Finish of groups. Because the label and the
  totals describe `ContextSession` truthfully, a Start or Finish from those paths does change which
  emoji is shown and ends the running session like any Finish (D11). A limit set by the user isn't
  carried to a group started by automation.
- **Never** automatic Finish, quit, hide or close because of the clock, in any path.

## 6. Texts and translation budget

Durations and times are formatted by Foundation (`DateComponentsFormatter`, `DateFormatter`
`.short` time), so they need no keys. New prefixes: `menuBar.clock.`, `sessionClock.notice.`,
`sessionClock.custom.`, `settings.sessionClock.`. Proposed keys (English):

_The table is the planned list; the shipped keys and texts (36 new, translated in slice 5) are in `docs/l10n-keys.md`._

| # | Key | English |
|---|---|---|
| 1 | ~~`menuBar.clock.tooltip`~~ | not built: the label shows the time itself (§3.1) |
| 2 | `menuBar.clock.timeLimit` | Time Limit |
| 3 | `menuBar.clock.timeLimit.none` | No Time Limit |
| 4 | `menuBar.clock.timeLimit.custom` | Custom… |
| 5 | `menuBar.clock.left` | %@ left |
| 6 | `menuBar.clock.timeUp` | Time was up at %@ |
| 7 | `menuBar.clock.timeUp.reason` | Time was up at %1$@ (%2$@) |
| 8 | `sessionClock.reason.screenLocked` | screen locked |
| 9 | `sessionClock.reason.displaysAsleep` | displays asleep |
| 10 | `sessionClock.reason.sessionInactive` | another user was active |
| 11 | `sessionClock.notice.title` | Finish “%@”? |
| 12 | `sessionClock.notice.detail` | The time you set is up. Nothing is finished or quit unless you choose Finish. |
| 13 | `sessionClock.notice.late` | Time was up at %1$@, while %2$@. |
| 14 | `sessionClock.notice.moreTime` | 5 More Minutes |
| 15 | `sessionClock.notice.ignore` | Ignore |
| 16 | `sessionClock.custom.title` | Time Limit for “%@” |
| 17 | `sessionClock.custom.minutes` | Minutes |
| 18 | `sessionClock.custom.range` | From 5 to 480 minutes. |
| 19 | `settings.sessionClock.header` | Session Clock |
| 20 | `settings.sessionClock.menuBarShows` | Menu Bar Shows |
| 21 | `settings.sessionClock.menuBarShows.icon` | App Icon |
| 22 | `settings.sessionClock.menuBarShows.emoji` | Current Group's Emoji |
| 23 | `settings.sessionClock.menuBarShows.emojiAndTime` | Emoji and Time |
| 24 | `settings.sessionClock.keepTimes` | Keep Time per Group on This Mac |
| 25 | `settings.sessionClock.keepTimes.footer` | Only Start to Finish time is kept, per day, for 90 days, on this Mac. Clear History deletes it. |
| 26 | `settings.sessionClock.explain.message` | (the one-time explanation of §4; its title reuses key 24) |
| 27 | `settings.sessionClock.last7Days` | Last 7 Days |
| 28 | `settings.sessionClock.last90Days` | Last 90 Days |
| 29 | `settings.sessionClock.unknown` | some time unknown |
| 30 | `settings.sessionClock.newerVersion` | Time per group was saved by a newer version of %@. |

**30 new keys × 25 translations** (26 languages incl. English), at the ≤ 30 target. Reused, not
new: `popup.switching.finish` ("Finish") for the notice button, `settings.suggestions.explain.button`
or a shared "Turn On" for the explanation, `common.ok` / `common.cancel` in the sheet (to be verified
that each reused key's existing translations fit the new place; otherwise each costs one more key).
**Changed:** `settings.mostUsed.clear.confirm.message` (mentions time per group) — retranslated in
25 languages. Notice "8" and "13" are a fragment plus a sentence; if a translation review finds the
fragment can't be inflected, replace 7–10 and 13 with three full sentences each (+3 keys, over
budget; decide in slice 5).

`awaitingTranslation`: slices 2–4 add their English keys and their prefixes to
`LocalizationTests.awaitingTranslation` and mark them "English only for now" in
`docs/l10n-keys.md`; slice 5 translates them (one call per language, reviewed), empties
`awaitingTranslation` and updates the key count. No release with a non-empty list.

## 7. Test plan

### 7.1 Unit tests (`Tests/DockGroupsCoreTests`, swift-testing; fake clocks, no real timers)

`SessionClock` gets injected `awakeNow: () -> SuspendingClock.Instant` (or a `Duration` offset fake),
`wallNow: () -> Date`, a `Calendar` and a persistence fake.

- **Elapsed:** start/finish, restart of the same group after 3 s begins a new session, repeat
  within 3 s doesn't; Finish showing a previous group gives no session; prune of the current group
  ends it.
- **Segments:** sleep gap not counted; wake without willSleep counted only on the same day; clock
  moved back (wall < awake − 60 s) → unknown, nothing added, never negative; clock moved forward →
  unknown; time zone change closes the segment; midnight split; DST spring-forward and fall-back
  days in a fixed time zone (e.g. `Europe/Istanbul` has no DST: use `Europe/Berlin` and
  `America/New_York`) total correctly; checkpoint closes and reopens.
- **File:** lenient decode; unknown fields dropped; negative, fractional, string, > 90 000 values
  dropped; day sum > 90 000 dropped; invalid day keys dropped; > 90 days pruned; future days pruned;
  deleted group IDs pruned, archived kept; newer `formatVersion` → not loaded, not overwritten;
  unreadable → moved aside.
- **Off means off:** with `keepsSessionTimes` false, a full Start→Finish with sleeps and day
  changes calls no `saveTimes` and creates no file; turning it off drops the open segment;
  `keepsSessionTimes` decodes as `false` for anything but `true`; backup import resets it.
- **Clear History:** deletes the file and the open segment; next segment starts fresh.
- **Limit and notice planning (pure):** due exactly at `limitEnd`; one notice per end; "5 More
  Minutes" sets a new end and allows one more notice; Ignore and timeout never call Finish; a stale
  token makes Finish a no-op; limit set after it's already passed → due at once; deferred while
  locked/asleep/inactive and shown once on the first "can show"; dropped if the group stopped being
  current; unknown lock state → shown, menu line kept.
- **No automation surface:** a test enumerates link routes, intent parameters, trigger actions and
  CLI commands and asserts none mentions limit/minutes/session times (guard against later
  additions).
- **Label:** each "Menu Bar Shows" × {none, current without session, with session} case; `0:00`,
  `0:59`, `1:00`, `9:59`, `10:00` h:mm; no seconds; next refresh is the next whole elapsed minute.
- **Diagnostics:** the line has days and group counts only; no names, IDs or seconds.
- `LocalizationTests` cover the new keys in all 26 languages.

### 7.2 Manual gates (to add to `10_MANUEL_TEST_KAPILARI.md` as "v0.22.0 — Session clock")

- [ ] Installed `/Applications` copy: fresh install shows the app icon until a Start; after Start
      the group's emoji; after Finish back to the icon (or the previous group's emoji, no time).
- [ ] "Emoji and Time": label goes `0:00` → `0:01` within a minute; no change between minutes;
      Activity Monitor shows no extra wake-ups per minute beyond one.
- [ ] Time Limit 25 → notice "Finish “X”?" at 25 min; Finish uses the group's settings and asks for
      Touch ID when that setting is on; 5 More Minutes → second notice 5 min later; Ignore → menu line
      only; no answer for 2 min → panel closes, nothing finished.
- [ ] Custom: 4 and 481 refused; 5 and 480 accepted.
- [ ] Sleep: `pmset sleepnow` for 10 min during a 25-min limit → label and limit didn't advance
      (verifies `SuspendingClock` on this Mac; record Apple Silicon and, if available, Intel).
- [ ] Lock (⌃⌘Q) through the limit end → no panel while locked; one panel after unlock with "while
      the screen was locked"; only one.
- [ ] Displays asleep (`pmset displaysleepnow`) through the limit end → same as lock.
- [ ] Finish from a link and from Siri while a limit runs → session ends, no notice later.
- [ ] Time per group off (default): after a day of Start/Finish no `session-times.json` exists.
- [ ] Turn on: explanation once; Cancel leaves it off. Start/Finish → Settings shows the time;
      change the clock back an hour mid-session → that time is "unknown", nothing negative.
- [ ] Clear History deletes `session-times.json`; Export Diagnostics shows only counts.
- [ ] Backup export/import: file not included; imported backup leaves time per group off.
- [ ] 26 languages: Settings section, menu items, notice and sheet fit (long: de, ru, el, hu; RTL:
      ar, fa); label `h:mm` with Arabic-Indic digits in ar/fa doesn't overflow; the popup still hangs
      correctly from the wider item.
- [ ] Menu bar crowded (notch Mac, many items): the item with time stays visible or macOS hides it as
      it hides others; nothing else breaks.
- [ ] Downgrade to 0.21.1: `session-times.json` and the new preferences are ignored without errors;
      back on 0.22.0 time per group is off (preference lost, file kept) — acceptable, fail-safe.

## 8. Slices

One PR per slice, Conventional Commits, `scripts/test.sh` green, `xcodegen generate` when files are
added.

| # | Slice | Size | Content | Visible |
|---|---|---|---|---|
| 1 | `feat(core): session clock state and time counting` | M | `ContextSession.sessionToken`; `SessionClock` (sessions, segments, §2.3 rules); `SessionTimes` model, `JSONFileSessionTimesPersistence` (`session-times.json`), pruning; `keepsSessionTimes` preference (lenient, backup reset); Clear History hook; Diagnostics line. Tests §7.1 (except label/notice). | No |
| 2 | `feat: show the current group in the menu bar` | S | "Menu Bar Shows" preference and Settings picker; label + tooltip; minute timer only for "Emoji and Time". Keys behind `awaitingTranslation`. | **Yes** |
| 3 | `feat: time limit and finish notice` | M | Time Limit ▸ menu, Custom sheet, one-shot wait, notice panel (sharing the trigger panel's window and placement), deferral and "can show" reading, menu lines. Notice/limit tests. | Yes |
| 4 | `feat: keep time per group on this Mac` | S/M | Settings section (toggle, explanation, 7/90-day table, unknown marker, newer-version line); Clear History message. | Yes |
| 5 | `feat: translate the session clock` + docs | S | 30 keys × 25 languages, changed Clear History message, `awaitingTranslation` back to `[]`, `docs/l10n-keys.md`, README, SECURITY.md, CHANGELOG, manual gates. | — |

Then `build: version 0.22.0` (`project.yml`, `scripts/build-app.sh`, `project.pbxproj`, build 2200).
Slices 2–4 merge behind `awaitingTranslation` but are **released only together with slice 5**.

**Effort:** M overall: about 4–5 working sessions (1: 1.5, 2: 0.5, 3: 1.5, 4: 1, 5: 0.5) plus
translation review and the manual gates.

## 9. DECISIONS

Proposed defaults, not yet decided by the user.

| # | Question | Proposed default | Alternatives |
|---|---|---|---|
| D1 | Show elapsed time in the menu bar? | **Emoji only by default**; "Emoji and Time" opt-in; "App Icon" keeps today's look. Group name never in the label. | Time on by default; emoji + name |
| D2 | Limit choices, range, where | **None / 25 / 50 / 90 min / Custom 5–480 min**, in the current-group section's **Time Limit ▸** (Start, then pick). Not a per-group saved default. | "Start for ▸" on every group's Start item (clutters a menu that already has ⌥/⇧⌥/⌃⌥ alternates); per-group default length |
| D3 | How often "5 More Minutes"? | **Unlimited**, each time a new notice and a user click. The new end is **now + 5 min** (as built in slice 3), so a notice shown or answered late isn't due again at once. | Capped (e.g. 3); old end + 5 min |
| D4 | Sleep and lock | **Sleep pauses** elapsed, limit and totals (`SuspendingClock`); **lock and display sleep don't pause**. A limit end during lock/display sleep → **one** notice after unlock/wake, marked late. | Limit on wall time (can end during sleep → one notice on wake); lock also pauses |
| D5 | Totals retention | **90 local calendar days**, pruned at launch and before saves. | 30 / 365 days |
| D6 | App quit or relaunch | **Session ends** (time so far recorded if (c) is on); limit cancelled; after relaunch nothing is current (unchanged `ContextSession` rule). | Persist the session across relaunch (rejected: would contradict the memory-only current group) |
| D7 | Totals on by default? | **Off**; explicit opt-in with a one-time explanation; reset to off by backup import. | On |
| D8 | Diagnostics | **"Session times: on/off (N days, M groups)" + "Menu bar shows: …"**; no names, IDs, seconds or dates. | Also totals in hours |
| D9 | Key totals by name or ID? | **Group ID.** Renames keep history; deleted groups' entries are pruned; archived groups' are kept (restorable). | By name (breaks on rename, leaks names into another file) |
| D10 | Thresholds | Label refresh **60 s** (tolerance 5 s); notice timeout **2 min** (as Ask First); clock/wall tolerance **60 s**; checkpoint **15 min**; per-day cap **90 000 s**; custom **5–480 min**; "more" **5 min**; max **90** days. | — |
| D11 | Sessions started by automation, and a group shown again by Finish | **Every Start makes a session** (label and totals describe `ContextSession` as it is); only a user click sets a limit. A group shown again by Finish has **no session**: emoji, no time, nothing counted. | Count only `.userAction` Starts (the label would then show a current group without time after a link/Focus/trigger Start) |

D11 is the one place this design reads the brief rather than restating it: "link/CLI/Siri/Focus/
trigger/agent don't change the three surfaces" is implemented as *they get no new control over
them* (§5.3). Taken literally (they can't change the label at all), the label would show a group
that isn't current after a Focus Start, which contradicts `ContextSession` being the single source
of the current group.

Decided 2026-12-01: accepted. Every Start opens a session — including a Start from a link, Focus, Siri, a trigger or a shortcut — because the current group already comes from one source (ContextSession). The time limit is the only part a user must set by hand; a group brought back by Finish has no session.

## 10. Risks and acceptance criteria

**Risks**

- *Battery:* one wake-up per minute only with "Emoji and Time" and a live session; a one-shot wait
  for the limit; segments close on notifications plus a 15-minute checkpoint. No timer otherwise.
  Check with Activity Monitor's energy column (manual gate).
- *Menu bar width:* emoji + `h:mm` is about 4–5 characters; on notch Macs macOS may hide the item
  when the bar is full. The default (emoji only) is no wider than today's symbol.
- *26 languages:* the label carries no words; long text is in the menu, notice, sheet and Settings
  (de, ru, el, hu; RTL ar, fa). Foundation's duration strings must exist for all 26 locales (to be
  verified, `az` and `fa` first).
- *Expectations:* users may expect a timer to finish the group. Every text says it won't: the
  notice detail ("Nothing is finished or quit unless you choose Finish"), the menu line, README and
  CHANGELOG. Never automatic Finish is also a test (§7.1).
- *Second notice system:* a parallel panel could overlap trigger notices; mitigated by one panel at
  a time (§3.3, to be verified).
- *Clock subtleties:* `SuspendingClock` behavior across sleep is documented but measured only by the
  manual gate; fail-closed rules mean worst case is "unknown", not wrong numbers.

**Acceptance criteria**

- AC1 With default settings, the only visible change is the current group's emoji in the menu bar;
  no file is created; no periodic timer runs.
- AC2 With a limit, exactly one notice per limit end; Finish only on the user's click; Ignore,
  timeout, lock, sleep and quit never finish, quit, hide or close anything.
- AC3 A limit end during lock/display sleep gives one late-marked notice after unlock/wake, or none
  if the group is no longer current; the menu line always records it.
- AC4 Totals never include sleep, never go negative, never count a segment with a clock change,
  and show "some time unknown" instead.
- AC5 With time per group off, `session-times.json` is never written; Clear History deletes it;
  backups don't contain it and turn the feature off on import; Diagnostics shows counts only.
- AC6 No link, CLI, intent, Focus, trigger, shortcut or agent path can set a limit, answer the
  notice, read the totals or change these settings.
- AC7 All new keys translated in 26 languages; `awaitingTranslation` empty at release.

## Documents to update

- `docs/design/feature-ideas-2026-12.md` §2 item 2 says "emoji (and optionally name)"; this design
  leaves the name out of the label (D1). Update or note on acceptance.
- `docs/design/local-suggestions.md` §2.4 / `README.md` Most Used: Clear History now also deletes
  `session-times.json`.
- `docs/design/context-switching-spec.md` §2.4 / `ContextSession.swift` header: the current group
  now also drives the menu bar label and has a `sessionToken` (still memory only).
- `README.md` (features, Application Support file list at line 414 ff.), `SECURITY.md` (file list
  near line 24–33: `session-times.json`, local only, not in backups), `CHANGELOG.md`.
- Project notes outside the repo (`06_GUVENLIK.md`: new file under rule 5 and "automatic actions
  don't quit" (rule 6) extended to "the clock never finishes"; `10_MANUEL_TEST_KAPILARI.md`: §7.2).
- `docs/l10n-keys.md`: new section and key count (1182 → 1212).
- The brief's "link/CLI/… don't change the three surfaces" vs `ContextSession` as the single source
  of the current group: resolved by D11, pending confirmation.
