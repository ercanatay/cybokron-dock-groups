# Research: feature ideas after 0.21.1

- **Date:** 2026-12-01. **Status:** research only. Nothing here is decided, designed or scheduled.
- **Revised:** 2026-12-01 after review; see §4 for what changed and why.
- **Baseline:** the product as described on cybokron.com/products/dock-groups/ at 0.21.1, plus the
  design drafts in `docs/design/` (window layouts H and the narrow CLI are drafts or partial).
- **Constraints every idea is checked against** (from the existing specs): no account and no
  network beyond GitHub updates; programs and scripts never run from a group; automation never
  quits apps; a file or backup from another Mac arrives unapproved; Accessibility stays optional.

## 1. What comparable apps do that Dock Groups does not

| App | What it has that we lack | Source |
|---|---|---|
| Moom, Raycast, Layoutish, BetterStage, Recall | Saved window layouts per project; Moom can hide apps outside the layout and re-apply on wake | manytricks.com/blog, manual.raycast.com/window-management |
| FlashSpace (open source, macOS 14+) | Workspaces per display, ⌥Tab workspace switcher, grid overview, profiles | github.com/wojciech-kulik/FlashSpace |
| GroupTab, Loopset | ⌥Tab-style switcher that cycles within and between groups | App Store listings |
| DockFlow | Swaps the real Dock's contents per preset (apps, folders, links, spacers), via Focus or Shortcuts | setapp.com/apps/dockflow |
| Bunch | Per-group system state: dark mode, volume, hide the Dock; "focus one app, hide the rest" | brettterpstra.com/bunch/docs |
| Workspaces 2 (Apptorium) | AppleScript API, share extension, plugins | apptorium.com/workspaces/release-notes |

Dock Groups already leads on: Start/Finish with protected apps, signed app triggers, Focus
filters, browser profiles, local suggestions, Touch ID before quitting, 26 languages, notarized
self-updates and downgrade safety. None of the apps above combines these.

## 2. Candidates, ranked

Effort: S (days), M (a release), L (several releases, needs a spike).

