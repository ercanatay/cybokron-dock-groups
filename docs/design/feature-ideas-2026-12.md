# Research: feature ideas after 0.21.1

- **Date:** 2026-12-01. **Status:** research only. Nothing here is decided, designed or scheduled.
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

### High value

1. **Window layouts per group (H)** — L. Already designed (`window-layouts-and-cli-spec.md`,
   storage, wire and replacement drafts); the AX spike gate is still open. It is the most common
   feature of competing tools and the natural next step after Start. Needs Accessibility, so it
   must stay optional and fail closed.
2. **Current group in the menu bar** — S. Show the current group's emoji (optionally its name) in
   the menu bar item and an elapsed time. Uses state the app already has; no permission.
3. **Session timer on Start** — S/M. "Start Writing for 50 minutes": when the time is up, a
   notice offers Finish (never automatic quit; Finish hides as today). Reuses the trigger notice
   and delay machinery. Pomodoro users are a large audience.
4. **Time per group (local)** — S/M. Record Start→Finish durations on this Mac only, show today /
   this week in the group window, Clear History like Most Used. Off by default, no network, in
   the diagnostics report as counts only.
5. **Widgets and Control Center controls** — M. WidgetKit interactive widget and a macOS 26
   Control (Control Center / menu bar) that Start or Open a group through the existing App
   Intents. Same rules as Siri: anything that would quit asks or does nothing.
6. **Group switcher overlay** — M. ⌃⌥Tab-style HUD listing groups with Start/Open on release, like
   FlashSpace and GroupTab. Carbon hot key, no Accessibility.

### Medium value

7. **New trigger events** — M each. Power source (on battery / on power adapter, IOKit, no
   permission); calendar event starting with a chosen keyword (EventKit, asks for Calendar access
   only when added); Bluetooth audio device connecting (needs a permission review). Same notice,
   delay and never-quit rules as existing triggers.
8. **Raycast and Alfred extensions** — S. Thin wrappers over `cybokrondockgroups://` links and the
   CLI; also discovery/marketing. Bunch has one.
9. **Share one group** — S. Export a single group as a `.dockgroup` file (subset of the backup
   format, same import checks; browser profiles and shortcuts arrive unapproved).
10. **Websites in one new window** — S/M. Option on a group: Open All opens its websites as tabs of
    one new browser window instead of the front window. Browser-specific; same approval rules as
    private windows.
11. **Richer CLI status** — M. Current group and last command result; the CLI spec says this needs
    an authenticated local IPC design first.

### Lower value or risky

12. **Per-group appearance** (dark/light on Start, restore on Finish) — S, but changes a system
    setting; needs an explicit opt-in and a clear undo.
13. **Swap the real Dock per group** (DockFlow-style) — M, high risk: rewriting `com.apple.dock`
    and restarting the Dock already broke a test session (see the project's Dock test notes).
    Only worth it behind a spike with a full Dock backup and restore.
14. **iCloud sync of groups** — L. Needs CloudKit, conflict rules and a stance on per-Mac
    approvals (they must stay per Mac). Today's backup merge covers most of the need.
15. **Per-display groups** — L, depends on H.

## 3. Suggested next step

Pick 2–4 (menu bar current group, session timer, time per group) as a small, permission-free
release, and keep H moving through its spike in parallel. Each pick still needs its own spec with
DECISIONS, like the earlier features.
