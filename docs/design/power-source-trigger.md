# Design: Power source trigger (0.23.0)

- **Status:** implemented in slices 1–3 (0.23.0). Where this text and the code differ, the code and
  its tests win; Diagnostics says `Power source: battery|adapter|unknown|no internal battery|not
  watched (status N)|waiting|not needed`.
- **Baseline:** `main` at `f6d8ca5` (version 0.22.0), 2756 `@Test` occurrences under `Tests/`, 1218
  `en.lproj` keys, 26 `*.lproj` folders, `LocalizationTests.awaitingTranslation` empty.
- **Roadmap item:** `docs/design/feature-ideas-2026-12.md` §2 item 5a ("Power source (on battery /
  on adapter) — IOKit, no permission"; "Same notice, delay and never-quit rules as existing
  triggers") and §3 (release 0.23.0, with the group switcher, `group-switcher.md`).
- **Builds on:** `triggers-spec.md` (§1.4–§1.10 conditions, actions, notice, gates, sleep;
  §2.3 sources), `trigger-delay.md` (cancellation matrix), `app-presence-catch-up.md` §1.1
  (conditions compared across sleep), `app-presence-threat-model.md` (§2 attacker model, accepted
  risk of a locally edited trigger file).
- Paths are relative to `Sources/` unless they start with `Tests/`, `docs/` or name a root file.
  `file:line` references are at `f6d8ca5`. IOKit references are to the macOS SDK headers
  `IOKit.framework/Headers/ps/IOPowerSources.h` and `IOPSKeys.h` of the Xcode on this Mac.

---

## 1. Problem and scope

A laptop user's context often follows the power cord: at the desk (on the adapter) the "Desk" group,
away from it (on battery) "Travel" or "Focus". Today that takes a manual Start, a display trigger
(only if the desk has a monitor) or a Shortcuts automation.

**In scope:** two new trigger events, on Macs with a built-in battery:

- **When on Battery Power** — the Mac switches from the power adapter to its battery;
- **When on Power Adapter** — the Mac switches from its battery to a power adapter.

**Out of scope in v1:**

- **No battery percentage threshold** ("below 20 %"), no "charging finished", no time remaining,
  no Low Power Mode (DECISION P4).
- No UPS events (a UPS on a desktop Mac, §3.3).
- No new action: the four existing actions only, with their existing rules (§5). In particular the
  trigger **never quits, force quits or closes an app** to save battery.

## 2. Events

| Event (editor) | Fires when | Model |
| --- | --- | --- |
| **When on Battery Power** | the settled power source becomes the battery, coming from the adapter | `.condition(.powerSource(.battery), edge: .starts)` |
| **When on Power Adapter** | the settled power source becomes the adapter, coming from the battery | `.condition(.powerSource(.adapter), edge: .starts)` |