Numbering: this revision renumbers the list. Old 1 → 1, old 2–4 → 2, old 5 → 3, old 6 → 4,
old 7 → 5 (7a–7c → 5a–5c), old 8 → 6, old 9 → 7, old 11 → 8, old 10 → 9 (moved to "Needs review
before design"), old 12–15 → 10–13.

### High value

1. **Window layouts per group (H)** — L, expected to span two releases. The design drafts exist
   (`window-layouts-and-cli-spec.md`, `window-layouts-spike.md`, `window-layout-observer-slice.md`,
   `window-layout-planner-slice.md`, `window-layout-storage-spec.md`,
   `window-layout-wire-spec.md`, `window-layout-replacement-spec.md`), though the spec's own
   status line still says "draft". The Accessibility adapter is **not verified**: measured on this
   Mac, `visible`, `onCurrentSpace`, `fullScreen` and `identifiable` come back **unknown** from the
   read-only observer, and the reported window count drops when windows are in another Space or
   Mission Control state. So the open gate is not a spike but an **AX adapter that produces real
   signals**, in this order: (1) adapter, (2) `layouts.json` storage, (3) verified writer plus
   independent review, (4) UI and 26 languages. Accessibility stays optional; layouts never move
   windows when a signal is unknown (fail closed).
2. **Session clock** — S/M total, no permission. One core, three surfaces (this replaces old
   2–4):
   - the current group's emoji (and optionally name) plus elapsed time in the menu bar item;
   - an optional session length on Start ("Start Writing for 50 minutes") that shows a notice
     when time is up and **offers** Finish. It never quits anything and never finishes on its own;
   - optional local time-per-group totals (Start→Finish), **off by default**, stored in its own
     file, cleared by Clear History, days/counts only in Diagnostics.

   All three need the same state (current group + start instant); building them separately would
   write that state three times.
3. **Widgets and Control Center controls** — M. WidgetKit interactive widget and a macOS 26
   Control (Control Center / menu bar) that Start or Open a group through the existing App
   Intents. Same rules as Siri: anything that would quit asks or does nothing.
4. **Group switcher overlay** — M. ⌃⌥Tab-style HUD listing groups with Start/Open on release, like
   FlashSpace and GroupTab. Carbon hot key, no Accessibility.

### Medium value

5. **New trigger events** — M each. Same notice, delay and never-quit rules as existing triggers.
   - **5a Power source** (on battery / on adapter) — IOKit, no permission.
   - **5b Calendar event** with a chosen keyword — EventKit; asks for Calendar access only when
     the trigger is added. It reads event titles, so it needs an explicit privacy sentence and
     must never log titles.
   - **5c Audio device connects** — use a **CoreAudio** default-device listener, **not**
     CoreBluetooth: no TCC prompt is needed and BLE is the wrong API for audio devices.
6. **Raycast and Alfred extensions** — S. Thin wrappers over `cybokrondockgroups://` links and the
   CLI; also discovery/marketing. Bunch has one.
7. **Share one group** — S. Export a single group as a `.dockgroup` file (subset of the backup
   format, same import checks; browser profiles and shortcuts arrive unapproved).
8. **Richer CLI status** — M. Current group and last command result; the CLI spec says this needs
    an authenticated local IPC design first.

### Needs review before design

9. **Websites in one new window** — S/M only if the review passes. Option on a group: Open All
   opens its websites as tabs of one new browser window instead of the front window.
   Browser-specific; same approval rules as private windows. Passing several URLs to a browser
   puts a variable number of elements into argv — the exact boundary the project closed for free
   arguments (`docs/design/launch-action-free-arguments-review.md`). If pursued, it must be
   designed as a fixed template with N **validated** URLs and needs its own review; do not
   schedule it as a small task.

### Lower value or risky

10. **Per-group appearance** (dark/light on Start, restore on Finish) — S, but changes a system
    setting; needs an explicit opt-in and a clear undo.
11. **Swap the real Dock per group** (DockFlow-style) — M, high risk: rewriting `com.apple.dock`
    and restarting the Dock already broke a test session (see the project's Dock test notes).
    Only worth it behind a spike with a full Dock backup and restore.
12. **iCloud sync of groups** — L. Needs CloudKit, conflict rules and a stance on per-Mac
    approvals (they must stay per Mac). Today's backup merge covers most of the need.
13. **Per-display groups** — L, depends on H (item 1).

## 3. Release plan

| Release | Content | Why |
|---|---|---|
| 0.22.0 | Session clock (menu bar current group + Start timer + time per group) | one core, no permission, one translation pass |
| 0.23.0 | Group switcher overlay + 5a power source trigger | no permission, medium |
| 0.24.0 | Widgets + Control Center controls | own release: new extension target, pbxproj and notarization impact, macOS 26 availability gates |
| 0.25.0 | Share one group + Raycast/Alfred + (only if its review passes) websites in one window | cheap wins + discoverability |
| H line | adapter → writer → UI, independent of the releases above | gate is real AX signals, not a spike |

Each pick still needs its own spec with DECISIONS, like the earlier features, plus a per-feature
translation budget and manual gates. The H line must not block the small releases.

## 4. Revisions from the 2026-12-01 review

1. **H gate is an AX adapter, not a design task.** Evidence: the read-only observer returns
   unknown for `visible`, `onCurrentSpace`, `fullScreen` and `identifiable` on this Mac, and the
   window count drops across Spaces/Mission Control.
2. **Old 2–4 merged into one session clock core.** Evidence: all three need the same state
   (current group + start instant).
3. **5c (old 7c) is CoreAudio, not CoreBluetooth.** Evidence: a default-device listener needs no
   TCC prompt; BLE is the wrong API for audio devices.
4. **9 (old 10) is a boundary case.** Evidence: multi-URL argv is the boundary closed in
   `launch-action-free-arguments-review.md`; it needs its own review.

What did not change: old ranks 5, 6, 8, 9, 11–15 (now 3, 4, 6, 7, 8, 10–13) apart from
renumbering, the rejected items (Dock swap, iCloud sync), the competitor table, sources and the
product invariants.