- Both are **conditions** (`TriggerCondition`, `Model/GroupTrigger.swift:88-112`), so everything
  conditions have applies as is: all four actions (§1.6 of the triggers spec: Show the Popup, Open
  All, Start, Finish), **Finish when it ends** on a Start ("When on Battery Power: Start Travel,
  and finish it when on the power adapter"), the 60-second cooldown, At most once a day, the echo
  window, the hourly budget and Pause Triggers (`triggers-spec.md` §1.9).
- **Only `.starts` is valid** for `powerSource`. `.powerSource(.battery)` ending is the same moment
  as `.powerSource(.adapter)` starting; allowing both would give one event two spellings in the
  file and two rows that look different but fire together. A file with `edge: ends` on a
  `powerSource` condition reads as an invalid event: kept as written, **not runnable** ("Can't run:
  fix or remove it.", `core.trigger.unrunnable`).
- **JSON** (inside the existing `condition` object, `GroupTrigger.swift:567-610`):
  `{"kind": "powerSource", "source": "battery"}` or `"adapter"`. Any other `source` value, a
  missing one or a non-string makes `TriggerCondition(json:)` return `nil` → the event is
  `.unsupported`, kept and written back unchanged, never run (security rule 5, `06_GUVENLIK.md`).
  `triggers.json` stays format 1.
- **Older versions** (0.22.0 and before) don't know `"powerSource"`: they read it as unsupported,
  show "Made by a newer version…", keep it and never run it (the existing unknown-kind path).
- `kindName` for logs and Diagnostics: `"powerSource"` — never more.

## 3. Macs without a battery

### 3.1 Not offered

On an iMac, Mac mini, Mac Studio or Mac Pro the two events **don't appear** in the editor's When
pop-up (`TriggerEditorSheet.swift:194-195` builds its sections from `TriggerDraft.When.offered`;
the power group is filtered out when `hasInternalBattery` is false). No "Power" section, no hint.

### 3.2 How "has a battery" is read

`IOPSCopyPowerSourcesInfo()` → `IOPSCopyPowerSourcesList(blob)` → for each source
`IOPSGetPowerSourceDescription(blob, ps)`; the Mac has a battery when one description's
`kIOPSTypeKey` ("Type") is `kIOPSInternalBatteryType`. Read when the editor opens and when the
power source starts (§4). No caching beyond the editor's life.

- The header warns that "IOKit may take many seconds to discover a built-in battery at boot time"
  and offers `kIOPSNotifyAttach` for its appearance. The source therefore also listens to
  `kIOPSNotifyAttach` (notify(3)) and reads again: a battery found late makes the reading known; a
  battery that "disappears" makes it unknown (§6).

### 3.3 Existing power triggers on a Mac without a battery

A backup or a copied `triggers.json` can bring a power trigger to a desktop Mac. It's **kept,
shown in the group's Triggers section and in Settings → Triggers with the status "This Mac has no
battery: this trigger doesn't run here."** (key 6), and never runs: the source isn't started, so
the condition never gets a reading. Editing it in the editor is not possible there (its event isn't
offered); it can be turned off or removed. (Imported triggers arrive turned off anyway,
`06_GUVENLIK.md` rule 9.)

A desktop with a UPS reports `kIOPMUPSPowerKey` ("UPS Power") as the providing source when the UPS
runs on its battery (header of `IOPSGetProvidingPowerSourceType`). v1 treats "UPS Power" as
**unknown**, never as "battery" (§6), and a desktop with only a UPS doesn't count as a Mac with a
battery (its source type is `kIOPSUPSType`, not internal).

## 4. Mechanism

### 4.1 Signal

- **Notification:** notify(3) `notify_register_dispatch(kIOPSNotifyPowerSource, …)` on the main
  queue. Header (`IOPowerSources.h`, `kIOPSNotifyPowerSource`): posted "when the active power
  source changes from AC power … to Battery Power or UPS Power", **not** when time remaining
  changes; "Example: IOKit posts kIOPSNotifyPowerSource upon connecting or disconnecting AC power to
  a laptop." The equivalent `IOPSCreateLimitedPowerNotification` (run-loop source, macOS 10.9+) is
  documented as delivering the same notification; notify(3) is chosen because it needs no C
  callback with a context pointer. `IOPSNotificationCreateRunLoopSource` and
  `kIOPSNotifyAnyPowerSource` are **not** used: the header says they fire on every percentage
  change and cost battery.
- **Reading:** `IOPSCopyPowerSourcesInfo()` (retained, released after use) and
  `IOPSGetProvidingPowerSourceType(snapshot)` (not retained): `kIOPMACPowerKey` "AC Power" →
  `.adapter`; `kIOPMBatteryPowerKey` "Battery Power" → `.battery`; `kIOPMUPSPowerKey`, `nil`,
  a failed copy or any other string → `.unknown`.
- **No permission, no polling, no entitlement.** IOKit power source reads need no TCC prompt and no
  entitlement in a non-sandboxed app (to be verified once on the signed, notarized build: no prompt,
  no console denial). The only timer is the settle wait (§4.2).
- **Swift import** `import IOKit.ps` in the App target only; Core gets plain values. Exact Swift
  signatures (`Unmanaged` returns) are **to be verified** in slice 1 against the SDK.
- New, App: `Triggers/PowerSource.swift`, built like `NetworkSource` (`Triggers/NetworkSource.swift`):
  starts only while a runnable power trigger exists (`TriggerSourceNeeds.power`, new bit 1 << 4),
  sends `TriggerSignal.power(PowerReading)` (new case), stops and forgets everything otherwise.
- New, Core: `enum PowerReading { case unknown, battery, adapter }`;
  `TriggerCondition.powerSource(PowerSourceKind)` with `enum PowerSourceKind: String { battery,
  adapter }`; `TriggerCondition.reading(in:)` (`Triggers/TriggerSignals.swift:146-170`) maps
  `.power(.unknown)` → `.unknown` and a known reading → `.value(reading == kind ? 1 : 0)`. The
  evaluator's existing condition logic does the rest: a change between two known values is an edge,
  unknown changes nothing (`triggers-spec.md` §1.5, "Unknown never makes an edge").

### 4.2 Debounce: 30-second settle (DECISION P1)

- After every `kIOPSNotifyPowerSource` notification the source waits **30 seconds** without a
  newer notification, then reads once and sends the reading (the `NetworkSource.schedule(after:)`
  pattern with a 30 s `settle`).
- The evaluator compares it with the **last settled reading** of the condition
  (`TriggerState.Entry.condition`, memory only). So:
  - unplugging and plugging back within 30 s → the settled reading is the same as before → **no
    edge**, nothing fires;
  - a cable that flickers for a minute and ends on the adapter → one reading 30 s after the last
    flicker; an edge only if it differs from before;
  - "returning to the same state" never fires again: an edge needs a change between two settled
    readings, and the 60-second per-trigger cooldown is on top.
- **First reading** after the source starts (app launch, a power trigger added, turned on or its
  group restored) is a **baseline**: no edge, as every condition after a launch
  (`triggers-spec.md` §1.10). A Mac already on battery when the app opens doesn't fire "When on
  Battery Power".

### 4.3 Sleep and wake (DECISION P2)

- `NSWorkspace.willSleepNotification`: the pending settle is cancelled and notifications are
  ignored until `didWakeNotification` (so a Power Nap / dark wake makes no reading).
- `NSWorkspace.didWakeNotification`: **one** reading 30 s after the wake (the same settle,
  restarted by any notification meanwhile), compared with the reading kept from before sleep. A
  laptop that went to sleep on the adapter and wakes on battery fires "When on Battery Power" once;
  one that was unplugged and plugged back while asleep fires nothing. This is what display and
  network conditions already do across sleep (`app-presence-catch-up.md` §1.1, TS-6).
- Whether `didWakeNotification` is posted for dark wakes is **to be verified**; if it is, a dark
  wake gives at most one reading, whose notice and action wait for the screens anyway (§5).

## 5. Existing trigger rules, unchanged

| Rule | Source | Applies as is |
| --- | --- | --- |
| Notice (5-second countdown, default for Open All/Start/Finish), Ask First, Run Right Away (Show the Popup) | `triggers-spec.md` §1.7 | yes |
| Notice and action wait while the screens sleep or the session is inactive; lock without display sleep is best effort (TS-11) | §1.7, §1.10 | yes |
| Several firings within 2 s reduced (one Start) | §1.8 | yes |
| Cooldown 60 s, At most once a day, echo window 15 s, 12 per hour, Pause | §1.9 | yes (the echo window can hold back a real power edge within 15 s of an automatic action: accepted, logged "ignored right after an automatic action") |
| Delay 0–3600 s after acceptance, cancellation matrix | `trigger-delay.md` | yes, **plus one row** (P3) |
| "Run what was missed" opt-in (`catchUp`) | `app-presence-catch-up.md` | not offered (it's for application triggers); the cross-sleep comparison of §4.3 is what conditions already have |
| Start/Finish run as `TransitionTrigger.automation`: quitting settings act as hiding, no question | `TransitionPlanner.swift:23-24`, `06_GUVENLIK.md` rule 6 | yes — **never quits** |
| Protected apps never hidden or quit | `context-switching-spec.md` §2.8 | yes |
| Triggers run only while the app runs | `triggers-spec.md` §1.11 | yes |
| Imported triggers arrive turned off | `06_GUVENLIK.md` rule 9 | yes |

**P3, the one addition.** While a power trigger's firing waits out its delay, if the settled power
source **changes back** (a newer reading in which its condition no longer holds), the firing is
cancelled (`cancelledBeforeRun`). Without it, "When on Battery Power: Start Travel, after 300 s"
followed by plugging back in at 100 s would start Travel on the adapter 200 s later — and a "When
on Power Adapter: Start Desk" fired meanwhile could be overtaken by the older one. `trigger-delay.md`
§1 already says "any change that makes the firing stale cancels it"; this makes that concrete for
power. (Whether display/network conditions should get the same row is out of scope; noted under
Documents to update.)

Latency, end to end: 30 s settle + 5 s notice + the trigger's delay. The hint says so (key 5).

## 6. Fail-closed rules

- **Reading unknown** (copy failed, `nil` or unrecognised type, "UPS Power", battery not found yet)
  → no edge; the last known reading is kept for comparison; nothing fires. The trigger row's status
  says **"Waiting: the power source can't be read."** (key 7) while the latest reading is unknown;
  Diagnostics: `Power source: unknown`.
- **Notification registration fails** (`notify_register_dispatch` returns non-zero) → the source
  doesn't run, the rows show key 7, Diagnostics `Power source: not watched (status N)`. Nothing is
  polled instead.
- **No battery** → §3.3 status (key 6); the source isn't started.
- **Unknown → known** is a baseline, never an edge (the existing evaluator rule for conditions).
- **Crafted file:** unknown `source`, `edge: ends`, extra fields → not runnable or unsupported (§2);
  extra fields aren't kept by the condition decoder (rule 5). A power trigger can't name an app,
  path or command — `GroupTrigger` holds only an event and one of four actions
  (`GroupTrigger.swift:204-208`).
- **Threat model:** another process in the user's session (A1, `app-presence-threat-model.md` §2)
  can't fake a power source change through this design: the reading is IOKit's, not a file or a
  notification payload; notify(3) only wakes the source, which then reads IOKit itself. A1 could
  post the notify name to make the app *read* early, which changes nothing (the reading decides).
  A1 can edit `triggers.json`: accepted risk, as for every trigger.

## 7. Texts and translation budget

Budget **≤ 8** new keys. Prefixes follow the existing trigger keys (`triggers.editor.event.*`,
`core.trigger.summary.*`, `triggers.editor.*.hint`, `core.trigger.*`).

| # | Key | English |
| --- | --- | --- |
| 1 | `triggers.editor.event.onBattery` | When on Battery Power |
| 2 | `triggers.editor.event.onAdapter` | When on Power Adapter |
| 3 | `core.trigger.summary.power.battery` | When on battery power |
| 4 | `core.trigger.summary.power.adapter` | When on the power adapter |
| 5 | `triggers.editor.power.hint` | Runs when the Mac switches between its battery and a power adapter and stays that way for 30 seconds. It needs no permission and never quits apps. |
| 6 | `core.trigger.power.noBattery` | This Mac has no battery: this trigger doesn't run here. |
| 7 | `core.trigger.power.unknown` | Waiting: the power source can't be read. |

**7 new keys × 25 translations**, one under budget (kept for a "Power" section header in the When
pop-up if slice 2 needs one). The notice title and rows are built from key 3/4 as for Ethernet
(`core.trigger.summary.ethernet.*`). Diagnostics lines are English only, no keys.

`awaitingTranslation`: slices 1–2 add their keys and prefixes; slice 3 translates (one Haiku call
per language, reviewed), empties the list and updates `docs/l10n-keys.md`.

## 8. Test plan

### 8.1 Unit tests (`Tests/DockGroupsCoreTests`, swift-testing; no IOKit)

Core gets `PowerReading` values. The App source is split into a thin IOKit adapter and a testable
`PowerSourceScheduler` (settle, sleep/wake, start/stop) with an injected reader
(`() -> PowerReading`), an injected clock/sleeper and a fake notification hook, so the scheduler is
tested in `Tests/CybokronDockGroupsAppTests` without IOKit.

- **Model/JSON:** round trip of both events; `edge: ends` → not runnable; unknown `source`, missing,
  number, `null` → `.unsupported`, kept byte-for-byte on save; extra fields dropped; `kindName`.
- **Mapping:** "AC Power" → adapter, "Battery Power" → battery, "UPS Power"/`nil`/other → unknown
  (the pure mapping function, `PowerReading(providingType: String?)`).
- **Evaluator:** battery→adapter fires "adapter" only; adapter→battery fires "battery" only;
  unknown in between makes no edge; unknown→known is a baseline; first reading is a baseline; same
  reading twice → nothing; allowed actions are all four; Finish when it ends finishes on the other
  reading only if this trigger started the group; echo window and cooldown apply.
- **Settle (scheduler, fake clock):** notifications at 0, 10, 25 s → one read at 55 s; unplug +
  replug within 30 s → read equals the previous → no signal change; no notification → no read;
  nothing read before start or after stop.
- **Sleep/wake:** willSleep cancels a pending read; notifications while asleep are ignored; didWake
  → exactly one read 30 s later; changed-while-asleep → one edge; unchanged → none.
- **Delay (P3):** a waiting firing is cancelled with `cancelledBeforeRun` when a settled reading no
  longer satisfies its condition; not cancelled by an unknown reading; still cancelled by sleep as
  today.
- **Needs:** `TriggerSourceNeeds.of` contains `.power` only for runnable power triggers of active
  groups; never on a Mac without a battery (injected `hasInternalBattery`).
- **Editor draft:** the two events offered only with `hasInternalBattery == true`; draft ↔ trigger
  round trip; delay, notice and Finish-when-it-ends options as for Ethernet.
- **No permission:** a test asserts `Info.plist` and the entitlements gain no new usage key or
  entitlement (guards against a later "fix" that asks for one).
- **Diagnostics:** `Power source: battery/adapter/unknown/not watched`, `internal battery: yes/no`;
  no times, no percentages.

### 8.2 Manual gates (add to `10_MANUEL_TEST_KAPILARI.md` as "v0.23.0 — Power source trigger")

**Needs a MacBook**: the development Mac is a Mac mini (`Mac16,11`, `pmset -g batt` → "Now drawing
from 'AC Power'"), which can only run the "no battery" gates.

- [ ] Mac mini: the When pop-up has no power events; a power trigger imported from a backup shows
      "This Mac has no battery …", never runs; Diagnostics `internal battery: no`.
- [ ] MacBook, installed `/Applications` copy: "When on Battery Power: Start Travel" → unplug →
      notice ≈ 30 s later → Start; protected apps untouched; a "quit" setting only hides.
- [ ] Unplug and replug within 10 s → nothing. Flicker a loose cable for 20 s and end plugged in →
      nothing.
- [ ] "When on Power Adapter" with Finish when it ends on the battery trigger → plug in → Travel
      finished (hiding only).
- [ ] Delay 120 s on the battery trigger, unplug, replug after 60 s (wait the settle) → cancelled,
      row says it was cancelled before it ran.
- [ ] Sleep on adapter (lid closed), unplug while asleep, wake → one notice ≈ 30 s after wake. Sleep
      on adapter, unplug and replug while asleep, wake → nothing.
- [ ] Charge limit / optimized charging holding the battery at 80 % on the adapter: still "adapter"
      (`IOPSGetProvidingPowerSourceType` reports the providing source, not charging) — **to be
      verified**.
- [ ] A low-wattage USB-C charger that can't keep up: reported as adapter or battery? Record it.
- [ ] Activity Monitor: no wake-ups from the app while on battery and idle (no polling).
- [ ] No TCC prompt, no console denial for IOKit on the notarized build.
- [ ] 26 languages: editor entries and hint fit (de, ru, el, hu; ar, fa mirrored).
- [ ] Downgrade to 0.22.0: power triggers show "Made by a newer version…", are kept, never run.

## 9. Slices

One PR per slice, Conventional Commits, `scripts/test.sh` green, `xcodegen generate` when files are
added. Slices 1–2 merged behind `awaitingTranslation`; slice 3 translated it (`awaitingTranslation` is `[]` again).

| # | Slice | Size | Content | Visible |
| --- | --- | --- | --- | --- |
| 1 | `feat(core): power source trigger condition and source` (core + detection) | M | `PowerReading`, `PowerSourceKind`, `TriggerCondition.powerSource` (+ JSON, `.starts` only, `kindName`), `TriggerSignal.power`, `reading(in:)`, `TriggerSourceNeeds.power`, P3 cancellation; App `PowerSource` (IOKit adapter, notify(3), 30 s settle, sleep/wake, `hasInternalBattery`, attach notification), wired into `TriggerController`; Diagnostics lines. Tests §8.1 except editor. | No |
| 2 | `feat: power source events in the trigger editor` (editor + UI) | S | `TriggerDraft.Change.onBattery/.onAdapter` (a third category beside displays/network), editor filtering by `hasInternalBattery`, hint, row statuses (no battery, unknown), summaries for notices and rows. | Yes |
| 3 | `feat: translate the power source trigger` + docs | S | 7 keys × 25 languages, `awaitingTranslation` back to `[]`, `docs/l10n-keys.md`, README (Triggers), `triggers-spec.md` tables, CHANGELOG, manual gates. | — |

**Effort:** S/M overall, about 2.5–3 working sessions (slice 1: 1.5, slice 2: 0.75, slice 3: 0.5)
plus the MacBook manual gates (≈ 0.5 session, **needs a laptop**).

## 10. DECISIONS

Proposed defaults, not yet decided by the user.

| # | Question | Proposed default | Alternatives | Why |
| --- | --- | --- | --- | --- |
| P1 | Debounce | **30 s settle** after the last power notification; an edge only between two settled, known readings; unplug/replug inside 30 s does nothing. | 5 s (like the network's settle); 60 s | USB-C docks renegotiating power, MagSafe reseated, a loose cable: these flap for seconds. 30 s is long enough for those and short enough to follow a deliberate unplug; the cost is latency only. |
| P2 | After wake | **One** reading 30 s after `didWake`, compared with the reading kept from before sleep: a change while asleep fires once, a round trip while asleep fires nothing. Dark-wake notifications are ignored (between willSleep and didWake). | Wake = baseline (no edge across sleep) | The main case — close the lid at the desk, open it on the train — happens across sleep. Display and network conditions already compare across sleep. |
| P3 | Delay and the power source changing back | **Cancel** a waiting firing when a settled reading no longer satisfies its condition (`cancelledBeforeRun`); an unknown reading doesn't cancel. Notice → delay order unchanged. | Leave the matrix as is (the firing runs on the wrong power source) | `trigger-delay.md` §1 promises that a stale firing is cancelled; a power trigger whose power state is gone is stale. Fail-closed: cancelling only ever does less. |
| P4 | Battery percentage threshold | **Deferred**, not in v1. | "When the battery drops below N %" with a picker | Needs `kIOPSNotifyTimeRemaining`/percentage reads (the header calls them frequent and costly), its own hysteresis (charging back over N), charging-state rules and more keys; no user has asked yet. Revisit after 0.23.0 with feedback. |

Decided 2026-12-02: P1, P2, P4 accepted as proposed. P3 accepted and generalised: if the trigger's condition no longer holds when the delay ends, nothing runs. Power sources get this in 0.23.0; screen and network triggers are noted as a follow-up in "Documents to update".

## 11. Risks

- **No battery on the development Mac:** the main paths can only be checked on a MacBook (§8.2).
  Unit tests cover the logic with a fake reader.
- **IOKit semantics under charge limits, weak chargers, Low Power Mode** — the providing source is
  expected to stay "AC Power" when plugged in even while not charging; **to be verified**.
- **Dark wakes** (Power Nap): `didWake` and notification behavior during them — **to be verified**;
  the design ignores notifications between willSleep and didWake.
- **Echo window** can hide a real edge within 15 s after an automatic action (rare; logged).
- **Expectation "save battery by quitting apps":** never done; the hint, README and CHANGELOG say
  the trigger never quits apps; Start/Finish only hide (automation rule).
- **Older versions** keep power triggers but can't run them; a downgrade + edit of another field
  of the same trigger keeps the raw event (unsupported events are written back as read).

## Documents to update

- `docs/design/triggers-spec.md` §1.4–§1.6 (new condition and its row in the actions table), §2.3
  (IOKit power source, no permission), §5 (no polling, 30 s settle), §1.14 texts.
- `docs/design/trigger-delay.md` §2 cancellation matrix: new row "the power source changed back
  (power triggers)" (P3). Open question there: should display/network conditions get the same row?
- `Model/GroupTrigger.swift` doc comments: `TriggerCondition` ("a display is connected, the Mac is
  on a network") and `TriggerDraft`'s header list of offered events.
- `docs/design/feature-ideas-2026-12.md` §2 item 5a: battery percentage explicitly deferred (P4).
- `README.md` (Triggers), `SECURITY.md` (no new permission or entitlement), `CHANGELOG.md`,
  `docs/l10n-keys.md` (7 keys).
- Project notes outside the repo: `06_GUVENLIK.md` "Entitlements ve TCC" (IOKit power source, no
  entitlement, no prompt), `10_MANUEL_TEST_KAPILARI.md` (§8.2, MacBook needed).
