# Localization keys

Every user-facing string of the app, by key, with its English text — the content of
[`Resources/en.lproj/Localizable.strings`](../Resources/en.lproj/Localizable.strings). Translations
live in `Resources/<language>.lproj/Localizable.strings` and must have exactly these keys, with the
same placeholders (`LocalizationTests` check both). Every key is translated in every language;
a section not yet translated would be marked *English only for now* (exempt until translated, the
app shows the English text instead) and its key prefixes listed in
`LocalizationTests.awaitingTranslation`.

- `%@` is text and `%ld` a number; `%1$@`, `%2$ld` … are numbered so a translation can reorder them.
- Keys ending in `.one` / `.other` are the singular (count 1) and plural text of a count.
- Keep as they are: the app name *Cybokron Dock Groups*, *DockGroups*, *GitHub*, *Siri*, key symbols
  (⌘ ⌥ ⇧ ⌃ ↩ ⌫ esc), file names and `?mode=force`.
- `core.invocation.*.phrase` are Siri phrases: translate them exactly as the App Shortcuts phrases
  of the same language (App Intents localization), or Siri won't recognize what Settings shows.

1239 keys.

## Shared: buttons, menu items and phrases used in several places

| Key | English |
| --- | --- |
| `common.ok` | OK |
| `common.cancel` | Cancel |
| `common.add` | Add |
| `common.copy` | Copy |
| `common.copied` | Copied |
| `common.close` | Close |
| `common.done` | Done |
| `common.install` | Install |
| `common.tryAgain` | Try Again |
| `common.openAll` | Open All |
| `common.hideAll` | Hide All |
| `common.closeAll` | Close All |
| `common.forceQuit` | Force Quit |
| `common.addApps` | Add Apps… |
| `common.addWebsite` | Add Website… |
| `common.showInFinder` | Show in Finder |
| `common.removeFromGroup` | Remove from Group |
| `common.moveTo` | Move to |
| `common.default` | Default |
| `common.auto` | Auto |
| `common.changelog` | Changelog |
| `common.links` | Links |
| `common.openReleasesPage` | Open Releases Page |
| `common.openPrivacySettings` | Open Privacy & Security… |
| `common.checkForUpdates` | Check for Updates… |
| `common.settings` | Settings… |
| `common.noLaunchesYet` | No launches tracked yet |
| `common.about` | About %@ |
| `common.hideApp` | Hide %@ |
| `common.quitApp` | Quit %@ |
| `common.versionShort` | v%@ |
| `common.update.installing` | Installing version %@… |
| `common.update.restarting` | Installed version %@ — restarting… |
| `common.appCount.one` | 1 app |
| `common.appCount.other` | %ld apps |
| `common.groupCount.one` | 1 group |
| `common.groupCount.other` | %ld groups |

## Menu bar item and its menu

| Key | English |
| --- | --- |
| `menuBar.groupsHeader` | Groups |
| `menuBar.noGroups` | No groups yet |
| `menuBar.manageGroups` | Manage Groups… |
| `menuBar.mostUsed.empty.tooltip` | Open apps as usual; the ones you open most will appear here. |
| `menuBar.mostUsed.show` | Show Most Used |
| `menuBar.mostUsed.show.tooltip` | Show your most opened apps in a popup. |
| `menuBar.checkForUpdates.tooltip` | Look for a newer version of %@ on GitHub. |
| `menuBar.mostUsed.app.tooltip.one` | Open %@. Opened once. |
| `menuBar.mostUsed.app.tooltip.other` | Open %1$@. Opened %2$ld times. |
| `menuBar.group.tooltip` | Show the apps in “%@”. Hold ⌥ to open them all at once, or ⇧⌥ to hide the running ones. |
| `menuBar.group.tooltip.shortcut` | Show the apps in “%1$@”. Hold ⌥ to open them all at once, or ⇧⌥ to hide the running ones. Shortcut: %2$@. |
| `menuBar.group.openAll` | Open All in “%@” |
| `menuBar.group.openAll.tooltip.one` | Open the app in “%@” |
| `menuBar.group.openAll.tooltip.other` | Open all %1$ld apps in “%2$@” |
| `menuBar.group.noApps` | “%@” has no apps yet. |
| `menuBar.group.hideAll` | Hide All in “%@” |
| `menuBar.group.hideAll.tooltip` | Hide the running apps in “%@”. Apps that aren't running stay closed. |

## Main menu (its shortcuts work while a window of the app is active)

| Key | English |
| --- | --- |
| `mainMenu.edit` | Edit |
| `mainMenu.undo` | Undo |
| `mainMenu.redo` | Redo |
| `mainMenu.cut` | Cut |
| `mainMenu.paste` | Paste |
| `mainMenu.selectAll` | Select All |
| `mainMenu.window` | Window |
| `mainMenu.minimize` | Minimize |

## Group popup over the Dock

| Key | English |
| --- | --- |
| `popup.openAll.help.group` | Open every app in this group; running apps come to the front. |
| `popup.openAll.help.mostUsed` | Open every app in this list; running apps come to the front. |
| `popup.hideAll.help.group` | Hide this group's running apps; apps that aren't running stay closed. |
| `popup.hideAll.help.mostUsed` | Hide this list's running apps; apps that aren't running stay closed. |
| `popup.closeAll.help.group` | Quit this group's running apps. ⌘-click to force quit without saving. |
| `popup.closeAll.help.mostUsed` | Quit this list's running apps. ⌘-click to force quit without saving. |
| `popup.summary.running` | %ld running |
| `popup.summary.byLaunches` | by launches |
| `popup.filter.noMatch.hint` | Press Delete or Esc to clear the filter. |
| `popup.empty.mostUsed.hint` | Open apps as usual to start building your history. |
| `popup.footer.sortAZ` | A→Z |
| `popup.footer.sortAZ.help` | Sort the apps in this group by name, A to Z. |
| `popup.footer.sortAZ.accessibility` | Sort A to Z |
| `popup.footer.filter.noMatch` | Filter: “%@”  ·  no match  ·  ⌫ or esc clears |
| `popup.footer.hint.mostUsed` | Ranked by how often you open them  ·  ⌘-click Close All to force quit |
| `popup.footer.hint.group` | Close All:  ⌥-click quits normally  ·  ⌘-click force quits |
| `popup.footer.drag.remove` | Release to remove %@ from this group |
| `popup.footer.drag.free` | Drop %@ on any cell; on another app to swap  ·  drag out to remove |
| `popup.footer.drag.ordered` | Drop to place %@  ·  drag out of the popup to remove it |
| `popup.cell.accessibility.website` | Website %@ |
| `popup.cell.hint.website` | Opens the website in your browser |
| `popup.cell.hint.running` | Brings the app to the front |
| `popup.cell.hint.open` | Opens the app |
| `popup.cell.help.openWebsite` | Open %@ in your browser. |
| `popup.cell.help.bringToFront` | Bring %@ to the front. |
| `popup.cell.help.openApp` | Open %@. |
| `popup.cell.help.missing` | %@ isn't on this Mac. |
| `popup.cell.help.drag.freeItem` | Drag to any cell or onto another item to swap them, or out of the popup to remove it from the group. |
| `popup.cell.help.drag.freeApp` | Drag to any cell or onto another app to swap them, or out of the popup to remove it from the group. |
| `popup.cell.help.drag.ordered` | Drag to reorder, or out of the popup to remove it from the group. |
| `popup.cell.help.drag.missing` | Drag it out of the popup to remove it from the group. |
| `popup.menu.open` | Open |
| `popup.menu.more` | More Actions |
| `popup.menu.copyURL` | Copy URL |
| `popup.accessibility.moveEarlier` | Move Earlier |
| `popup.accessibility.moveLater` | Move Later |

## Group window (Manage Groups…)

| Key | English |
| --- | --- |
| `groupWindow.empty.noGroups` | No Groups Yet |
| `groupWindow.empty.noSelection` | No Group Selected |
| `groupWindow.empty.noGroups.description` | Add a group to collect apps you use together. |
| `groupWindow.empty.noSelection.description` | Select a group to edit it. |
| `groupWindow.addGroup` | Add a Group |
| `groupWindow.rename.title` | Rename Group |
| `groupWindow.rename.confirm` | Rename |
| `groupWindow.rename.message` | Enter a new name for the group. |
| `groupWindow.delete.title` | Delete “%@”? |
| `groupWindow.delete.confirm` | Delete Group |
| `groupWindow.delete.message.standalone` | This removes the group and its app list, and its own Dock icon. The apps themselves aren't affected. |
| `groupWindow.delete.message` | This removes the group and its app list. The apps themselves aren't affected. |
| `groupWindow.sidebar.rename` | Rename… |
| `groupWindow.sidebar.delete` | Delete… |
| `groupWindow.sidebar.add.help` | Add a group |
| `groupWindow.sidebar.delete.help` | Delete the selected group |
| `groupWindow.addApps.problem.title` | Some apps couldn't be added |
| `groupWindow.section.group` | Group |
| `groupWindow.name` | Name |
| `groupWindow.emoji` | Emoji |
| `groupWindow.emoji.choose` | Choose… |
| `groupWindow.addWebsite.help` | Add a web link to this group. It opens in your default browser. |
| `groupWindow.sortAZ` | Sort A→Z |
| `groupWindow.sortAZ.help` | Sort the apps in this group by name, A to Z. Drag them to reorder by hand. |
| `groupWindow.showPopup` | Show Popup |
| `groupWindow.showPopup.help` | Show this group's popup over the Dock. |
| `groupWindow.hideAll.help` | Hide this group's running apps. Apps that aren't running stay closed. |
| `groupWindow.app.notFound` | Not found on this Mac · %@ |
| `groupWindow.app.remove.website` | Remove %@ from this group. |
| `groupWindow.app.remove` | Remove %@ from this group. The app itself isn't affected. |
| `groupWindow.section.dockTile` | Dock Tile |
| `groupWindow.tile.preview` | Preview |
| `groupWindow.tile.shows` | Shows |
| `groupWindow.tile.kind.grid` | App Icon Grid |
| `groupWindow.tile.background` | Background |
| `groupWindow.tile.backgroundColor` | Background Color |
| `groupWindow.tile.pinned` | Keep the tile pinned in the Dock |
| `groupWindow.tile.preview.accessibility` | Tile preview, %ld points |
| `groupWindow.section.standalone` | Standalone |
| `groupWindow.standalone.toggle` | Standalone Dock icon |
| `groupWindow.standalone.help` | Give this group its own app, with its own icon in the Dock. |
| `groupWindow.standalone.settingUp` | Setting up the Dock icon… |
| `groupWindow.standalone.removing` | Removing the Dock icon… |
| `groupWindow.standalone.groupApp` | Group App |
| `groupWindow.standalone.updateDockIcon` | Update Dock Icon |
| `groupWindow.standalone.updateDockIcon.help` | Restart the Dock with a fresh icon cache, so the tile shows the group's current icon. |
| `groupWindow.standalone.staleIcon` | The Dock still shows the previous icon. |
| `groupWindow.standalone.footer` | Gives the group its own small app, with the tile above as its icon, at the end of the Dock. Clicking it shows the group's popup (⌥-click opens all of its apps), even while %@ isn't running; right-clicking it lists the group's apps (Settings → Popup). Turning this off, deleting the group or dragging the icon out of the Dock removes that app. Adding or removing the icon restarts the Dock for a moment. |
| `groupWindow.section.popup` | Popup |
| `groupWindow.popup.columns` | Columns |
| `groupWindow.popup.maxRows` | Maximum Rows |
| `groupWindow.popup.appNames` | App Names |
| `groupWindow.popup.show` | Show |
| `groupWindow.popup.hide` | Hide |
| `groupWindow.popup.style` | Popup Style |
| `groupWindow.popup.style.minimal` | Minimal |
| `groupWindow.popup.style.full` | Full |
| `groupWindow.popup.position` | Position |
| `groupWindow.popup.footer` | “%@” follows the app-wide popup settings. |

## Picker choices

| Key | English |
| --- | --- |
| `choice.tileBackground.solid` | Solid |
| `choice.tileBackground.gradient` | Gradient |
| `choice.tileBackground.glass` | Glass |
| `choice.popupAnchor.dockCenter` | Centered Over the Dock |
| `choice.popupAnchor.dockIcon` | Above the Clicked Icon |
| `choice.theme.dark` | Dark |
| `choice.theme.light` | Light |
| `choice.theme.system` | Match System |

## Add Website sheet and window

| Key | English |
| --- | --- |
| `addWebsite.windowTitle` | Add Website |
| `addWebsite.title` | Add Website to “%@” |
| `addWebsite.address` | Address: |
| `addWebsite.address.accessibility` | Website address |
| `addWebsite.name` | Name: |
| `addWebsite.name.accessibility` | Website name, optional |
| `addWebsite.name.placeholder` | Optional |
| `addWebsite.hint` | Opens in your default browser. Leave the name empty to use the site's address. |
| `addWebsite.duplicate` | “%@” is already in this group. |

## Add Apps open panel

| Key | English |
| --- | --- |
| `appPicker.title` | Add Apps to Group |
| `appPicker.message` | Choose the apps to add to “%@”. |

## Alerts about apps that could not be opened, quit or hidden

| Key | English |
| --- | --- |
| `problems.launch.item` | • %1$@: %2$@ |
| `problems.launch.notFound` | not found on this Mac. |
| `problems.launch.opened` | opened. |
| `problems.quit.force` | Some apps in “%@” couldn't be force quit. |
| `problems.quit.graceful` | Some apps in “%@” couldn't be asked to quit. |
| `problems.hide` | Some apps in “%@” couldn't be hidden. |
| `problems.standalone.failed` | “%@” couldn't get its own Dock icon. |

## A standalone group's own app

| Key | English |
| --- | --- |
| `agent.damaged.title` | This group's app can't open its group. |
| `agent.damaged.message` | %1$@<br><br>In %2$@, turn Standalone off and on again for the group to rebuild its app. |
| `agent.error.groupMismatch` | The app's settings belong to another group. |

## Accessibility access

| Key | English |
| --- | --- |
| `accessibility.staleEntryHint` | Already switched on? After an update the entry may belong to the previous version: select %@, remove it with −, then add the app again with +. |

## Settings window

| Key | English |
| --- | --- |
| `settings.window.title` | Settings |

## Settings tabs

| Key | English |
| --- | --- |
| `settings.tab.popup` | Popup |
| `settings.tab.shortcuts` | Shortcuts & Siri |
| `settings.tab.updates` | Updates |
| `settings.tab.backup` | Backup |

## Settings → Language (at the top of the Popup tab)

`%1$@` in `general.language.system` is the name, in itself, of the language the system settings give
the app ("System (Türkçe)"); the other choices are language names in themselves and aren't translated.

| Key | English |
| --- | --- |
| `general.language` | Language |
| `general.language.system` | System (%1$@) |
| `general.language.restartNote` | The new language takes effect after the app restarts. |
| `general.language.restartNow` | Restart Now |

## Settings → Popup

| Key | English |
| --- | --- |
| `settings.popup.theme` | Theme |
| `settings.popup.frostedGlass` | Frosted glass background |
| `settings.popup.appearance.header` | Popup Appearance |
| `settings.popup.appearance.footer` | The theme applies to the popup only; this window follows your macOS appearance. |
| `settings.popup.columns` | Columns |
| `settings.popup.columns.detail` | Auto keeps the standard popup width; a number makes the popup only as wide as the group needs. |
| `settings.popup.maxRows` | Maximum rows |
| `settings.popup.maxRows.detail` | Limits the popup's height; larger groups scroll. |
| `settings.popup.showNames` | Show app names |
| `settings.popup.minimal` | Minimal popup |
| `settings.popup.minimal.detail` | Shows only the apps and a menu button, without the header and footer. |
| `settings.popup.position` | Position |
| `settings.popup.position.detail` | Above the clicked icon opens a popup over its group's Dock icon, or under the menu bar icon when chosen from its menu. Popups opened with a shortcut, a link or Siri stay centered over the Dock. |
| `settings.popup.layout.header` | Popup Layout |
| `settings.popup.layout.footer` | These are the defaults for every group. Each group can override them under Manage Groups. |
| `settings.popup.freeLayout` | Free layout |
| `settings.popup.freeLayout.detail` | Apps stay in the cell you drag them to, and the others don't move; dropping an app on another swaps the two. |
| `settings.popup.arranging.header` | Arranging Apps |
| `settings.popup.arranging.footer` | Off, a group's apps fill the popup in order and make room when you move one. A→Z in the popup sorts a group by name either way. |
| `settings.popup.restoreWindows` | Restore windows when reopening an app that is running |
| `settings.popup.restoreWindows.detail` | Clicking a running app brings back its hidden and minimized windows, as clicking it in the Dock does. Off, the app only comes to the front. |
| `settings.popup.runningApps.header` | Running Apps |
| `settings.popup.dockMenus` | Menu on group Dock icons |
| `settings.popup.dockMenus.detail` | Right-click a standalone group's Dock icon for its apps, Open All, Hide All and Close All, once the icon was clicked. Its app then shows as running in the Dock and in ⌘-Tab. |
| `settings.popup.standaloneIcons.header` | Standalone Dock Icons |
| `settings.popup.ax.granted` | Accessibility access granted: minimized windows come back too |
| `settings.popup.ax.required` | Restoring minimized windows requires Accessibility access |
| `settings.popup.ax.detail` | Allow %@ under Privacy & Security → Accessibility. Until then, hidden apps still come back, and apps are asked to reopen as from the Dock. Standalone group icons need the access for their own apps. |

## Settings → Shortcuts & Siri

| Key | English |
| --- | --- |
| `settings.shortcuts.enable` | Open group popups with keyboard shortcuts |
| `settings.shortcuts.modifiers` | Modifier keys |
| `settings.shortcuts.keys` | Shortcut keys |
| `settings.shortcuts.keys.detail` | Hold these keys and press 1 for the first group, 2 for the second, and so on. Press it again to close the popup. |
| `settings.shortcuts.header` | Keyboard Shortcuts |
| `settings.shortcuts.ax.granted` | Works in every app |
| `settings.shortcuts.ax.needed` | Needs Accessibility access |
| `settings.shortcuts.ax.detail` | To notice the shortcuts while you work in other apps, allow %@ under Privacy & Security → Accessibility. Until then they work only while its popup or a window of it is active. |
| `settings.shortcuts.noGroups` | No groups yet. |
| `settings.shortcuts.assigned.header` | Assigned Groups |
| `settings.shortcuts.assigned.footer.limit` | Only the first nine groups have shortcuts. Drag groups in Manage Groups to change the order. |
| `settings.shortcuts.assigned.footer` | Shortcuts follow the order of the groups in Manage Groups. |
| `settings.shortcuts.siri.group` | Group |
| `settings.shortcuts.siri.quoted` | “%@” |
| `settings.shortcuts.siri.noGroups` | Add a group to see what to ask Siri for it. |
| `settings.shortcuts.openShortcuts` | Open Shortcuts |
| `settings.shortcuts.shortcutsApp` | Shortcuts app |
| `settings.shortcuts.shortcutsApp.detail` | Launch Group, Quit Group, Show Group, New Group from Open Apps and Add Open Apps to Group are actions in Shortcuts and Spotlight: add them to your own shortcuts, with your own trigger. |
| `settings.shortcuts.siri.header` | Siri and Shortcuts |
| `settings.shortcuts.siri.footer` | Ask Siri with these words, by voice or by typing. They use the group's current name; shortcuts you build keep working after a rename. |
| `settings.shortcuts.links.noGroups` | Add a group to see its links. |
| `settings.shortcuts.copy.help` | Copy “%@” to the clipboard. |

## Settings → Most Used

| Key | English |
| --- | --- |
| `settings.mostUsed.show` | Show Most Used in the menu bar |
| `settings.mostUsed.appsShown` | Apps shown |
| `settings.mostUsed.appsShown.detail` | The most opened apps, in the menu and in the Most Used popup. |
| `settings.mostUsed.sessionLength` | Session length |
| `settings.mostUsed.together` | Opened together within |
| `settings.mostUsed.together.detail` | Apps opened within this time of each other count as used together, which moves them up a little. |
| `settings.mostUsed.footer.recording` | Apps are ranked by how often you open them, from the Dock, Finder, Spotlight or a group. Launches are counted only while Most Used is shown; turning it off keeps the history. |
| `settings.mostUsed.recorded` | Recorded |
| `settings.mostUsed.clear` | Clear History… |
| `settings.mostUsed.history` | History |
| `settings.mostUsed.history.detail` | Stored on this Mac only, in usage-stats.json and usage-cooccurrence.json in Application Support. |
| `settings.mostUsed.usageHistory.header` | Usage History |
| `settings.mostUsed.clear.confirm.title` | Clear the usage history? |
| `settings.mostUsed.clear.confirm.button` | Clear History |
| `settings.mostUsed.clear.confirm.message` | The Most Used list starts over, and so does the time per group. Your groups and apps aren't affected. |
| `settings.mostUsed.summary.none` | No launches yet |
| `settings.mostUsed.summary.launches.one` | 1 launch |
| `settings.mostUsed.summary.launches.other` | %ld launches |
| `settings.mostUsed.summary` | %1$@ of %2$@ |

## Settings → Updates

| Key | English |
| --- | --- |
| `settings.updates.automatic` | Automatically check for updates |
| `settings.updates.currentVersion` | Current version |
| `settings.updates.lastChecked` | Last checked |
| `settings.updates.checkNow` | Check Now |
| `settings.updates.otherVersions` | Other Versions… |
| `settings.updates.footer` | Checks the project's GitHub releases at launch and every 6 hours; only the app's version number is sent along. A new version is installed only after you choose Download and Install. Other Versions… installs any published release, older or newer; going back skips the newer ones in automatic checks. |
| `settings.updates.viewChangelog` | View Changelog |
| `settings.updates.latestPath` | Back on the latest path: every newer release is offered |
| `settings.updates.skipped` | Skipped newer versions: %@ |
| `settings.updates.clear` | Clear |
| `settings.updates.clear.help` | Let automatic checks offer these versions again |
| `settings.updates.never` | Never |
| `settings.updates.status.idle` | Not checked since the app started |
| `settings.updates.status.checking` | Checking… |
| `settings.updates.status.upToDate` | You're up to date (v%@) |
| `settings.updates.status.available` | Version %@ is available |
| `settings.updates.showUpdate` | Show Update… |

## Settings → Updates → Other Versions…

| Key | English |
| --- | --- |
| `settings.otherVersions.title` | Other Versions |
| `settings.otherVersions.intro` | Install any published release of %@, older or newer. The app quits and reopens as the version you pick. |
| `settings.otherVersions.releasesLink` | Open Releases Page on GitHub |
| `settings.otherVersions.loading` | Loading releases from GitHub… |
| `settings.otherVersions.none` | GitHub lists no published releases. |
| `settings.otherVersions.current` | Current |
| `settings.otherVersions.noDownload` | No download |
| `settings.otherVersions.install.help` | Install version %@ |
| `settings.otherVersions.install.noImage` | This release has no disk image to install from. |
| `settings.otherVersions.confirm.title` | Install version %@? |
| `settings.otherVersions.confirm.quits` | %1$@ quits and reopens as version %2$@. |
| `settings.otherVersions.confirm.cantUpdate` | Version %@ can't update itself: to come back, download a newer version from the releases page. |
| `settings.otherVersions.confirm.skips` | Automatic checks then skip the newer versions (%@); Check for Updates… still offers them. |
| `settings.otherVersions.confirm.older` | An older version may not know about features added since; consider exporting a backup first (Settings → Backup). |
| `settings.otherVersions.confirm.upgrade` | Skipped versions are cleared, so automatic checks offer every newer release again. |

## Settings → Backup

| Key | English |
| --- | --- |
| `settings.backup.export.button` | Export Settings… |
| `settings.backup.export` | Export |
| `settings.backup.export.detail` | Saves your groups and settings to a .dockgroups file. |
| `settings.backup.import.button` | Import Settings… |
| `settings.backup.import` | Import |
| `settings.backup.import.detail` | Replaces your groups and settings with the ones in a backup file, or merges the backup's new groups into yours. |
| `settings.backup.footer` | The backup holds your groups, their apps and every setting. Most Used launch counts aren't included. The file stays wherever you save it. |
| `settings.backup.status.exported` | Exported to “%@” |
| `settings.backup.status.restored` | Restored %1$@ with %2$@ |
| `settings.backup.status.merged` | Merged %@ from the backup |
| `settings.backup.status.mergedSkipped` | Merged %1$@ from the backup; %2$ld already here |
| `settings.backup.exportPanel.title` | Export Settings |
| `settings.backup.exportPanel.message` | Save your groups and settings to a backup file. |
| `settings.backup.exportFailed` | The settings couldn't be exported |
| `settings.backup.importPanel.title` | Import Settings |
| `settings.backup.importPanel.message` | Choose a %@ backup to restore. |
| `settings.backup.readFailed` | The file couldn't be read |
| `settings.backup.confirm.title` | Import the groups and settings in this backup? |
| `settings.backup.confirm.replaceAll` | Replace All |
| `settings.backup.confirm.merge` | Merge |
| `settings.backup.restoreFailed` | The backup couldn't be restored |
| `settings.backup.restoreFailed.kept` | %@ Your current groups and settings were kept. |
| `settings.backup.mergeFailed` | The backup couldn't be merged |
| `settings.backup.mergeFailed.kept` | %@ Your current groups were kept. |
| `settings.backup.rejected.notABackup` | Choose a .dockgroups file made with Export Settings…. Nothing was changed. |
| `settings.backup.rejected.newer` | Nothing was changed. |
| `settings.backup.confirm.noGroups` | The backup has no groups. |
| `settings.backup.confirm.noGroups.exported` | The backup has no groups, exported %@. |
| `settings.backup.confirm.contents` | The backup has %1$@ with %2$@. |
| `settings.backup.confirm.contents.exported` | The backup has %1$@ with %2$@, exported %3$@. |
| `settings.backup.confirm.replace` | Replace All uses the backup's groups and settings instead of yours. |
| `settings.backup.confirm.replaced.one` | 1 current group with the same name as a group in the backup will be replaced by it. |
| `settings.backup.confirm.replaced.other` | %ld current groups with the same name as a group in the backup will be replaced by it. |
| `settings.backup.confirm.removed.one` | 1 current group not in the backup will be removed. |
| `settings.backup.confirm.removed.other` | %ld current groups not in the backup will be removed. |
| `settings.backup.confirm.replaceSettings` | Your settings (popup, shortcuts, Most Used and updates) will be replaced too. |
| `settings.backup.confirm.merge.nothing` | Merge keeps your groups and settings and adds nothing. |
| `settings.backup.confirm.merge.allHere` | Merge keeps your groups and settings; every group in the backup is already here, so it adds nothing. |
| `settings.backup.confirm.merge.adds` | Merge keeps your groups and settings and adds %1$@ with %2$@ from the backup. |
| `settings.backup.confirm.skipped.one` | 1 group already here (same name) will be skipped. |
| `settings.backup.confirm.skipped.other` | %ld groups already here (same name) will be skipped. |
| `settings.backup.confirm.final` | The Most Used launch counts are kept. A copy of your current files is saved next to them in Application Support. This can't be undone. |

## Settings → Backup → Diagnostics

| Key | English |
| --- | --- |
| `settings.diagnostics.save` | Save to File… |
| `settings.diagnostics.export` | Export Diagnostics |
| `settings.diagnostics.export.detail` | A text report to attach to a GitHub issue or a support request. |
| `settings.diagnostics.header` | Diagnostics |
| `settings.diagnostics.footer` | Lists the app and macOS versions, your Mac's model, where the app is installed, Accessibility access, your settings, update checks, your group names with their app counts, and recent errors. It doesn't list the apps in your groups. Nothing is sent anywhere. |
| `settings.diagnostics.copied` | Diagnostics copied to the clipboard |
| `settings.diagnostics.saved` | Saved to “%@” |
| `settings.diagnostics.failed` | The report couldn't be saved: %@ |
| `settings.diagnostics.panel.title` | Save Diagnostics |
| `settings.diagnostics.panel.message` | Save the diagnostics report as a text file, e.g. to attach to a GitHub issue. |
| `settings.diagnostics.panel.prompt` | Save |

## Settings → Changelog (fully translated)

| Key | English |
| --- | --- |
| `changelog.tab` | Changelog |
| `changelog.currentVersion` | Current version: %@ |
| `changelog.refresh` | Refresh |
| `changelog.refresh.help` | Load the latest release notes from GitHub |
| `changelog.lastUpdated` | Last updated %@ |
| `changelog.header` | Release Notes |
| `changelog.footer` | From the project's GitHub releases. A copy stays on this Mac, so the notes show offline too. |
| `changelog.latest` | Latest |
| `changelog.installed` | Installed |
| `changelog.prerelease` | Pre-release |
| `changelog.noNotes` | No release notes for this version. |
| `changelog.loading` | Loading release notes from GitHub… |
| `changelog.unavailable` | Release notes unavailable |
| `changelog.error.cached` | Could not load release notes — showing cached copy. |
| `changelog.retry` | Click Refresh to try again. |
| `changelog.openRelease` | View on GitHub |

## Software Update window

| Key | English |
| --- | --- |
| `updateWindow.title` | Software Update |
| `updateWindow.checking` | Checking for updates… |
| `updateWindow.upToDate.title` | You're up to date! |
| `updateWindow.upToDate.message` | %1$@ %2$@ is the newest version available. |
| `updateWindow.available.title` | A new version of %@ is available! |
| `updateWindow.available.message` | Version %1$@ is available — you have %2$@. |
| `updateWindow.available.noImage` | This release has no disk image for automatic installation; download it from its release page. |
| `updateWindow.available.question` | Would you like to download and install it now? |
| `updateWindow.skip` | Skip This Version |
| `updateWindow.remindLater` | Remind Me Later |
| `updateWindow.openReleasePage` | Open Release Page |
| `updateWindow.downloadAndInstall` | Download and Install |
| `updateWindow.downloading` | Downloading version %@… |
| `updateWindow.restartsWhenDone` | %@ restarts when it's done. |
| `updateWindow.reopening` | %@ is reopening. |
| `updateWindow.dryRun.title` | Dry run finished |
| `updateWindow.dryRun.message` | Version %1$@ was downloaded, verified and copied to %2$@. Nothing was replaced. |
| `updateWindow.checkFailed` | Couldn't check for updates |
| `updateWindow.installFailed` | Version %@ couldn't be installed |
| `updateWindow.link.releases` | Releases |
| `updateWindow.link.releasePage` | Release Page |
| `updateWindow.releaseNotes` | Release Notes |
| `updateWindow.releaseNotes.none` | This release has no notes. |
| `updateWindow.relaunchFailed` | Version %@ is installed, but the app couldn't restart itself. Quit it and open it again. |

## About window

| Key | English |
| --- | --- |
| `about.section.findMe` | Find Me Online |
| `about.section.support` | Support This Project |
| `about.section.books` | My Books |
| `about.section.software` | My Open Source Software |
| `about.fullList` | Full list at github.com/ercanatay |
| `about.section.blogs` | Medium Blogs |
| `about.icon.accessibility` | %@ icon |
| `about.version` | Version %@ · open source, MIT License |
| `about.website` | Website |
| `about.sourceCode` | Source Code |
| `about.license` | License |
| `about.reportBug` | Found a bug? Open an issue |
| `about.inspiredBy` | Inspired by the functionality of DockGroups. %@ is an independent, original implementation written from scratch; it contains no code or artwork from DockGroups. |
| `about.project.dockGroups` | This app · Dock groups for macOS |
| `about.project.intelComputerUse` | Native macOS desktop automation for Intel Macs via MCP. |
| `about.project.exchangeRate` | PHP/MySQL exchange rate & portfolio tracker with live scrape + GitHub release updates. |
| `about.project.backlinkChecker` | Check anchors, dofollow/nofollow and HTTP statuses of backlinks. |
| `about.project.consentManager` | YOOtheme Pro 5 Consent Manager translations plugin (WordPress.org). |
| `about.project.antigravityUpdater` | Lightweight macOS updater for Antigravity Tools, 21 languages. |
| `about.project.widgetVisibility` | Jetpack-free WP plugin for widget visibility with descendant support. |
| `about.project.forbiddenContent` | Detects forbidden keywords (e.g. 'Casino') in post titles — like a WP audit checker. |
| `about.project.limitGuard` | Codex usage limits in the menu bar |

## Siri phrases and link titles shown in Settings → Shortcuts & Siri (keep the phrases identical to the App Shortcuts phrases of the same language)

| Key | English |
| --- | --- |
| `core.invocation.showGroup` | Show Group |
| `core.invocation.showGroup.phrase` | Show %1$@ in %2$@ |
| `core.invocation.launchGroup` | Launch Group |
| `core.invocation.launchGroup.phrase` | Launch %1$@ in %2$@ |
| `core.invocation.quitGroup` | Quit Group |
| `core.invocation.quitGroup.phrase` | Quit %1$@ in %2$@ |
| `core.invocation.showPopup` | Show Popup |
| `core.invocation.openAll` | Open All |
| `core.invocation.hideAll` | Hide All |
| `core.invocation.closeAll` | Close All |

## Messages from the app's core: errors, the Most Used name, the default group name

| Key | English |
| --- | --- |
| `core.launch.noBrowser` | No web browser is set up to open it. |
| `core.launch.notOpened` | The app wasn't opened. |
| `core.group.defaultName` | New Group |
| `core.website.error.empty` | Enter a web address. |
| `core.website.error.invalid` | This isn't a valid web address. |
| `core.website.error.scheme` | Only http and https addresses can be added, not “%@:”. |
| `core.website.error.credentials` | Remove the user name and password from the address. |
| `core.persistence.groups.newer` | The groups file was saved by a newer version of Cybokron Dock Groups (format %ld). |
| `core.backup.error.notABackup` | This file isn't a Cybokron Dock Groups backup. |
| `core.backup.error.newer` | This backup was made with a newer version of Cybokron Dock Groups (backup format %ld). Update the app to restore it. |
| `core.persistence.usage.newer` | The usage statistics were saved by a newer version of Cybokron Dock Groups (format %ld). |
| `core.agent.configuration.newer` | The group's settings were saved by a newer version of Cybokron Dock Groups (format %ld). |
| `core.agent.error.icon` | The group's icon couldn't be drawn. |
| `core.agent.error.bundleWrite` | The group's app couldn't be created: %@ |
| `core.agent.error.toolMissing` | A system tool this needs is missing: %@. |
| `core.agent.error.signing` | macOS requires every app to be code-signed, and signing the group's app failed on this Mac, so nothing was installed. |
| `core.agent.error.registration` | macOS didn't register the group's app: %@ |
| `core.agent.error.hostUnavailable` | Cybokron Dock Groups couldn't read its own executable: %@ |
| `core.agent.error.noExecutable` | The app has no executable. |
| `core.dock.saveFailed` | The Dock's settings couldn't be changed. |
| `core.store.loadFailed.title` | Your groups couldn't be loaded |
| `core.store.loadFailed.kept` | %1$@ Starting with an empty group list. A copy was kept at “%2$@”. |
| `core.store.loadFailed.empty` | %@ Starting with an empty group list. |
| `core.store.loadFailed.suspended` | %@ To protect the existing file, changes won't be saved until the app is restarted. |
| `core.store.saveFailed.title` | Your changes couldn't be saved |
| `core.preferences.saveFailed` | Your settings couldn't be saved: %@ |
| `core.websiteIcon.accessibility` | Website |
| `core.update.check.notHTTP` | The answer wasn't HTTP. |
| `core.update.check.malformed` | The release information from GitHub couldn't be read. |
| `core.update.check.unsupportedTag` | The latest release (“%@”) isn't tagged with a version number. |
| `core.update.check.noRelease` | No release has been published yet. |
| `core.update.check.rateLimited` | GitHub is limiting requests right now. Try again in an hour. |
| `core.update.check.httpStatus` | GitHub answered with HTTP status %ld. |
| `core.update.check.network` | GitHub couldn't be reached: %@ |
| `core.update.check.noVersion` | This copy of the app has no version number, so it can't be compared. |
| `core.update.install.insecureURL` | The update's download address isn't secure (%@). |
| `core.update.install.downloadFailed` | The update couldn't be downloaded: %@ |
| `core.update.install.sizeMismatch` | The downloaded update is incomplete (%1$ld of %2$ld bytes). |
| `core.update.install.checksum` | The downloaded update doesn't match its published checksum, so it wasn't installed. |
| `core.update.install.mountFailed` | The update's disk image couldn't be opened: %@ |
| `core.update.install.appNotFound` | The update's disk image doesn't contain the app. |
| `core.update.install.wrongApp` | The update's disk image contains another app (%@). |
| `core.update.install.versionMismatch` | The downloaded app is version %1$@, but the release is %2$@. |
| `core.update.install.replaceFailed` | The new version couldn't be put in place, so the current one was kept: %@ |
| `core.update.install.rollbackFailed` | The update failed and the previous version couldn't be put back. It's kept at %@. |
| `core.update.location.translocated` | macOS runs this copy from a temporary read-only location. Move the app to your Applications folder, open it from there, and try again. |
| `core.update.location.notFound` | The running app wasn't found at %@. |
| `core.update.location.readOnly` | The app runs from a read-only volume, such as its disk image. Copy it to your Applications folder first. |
| `core.update.location.noPermission` | You don't have permission to replace the app in “%@”. Download the new version from the releases page instead. |
| `core.update.install.noFile` | The server sent no file. |
| `core.update.install.httpStatus` | HTTP status %ld. |
| `core.update.install.copyFailed` | Copying the app failed: %@ |
| `core.mostUsed.name` | Most Used |

## Question a `cybokrondockgroups://quit/…` link asks (fully translated)

| Key | English |
| --- | --- |
| `core.quitConfirmation.title` | All apps in “%@” will be quit. Continue? |
| `core.quitConfirmation.message` | A link opened by another app, a script or a web page asked to quit the running apps of this group. |
| `core.quitConfirmation.force` | Force quit: the apps end right away, and unsaved changes are lost. |
| `core.quitConfirmation.quit` | Quit Apps |
| `core.quitConfirmation.forceQuit` | Force Quit Apps |
| `core.quitConfirmation.cancel` | Cancel |

## Update installation: the downloaded app's code signature and notarization (fully translated)

| Key | English |
| --- | --- |
| `core.update.install.invalidSignature` | The downloaded app's code signature isn't valid, so it wasn't installed: %@ |
| `core.update.install.wrongSigner` | The downloaded app is signed by another developer (team %1$@ instead of %2$@), so it wasn't installed. |
| `core.update.install.notNotarized` | The downloaded app isn't notarized by Apple, so it wasn't installed: %@ |

## Settings → Updates → Other Versions…, while an update is under way (fully translated)

| Key | English |
| --- | --- |
| `settings.otherVersions.busy.title` | An update is under way |
| `settings.otherVersions.busy.message` | %@ is checking for or installing an update right now. Try again once it's finished. |

## Release notes cut short (fully translated)

| Key | English |
| --- | --- |
| `core.releaseNotes.truncated` | The release notes are longer than shown here; the release page has all of them. |

## Settings → Updates → Other Versions…, a version without the security fixes (fully translated)

| Key | English |
| --- | --- |
| `updates.otherVersions.preSafety.title` | This version lacks security fixes |
| `updates.otherVersions.preSafety.message` | Version %@ was released before important security fixes, such as stricter checks of the updates it installs. Install it only if you need it, and update to the latest version again afterwards. |

## Import Settings…, a file too large to be a backup (fully translated)

| Key | English |
| --- | --- |
| `core.backup.error.tooLarge` | This file is too large to be a Cybokron Dock Groups backup. |

## Group Settings: the popup's gear and the “Group Settings…” item of a group's menus (fully translated)

| Key | English |
| --- | --- |
| `group.settings.title` | Group Settings |
| `group.settings.menu` | Group Settings… |
| `group.settings.accessibilityHint` | Shows the name, apps, Dock tile and popup settings of “%@”. |

## What a group holds, apps and websites alike: the popup's summary line (“8 items · 3 running”) and the group window's group list (fully translated)

`common.appCount` stays for lists of apps only, such as Most Used.

| Key | English |
| --- | --- |
| `common.itemCount.one` | 1 item |
| `common.itemCount.other` | %ld items |

## Settings → Support: the About window's content in Settings (fully translated)

| Key | English |
| --- | --- |
| `settings.support.tab` | Support |

## Settings → Shortcuts & Siri: when the shortcut keys couldn't be registered as hot keys and are watched for instead (fully translated)

| Key | English |
| --- | --- |
| `shortcuts.hotkey.unavailable` | macOS couldn't reserve these keys for the shortcuts, so they're watched for instead: that needs Accessibility access, and the app in front receives the key press too. |

## Group items: files and folders, and why one can't be added, located or opened

| Key | English |
| --- | --- |
| `core.item.error.program` | “%@” is a program or script, so it can't be added as a file. |
| `core.item.error.notOpened` | wasn't opened, because programs and scripts open only as apps. |
| `core.item.error.noHandler` | No app on this Mac opens “%@”. |
| `core.item.error.volume` | It's on “%@”, which isn't connected. |
| `core.item.error.unchecked` | wasn't opened, because macOS didn't allow checking what it is. |
| `core.item.unchecked` | macOS didn't let the app check “%@”. |
| `core.item.locate.wrongKind` | “%@” isn't the same kind of item. |

## Group items in the app: the Items section and its Add menu, Add Files or Folders…, files and folders in the popup and the rows, missing items and Locate…, Quick Look, items that couldn't be opened, backup items left out

The group window's section was called “Apps”: `groupWindow.items.section`, `.empty` and `.moveHint`
replace `groupWindow.section.apps`, `groupWindow.apps.empty` and `groupWindow.apps.moveHint`, and
`item.problems.allFailed` / `.someFailed` replace `problems.launch.allFailed` / `.someFailed`
(the old keys are gone from every table).

| Key | English |
| --- | --- |
| `groupWindow.items.section` | Items |
| `groupWindow.items.add` | Add |
| `groupWindow.items.add.help` | Add apps, files, folders or a website to this group. |
| `groupWindow.items.empty` | Nothing here yet. Use “%@” to add apps, files, folders or a web link. |
| `groupWindow.items.moveHint` | To move an item to another group, drag it onto that group in the sidebar, or use %@ in its context menu. |
| `groupWindow.items.remove.file` | Remove %@ from this group. The file itself isn't affected. |
| `groupWindow.items.remove.folder` | Remove %@ from this group. The folder itself isn't affected. |
| `addItems.menu` | Add Files or Folders… |
| `addItems.title` | Add Files and Folders to Group |
| `addItems.message` | Choose files and folders to add to “%@”. Apps you choose are added as apps. |
| `addItems.problem.title` | Some items couldn't be added |
| `item.kind.file.accessibility` | File %@ |
| `item.kind.folder.accessibility` | Folder %@ |
| `item.action.quickLook` | Quick Look |
| `item.action.locate` | Locate… |
| `item.missing.help` | “%@” can't be found. It may have been moved, renamed or deleted. |
| `item.volume.help` | “%1$@” is on “%2$@”, which isn't connected. |
| `item.missing.row` | Can't be found · %@ |
| `item.volume.row` | On “%1$@”, which isn't connected · %2$@ |
| `item.unverified.row` | Can't check this location · %@ |
| `item.locate.message` | Choose where “%@” is now. Its details and place in the group are kept. |
| `item.locate.prompt` | Choose |
| `item.locate.duplicate` | “%@” is already in this group. |
| `item.locate.problem.title` | “%@” couldn't be located there |
| `item.problems.allFailed` | The items in “%@” couldn't be opened. |
| `item.problems.someFailed` | Some items in “%@” couldn't be opened. |
| `popup.item.hint.file` | Opens the file in its default app |
| `popup.item.hint.folder` | Opens the folder in Finder |
| `popup.item.help.openFile` | Open %@ in its default app. |
| `popup.item.help.openFolder` | Open the folder %@. |
| `settings.backup.leftOut.one` | 1 item in the backup was left out: it can't be opened safely. |
| `settings.backup.leftOut.other` | %ld items in the backup were left out: they can't be opened safely. |

## Settings → Updates → Other Versions…, a copy of the settings before going back

Added to every question about going back to an older version: `preferences.json` is copied aside as
`preferences.pre-downgrade-<time>.json` (the last three are kept), and the install goes on even if
that copy fails.

| Key | English |
| --- | --- |
| `settings.otherVersions.confirm.settingsCopy` | A copy of your settings is kept next to them (preferences.pre-downgrade-…json) and can be put back by hand if needed. |

## Settings → Updates → Other Versions…, going back to a version without files, folders and item details

Added to the install question when the groups hold files, folders or items with an alias, tags or
task notes; the groups file is copied aside as `groups.pre-downgrade-<time>.json` either way.

| Key | English |
| --- | --- |
| `updates.otherVersions.items.warning` | Version %@ can't show files, folders, aliases, tags or task notes. A copy of your groups is kept before it's installed; editing groups in that version drops these items' details. |

## Settings → Updates → Other Versions…, going back to a version without Start and Finish

Added to the install question when a group has Start or Finish settings other than the default, an
item has a launch delay or opener, or protected apps are set; the groups and preferences files are
copied aside as `groups.pre-downgrade-<time>.json` and `preferences.pre-downgrade-<time>.json` either way.

| Key | English |
| --- | --- |
| `updates.otherVersions.switching.warning` | Version %@ doesn't know Start and Finish, launch options or protected apps. Copies of your groups and settings are kept before it's installed; Close All there quits protected apps, and saving there drops these settings. |

## Settings → Updates → Other Versions…, going back to a version without group shortcuts

Added to the install question when going back to a version older than 0.9.0 while a group has a
keyboard shortcut, a group is archived, or a template exists; the groups and preferences files are
copied aside as `groups.pre-downgrade-<time>.json` and `preferences.pre-downgrade-<time>.json` either
way (`templates.json` is never opened by that version and needs no copy).

| Key | English |
| --- | --- |
| `updates.otherVersions.library.warning` | Version %@ doesn't know archived groups, group shortcuts or templates. Archived groups show there as ordinary groups, and editing groups there drops their shortcuts and which groups are archived. Copies of your groups and settings are kept before it's installed; templates stay for when you come back. |

## An item's alias, tags and task notes: the details editor, Edit Details…, the rows and the popup's tooltips

The group window's details editor opens from a row's ⓘ button and from **Edit Details…** in the
row's and the popup's context menus. A row shows an item's alias instead of its name, with
`item.details.originalName` below it; the popup's tooltips end with the same name, the tags and the
start of the notes (`popup.search.help.*`, joined with “ · ”).

| Key | English |
| --- | --- |
| `item.details.menu` | Edit Details… |
| `item.details.title` | Details of “%@” |
| `item.details.alias` | Alias |
| `item.details.alias.placeholder` | Another name, shown instead |
| `item.details.tags` | Tags |
| `item.details.tags.placeholder` | finance, q3 |
| `item.details.tags.hint` | Separate tags with commas. |
| `item.details.tags.limit` | Only the first %ld tags are kept. |
| `item.details.notes` | Task notes |
| `item.details.notes.placeholder` | What you use it for |
| `item.details.notes.count` | %1$ld of %2$ld characters |
| `item.details.button.help` | Alias, tags and task notes of %@ |
| `item.details.originalName` | Name: %@ |
| `item.details.hint` | Typing any of these in the popup finds this item. |
| `popup.search.help.tags` | Tags: %@ |
| `popup.search.help.notes` | Notes: %@ |

## The popup's filter by name, alias, tags and task notes, and an empty group

The popup finds items by name and alias first, then by tags and task notes; the footer says when
the selected item (the best match by default) was found by a tag or its notes. An empty group's
popup offers Add Apps… and Add Files or Folders… (`addItems.menu`), which open their panels in the
group window. `popup.search.footer.matches`, `popup.search.noMatch` and `item.group.empty` replace
`popup.footer.filter.matches`, `popup.filter.noMatch` and `common.noAppsInGroup` (the old keys are
gone from every table).

| Key | English |
| --- | --- |
| `popup.search.footer.matches` | Filter: “%@”  ·  ↩ opens the selected item  ·  esc clears |
| `popup.search.footer.tag` | Filter: “%1$@”  ·  tag “%2$@” of %3$@  ·  ↩ opens it  ·  esc clears |
| `popup.search.footer.notes` | Filter: “%1$@”  ·  in the task notes of %2$@  ·  ↩ opens it  ·  esc clears |
| `popup.search.noMatch` | No items match “%@” |
| `item.group.empty` | No items in this group yet |

## Starting or finishing a group from a link, Siri or Shortcuts when it would quit apps: the question asked first; an item not opened with the app chosen for it

The buttons reuse `core.quitConfirmation.quit` (Quit Apps) and `core.quitConfirmation.cancel`
(Cancel). Siri and Shortcuts show the title and the detail.

| Key | English |
| --- | --- |
| `core.switching.start.title.one` | Switch to “%@” and quit 1 app? |
| `core.switching.start.title.other` | Switch to “%1$@” and quit %2$ld apps? |
| `core.switching.start.detail` | “%1$@” is set to quit the apps of “%2$@” it doesn't use: %3$@. |
| `core.switching.finish.title.one` | Finish “%@” and quit 1 app? |
| `core.switching.finish.title.other` | Finish “%1$@” and quit %2$ld apps? |
| `core.switching.finish.detail` | Finishing “%1$@” quits %2$@. Protected apps stay open. |
| `core.switching.finish.detailWithNext` | Finishing “%1$@” quits %2$@. Protected apps and apps “%3$@” uses stay open. |
| `core.switching.confirmation.link` | A link opened by another app, a script or a web page asked for this. |
| `core.switching.confirmation.save` | Apps can still ask to save changes. |
| `core.switching.confirmation.quitAndSwitch` | Quit and Switch |
| `core.switching.confirmation.hideInstead` | Hide Instead |
| `core.switching.opener.refused` | wasn't opened with “%@”, because that app can't open it safely. |

## Start and Finish in the popup: the button, its tooltip (also of the menu bar menu's Start and Finish items and the group window's buttons), VoiceOver's label, the current group's marker

The button shows only its symbol (▶ / ■) in popups narrower than the standard width; its tooltip and VoiceOver label stay.

| Key | English |
| --- | --- |
| `popup.switching.current` | current |
| `popup.switching.start` | Start |
| `popup.switching.finish` | Finish |
| `popup.switching.start.accessibility` | Start %@ |
| `popup.switching.finish.accessibility` | Finish %@ |
| `popup.switching.help.start.leave` | Start: open this group's items and leave the other apps as they are. |
| `popup.switching.help.start.hideAll` | Start: open this group's items and hide all other apps. |
| `popup.switching.help.start.alone` | Start: open this group's items and make it the current group. |
| `popup.switching.help.start.quit` | Start: open this group's items and quit the apps of “%@” it doesn't use. |
| `popup.switching.help.start.hide` | Start: open this group's items and hide the apps of “%@”. |
| `popup.switching.help.finish.hide` | Finish: hide this group's apps. |
| `popup.switching.help.finish.hideAndShow` | Finish: hide this group's apps and show “%@” again. |
| `popup.switching.help.finish.quit` | Finish: quit this group's apps. |
| `popup.switching.help.finish.quitAndShow` | Finish: quit this group's apps and show “%@” again. |
| `popup.switching.help.finish.leave` | Finish: leave this group's apps open; it's no longer the current group. |
| `popup.switching.help.finish.leaveAndShow` | Finish: leave this group's apps open and show “%@” again. |

## Start and Finish in the menu bar menu: the current group and Finish above the groups, the ⌃⌥ alternate of each group

`menuBar.switching.startHint` is added after `menuBar.group.tooltip` (or `.shortcut`).

| Key | English |
| --- | --- |
| `menuBar.switching.current` | Current: %@ |
| `menuBar.switching.current.tooltip` | “%@” is the current group, the one started last. Choose it to show its popup. |
| `menuBar.switching.start` | Start “%@” |
| `menuBar.switching.finish` | Finish “%@” |
| `menuBar.switching.startHint` | Hold ⌃⌥ to start it. |

## Group window → Start and Finish

| Key | English |
| --- | --- |
| `groupWindow.switching.section` | Start and Finish |
| `groupWindow.switching.onStart` | When this group starts |
| `groupWindow.switching.onFinish` | When this group finishes |
| `groupWindow.switching.afterFinish` | After finishing |
| `groupWindow.switching.onStart.leaveOthers` | Leave other apps open |
| `groupWindow.switching.onStart.hidePreviousGroup` | Hide the previous group's apps |
| `groupWindow.switching.onStart.hideAllOtherApps` | Hide all other apps |
| `groupWindow.switching.onStart.quitPreviousGroup` | Quit the previous group's apps |
| `groupWindow.switching.onFinish.hideApps` | Hide its apps |
| `groupWindow.switching.onFinish.quitApps` | Quit its apps |
| `groupWindow.switching.onFinish.leaveApps` | Leave its apps open |
| `groupWindow.switching.afterFinish.showPreviousGroup` | Show the previous group |
| `groupWindow.switching.afterFinish.nothing` | Do nothing |
| `groupWindow.switching.quitWarning` | Quitting asks apps to quit; they can still ask to save changes. Links, Siri and Shortcuts ask you first. |
| `groupWindow.switching.protectedApps` | Protected Apps… |
| `groupWindow.switching.protectedApps.help` | Choose the apps that are never hidden or quit, in Settings → Switching. |
| `groupWindow.switching.current` | This is the current group. |
| `groupWindow.switching.notCurrent` | Start makes this the current group. |
| `groupWindow.switching.footer` | Start opens the group's items as Open All does and puts the group started before it away; Finish puts this group away. Protected apps, and apps both groups use, are never hidden or quit. |

## Settings → Switching: protected apps, what Start and Finish do, the current group; the alert about apps a transition left as they were

Add Apps… reuses `common.addApps`, the problem alert `groupWindow.addApps.problem.title`.

| Key | English |
| --- | --- |
| `settings.tab.switching` | Switching |
| `switching.protected.header` | Protected Apps |
| `switching.protected.empty` | No protected apps yet. |
| `switching.protected.addRunning` | Add a Running App |
| `switching.protected.addRunning.none` | No other running apps |
| `switching.protected.remove` | Stop protecting %@ |
| `switching.protected.footer` | Start, Finish and Close All never quit these apps, and switching groups never hides them. %@ and its groups' own apps are always protected, and Finder is never quit. |
| `switching.protected.full` | The list holds at most %ld apps. |
| `switching.protected.picker.title` | Add Protected Apps |
| `switching.protected.picker.message` | Choose apps that Start, Finish and Close All never quit. |
| `switching.start.header` | Start and Finish |
| `switching.start.summary` | Start opens a group's items as Open All does, then puts the group started before it away as the group's settings say: by default its apps are hidden, never quit. Finish hides the group's apps and shows the previous group again. Each group's settings are in its group window. |
| `switching.start.asking` | Links, Siri and Shortcuts ask first when a group is set to quit apps. |
| `switching.start.quitting` | Groups set to quit apps |
| `switching.current.label` | Current group |
| `switching.current.none` | None |
| `switching.current.previous` | Started before it |
| `switching.current.detail` | The current group is the one started last, until it's finished. It's forgotten when %@ quits. |
| `switching.problem.start` | Starting “%@” left some apps as they were. |
| `switching.problem.finish` | Finishing “%@” left some apps as they were. |
| `switching.problem.notHidden` | • %@: couldn't be hidden. |
| `switching.problem.notQuit` | • %@: couldn't be asked to quit. |
| `switching.problem.notShown` | • %@: couldn't be shown again. |

## Settings → Shortcuts & Siri: Start Group and Finish Group, their phrases and links

Keep `core.invocation.startGroup.phrase` and `core.invocation.finishGroup.phrase` identical to the first App Shortcuts phrase of Start Group and Finish Group in the same language. The two `settings.shortcuts.switching.` texts follow `settings.shortcuts.shortcutsApp.detail` and `settings.shortcuts.identityLinks.footer`.

| Key | English |
| --- | --- |
| `settings.shortcuts.switching.shortcutsApp.detail` | Start Group and Finish Group are there too. Nobody answers questions in an automation, so for groups you start or finish there, choose hiding rather than quitting. |
| `settings.shortcuts.switching.links.footer` | Start and finish links share the 5-second limit of launch and hide links, and ask first when the group is set to quit apps. |
| `core.invocation.startGroup` | Start Group |
| `core.invocation.startGroup.phrase` | Start %1$@ in %2$@ |
| `core.invocation.finishGroup` | Finish Group |
| `core.invocation.finishGroup.phrase` | Finish %1$@ in %2$@ |
| `core.invocation.startGroup.link` | Start |
| `core.invocation.finishGroup.link` | Finish |

## An item's launch options: the details editor's Opening part, Other…'s open panel and why an app isn't taken, the rows' captions and the popup's tooltips

`item.launch.delay.one` / `.other` are the delay menu's choices (`.none` is 0); `item.launch.help.delay.*` the popup's tooltip sentence. The rows' captions join their parts with “ · ” (`item.launch.row.delayAfterOpener` follows an app's name).

| Key | English |
| --- | --- |
| `item.launch.section` | Opening |
| `item.launch.openWith` | Open with |
| `item.launch.defaultApp` | Default App |
| `item.launch.defaultApp.named` | Default App (%@) |
| `item.launch.otherApp` | Other… |
| `item.launch.choice.notOnThisMac` | %@ (not on this Mac) |
| `item.launch.choice.refused` | %@ (can't open it) |
| `item.launch.delay` | Delay |
| `item.launch.delay.none` | None |
| `item.launch.delay.one` | 1 second |
| `item.launch.delay.other` | %ld seconds |
| `item.launch.delay.hint` | Open All and Start wait this long; clicking the item opens it right away. |
| `item.launch.picker.title` | Choose an App |
| `item.launch.picker.message` | Choose the app that opens “%@”. |
| `item.launch.picker.prompt` | Choose |
| `item.launch.help.openWith` | Open %1$@ with %2$@. |
| `item.launch.hint.openWith` | Opens it with %@ |
| `item.launch.help.delay.one` | Open All and Start open it after 1 second. |
| `item.launch.help.delay.other` | Open All and Start open it after %ld seconds. |
| `item.launch.status.notOnThisMac` | “%@” isn't on this Mac: the item opens with its default app. |
| `item.launch.status.refused` | “%@” can't open this item safely, so the item won't open. Choose another app. |
| `item.launch.refusal.notAnApp` | “%@” isn't an app that can open items. |
| `item.launch.refusal.unknown` | macOS doesn't know “%@” yet. Open it once, then choose it again. |
| `item.launch.refusal.runsItems` | “%@” runs what it opens, so it can't open this item. |
| `item.launch.refusal.notListed` | “%@” isn't one of the apps macOS lists for this item. |
| `item.launch.row.openerMissing` | Opens with %@ (not on this Mac: uses the default app) |
| `item.launch.row.opener` | Opens with %@ |
| `item.launch.row.delay` | After %ld s |
| `item.launch.row.delayAfterOpener` | after %ld s |

## Import Settings…: items whose chosen app was dropped because it runs what it opens

Added after `settings.backup.confirm.contents` (and `settings.backup.leftOut.*`).

| Key | English |
| --- | --- |
| `settings.backup.launchReset.one` | The launch settings of 1 item were reset: they named an app that runs files. |
| `settings.backup.launchReset.other` | The launch settings of %ld items were reset: they named apps that run files. |

## Settings → Switching → Focus: where a Focus filter is set up, and what the current Focus asks of the app

`switching.focus.status.*` is the “Now” line (`FocusFilterStatus`); `.finishes` follows `.start` when the filter finishes the group. The Focus filter's own texts in System Settings (its title, parameters and choices) are App Intents literals, in English, as the other intents' are.

| Key | English |
| --- | --- |
| `switching.focus.header` | Focus |
| `switching.focus.howTo` | A Focus can start a group when it turns on. In System Settings → Focus, choose a Focus, then Focus Filters → Add Filter → %@, and pick the group and what happens. |
| `switching.focus.openSettings` | Open Focus Settings… |
| `switching.focus.now` | Now |
| `switching.focus.footer` | A Focus only hides apps; it never quits them. It works while %@ is running. A Shortcuts automation that starts the group when the Focus turns on does the same. |
| `switching.focus.status.none` | No Focus asks Cybokron Dock Groups for anything right now. |
| `switching.focus.status.unknownGroup` | The current Focus names a group that no longer exists. |
| `switching.focus.status.start` | The current Focus starts “%@”. |
| `switching.focus.status.openAll` | The current Focus opens the items of “%@”. |
| `switching.focus.status.showPopup` | The current Focus shows the popup of “%@”. |
| `switching.focus.status.finishes` | When it turns off, the group is finished: its apps are hidden. |

## A group's own keyboard shortcut: what pressing it does, why keys can't be its shortcut, whether it works now, key names; the source line of a keyboard shortcut's question before Start or Finish quits apps

`%@` in the refusal and status texts is the shortcut as macOS writes it (“⌃⌥C”); keep the key symbols. `core.shortcut.key.*` name keys that print nothing; the app shows other keys with the keyboard layout's character.

| Key | English |
| --- | --- |
| `core.shortcut.action.showPopup` | Show the Popup |
| `core.shortcut.action.openAll` | Open All |
| `core.shortcut.action.startOrFinish` | Start (Finish when current) |
| `core.shortcut.refusal.tooFewModifiers` | Use at least two of Control (⌃), Option (⌥) and Command (⌘), so the shortcut doesn't take keys that apps and typing need. |
| `core.shortcut.refusal.keyNotAllowed` | Escape, Return, Tab, Space and Delete can't be part of a group shortcut. |
| `core.shortcut.refusal.reserved` | macOS uses %@. Choose another shortcut. |
| `core.shortcut.refusal.system` | macOS uses %@ (System Settings → Keyboard → Keyboard Shortcuts). Choose another shortcut. |
| `core.shortcut.refusal.number` | %1$@ shows the popup of group number %2$ld in the list (Settings → Shortcuts & Siri). Choose another shortcut, or change the number shortcuts' keys. |
| `core.shortcut.refusal.taken` | Another group already uses %@. |
| `core.shortcut.refusal.takenByGroup` | “%1$@” already uses %2$@. |
| `core.shortcut.status.on` | Works in every app while Cybokron Dock Groups is running. The app in front doesn't receive %@. |
| `core.shortcut.status.paused` | Paused while a shortcut is being recorded. |
| `core.shortcut.status.limit` | Off: at most %ld group shortcuts can be on at once. |
| `core.shortcut.status.unavailable` | Off: macOS didn't accept these keys (error %@). Another app may have reserved them. |
| `core.shortcut.status.number` | Off: %@ is also a number shortcut, which comes first. |
| `core.shortcut.status.taken` | Off: a group earlier in the list uses the same keys. |
| `core.shortcut.status.takenByGroup` | Off: “%@”, earlier in the list, uses the same keys. |
| `core.shortcut.status.system` | Off: macOS uses these keys (System Settings → Keyboard → Keyboard Shortcuts). |
| `core.shortcut.key.keypad` | Keypad %@ |
| `core.shortcut.key.space` | Space |
| `core.shortcut.key.code` | Key %ld |
| `core.switching.confirmation.shortcut` | A keyboard shortcut asked for this. |

## Duplicating, archiving and restoring groups: a duplicate's name, an archived group restored without its keyboard shortcut, archived groups and shortcuts in Import Settings…'s confirmation

`core.group.copyName*` name a duplicate (“Coding copy”, “Coding copy 2”); a duplicate of a duplicate counts on from the original's name, so keep `%1$@` the original name and `%2$ld` the number. `core.backup.library.*` are sentences added to the lines of Import Settings…'s confirmation.

| Key | English |
| --- | --- |
| `core.group.copyName` | %@ copy |
| `core.group.copyName.numbered` | %1$@ copy %2$ld |
| `core.archive.restore.noShortcut.title` | “%@” is back without its keyboard shortcut |
| `core.archive.restore.noShortcut.message` | “%1$@” uses %2$@ now. Choose another shortcut in “%3$@”'s settings. |
| `core.backup.library.archived.one` | It also has 1 archived group. |
| `core.backup.library.archived.other` | It also has %ld archived groups. |
| `core.backup.library.replacesArchived.one` | Your archived group is replaced too. |
| `core.backup.library.replacesArchived.other` | Your %ld archived groups are replaced too. |
| `core.backup.library.clearedShortcuts.one` | 1 group comes in without its keyboard shortcut: another group uses those keys. |
| `core.backup.library.clearedShortcuts.other` | %ld groups come in without their keyboard shortcut: other groups use those keys. |
| `core.persistence.groups.archivedUnsupported` | The archived groups can't be saved here. |

## Templates: a templates file that couldn't be loaded or saved, templates in Import Settings…'s confirmation

`core.templates.loadFailed.*` follow the title in the same alert; their first `%@` is why the file couldn't be read.

| Key | English |
| --- | --- |
| `core.templates.loadFailed.title` | Your templates couldn't be loaded |
| `core.templates.loadFailed.kept` | %1$@ Starting without templates. A copy was kept at “%2$@”. |
| `core.templates.loadFailed.empty` | %@ Starting without templates. |
| `core.templates.loadFailed.suspended` | %@ To protect the existing file, changes to templates won't be saved until the app is restarted. |
| `core.templates.saveFailed.title` | Your templates couldn't be saved |
| `core.persistence.templates.newer` | The templates file was saved by a newer version of Cybokron Dock Groups (format %ld). |
| `core.backup.library.templates.one` | It also has 1 template. |
| `core.backup.library.templates.other` | It also has %ld templates. |
| `core.backup.library.replacesTemplates.one` | Your template is replaced too. |
| `core.backup.library.replacesTemplates.other` | Your %ld templates are replaced too. |
| `core.backup.library.keepsTemplates` | It has no templates; yours are kept. |
| `core.backup.library.mergesTemplates.one` | It adds 1 template. |
| `core.backup.library.mergesTemplates.other` | It adds %ld templates. |

## A group's own keyboard shortcut in the app: the group window's Keyboard Shortcut section with its recorder, and Settings → Shortcuts & Siri → Group Shortcuts

Why keys can't be a shortcut, and whether a shortcut works, are `core.shortcut.*` texts. `settings.shortcuts.groups.renumber` follows the number shortcuts' footer.

| Key | English |
| --- | --- |
| `groupWindow.shortcut.section` | Keyboard Shortcut |
| `groupWindow.shortcut.label` | Shortcut |
| `groupWindow.shortcut.record` | Record Shortcut |
| `groupWindow.shortcut.recording` | Type a shortcut… |
| `groupWindow.shortcut.recordingHelp` | Press the keys: at least two of Control, Option and Command, and a key. Escape cancels; Delete removes the shortcut. |
| `groupWindow.shortcut.fieldHelp` | Click, then press the keys of a shortcut that works in every app. |
| `groupWindow.shortcut.remove` | Remove Shortcut |
| `groupWindow.shortcut.whenPressed` | When pressed |
| `groupWindow.shortcut.none` | No shortcut yet. Record one to show, open or start this group from any app. |
| `groupWindow.shortcut.startNote` | Starting or finishing asks first when it would quit apps; hiding, the default, doesn't ask. |
| `groupWindow.shortcut.accessibility` | Keyboard shortcut: %@ |
| `groupWindow.shortcut.accessibility.none` | Keyboard shortcut: none |
| `settings.shortcuts.groups.header` | Group Shortcuts |
| `settings.shortcuts.groups.none` | No group has its own shortcut yet. |
| `settings.shortcuts.groups.change` | Change… |
| `settings.shortcuts.groups.changeHelp` | Change the shortcut of “%@” in its settings. |
| `settings.shortcuts.groups.footer` | Each group can have its own shortcut, set in its settings. These keys work in every app while %@ is running, and the app in front doesn't receive them. |
| `settings.shortcuts.groups.renumber` | Archiving, deleting or moving a group renumbers the groups after it; a group's own keyboard shortcut stays the same. |

## Duplicate, archive and restore in the group window: the sidebar's menu items and Archived section, the standalone group's question, the archived group's summary, and Settings → Switching's Focus line for an archived group

The restore note (“… is back without its keyboard shortcut”) is `core.archive.restore.noShortcut.*`; Delete… reuses `groupWindow.delete.*`.

| Key | English |
| --- | --- |
| `groupWindow.archive.duplicate` | Duplicate |
| `groupWindow.archive.archive` | Archive |
| `groupWindow.archive.restore` | Restore |
| `groupWindow.archive.section` | Archived (%ld) |
| `groupWindow.archive.confirm.title` | Archive “%@”? |
| `groupWindow.archive.confirm.message` | Its own app and Dock icon are removed until you restore it. The group, its items and its settings are kept. |
| `groupWindow.archive.detail.archivedOn` | Archived on %@ |
| `groupWindow.archive.detail.archived` | Archived |
| `groupWindow.archive.detail.explanation` | Archived groups don't appear in the popup, the menu bar menu, Siri, links or Focus filters, and their keyboard shortcut is off. Restore the group to use or edit it. |
| `groupWindow.archive.detail.noItems` | No items |
| `groupWindow.archive.item.file` | %@ (file) |
| `groupWindow.archive.item.folder` | %@ (folder) |
| `groupWindow.archive.detail.shortcutOff` | %@ (off while archived) |
| `groupWindow.archive.detail.noShortcut` | None |
| `groupWindow.archive.detail.dockIcon` | Dock icon |
| `groupWindow.archive.detail.dockIconReturns` | Comes back when the group is restored |
| `groupWindow.archive.detail.restoreHelp` | Put the group back at the end of the list, with all its settings. |
| `groupWindow.archive.focusStatus` | The current Focus names “%@”, which is archived: it does nothing until you restore the group. |

## Templates in the group window: the + menu, Save as Template and Manage Templates

Rename…, Delete…, Cancel and Done reuse `groupWindow.sidebar.*` and `common.*`.

| Key | English |
| --- | --- |
| `templates.menu.newGroup` | New Group |
| `templates.menu.fromTemplate` | New Group from Template |
| `templates.menu.none` | No Templates |
| `templates.menu.manage` | Manage Templates… |
| `templates.menu.save` | Save as Template… |
| `templates.menu.help` | Add a group. Its menu also adds a group made from a template. |
| `templates.save.title` | Save “%@” as a Template |
| `templates.save.name` | Template name |
| `templates.save.message` | A template keeps the group's items, with their details and launch options, and its Dock tile, popup, and Start and Finish settings. Groups made from it don't get its keyboard shortcut or its own Dock icon. |
| `templates.save.confirm` | Save |
| `templates.save.limit` | You can keep up to %ld templates. Delete one in Manage Templates… first. |
| `templates.replace.title` | A template named “%@” already exists |
| `templates.replace.message` | Replace it with this group? Groups made from it before aren't affected. |
| `templates.replace.confirm` | Replace |
| `templates.manage.title` | Manage Templates |
| `templates.manage.empty` | No templates yet. To save one, choose Save as Template… in a group's menu in the sidebar. |
| `templates.manage.summary` | %1$@ · saved %2$@ |
| `templates.manage.newGroup.help` | Add a group made from “%@”. |
| `templates.manage.footer` | To change a template, make a group from it, edit the group, then save it as a template with the same name and replace it. |
| `templates.rename.title` | Rename Template |
| `templates.rename.message` | Enter a new name for the template. |
| `templates.rename.taken` | A template named “%@” already exists. Choose another name. |
| `templates.delete.title` | Delete the template “%@”? |
| `templates.delete.message` | Groups made from it aren't affected. |
| `templates.delete.confirm` | Delete Template |

## Settings → Backup: the import question's and status's lines about archived groups and templates

The backup's archived groups and templates themselves are counted by `core.backup.library.*` texts.

| Key | English |
| --- | --- |
| `settings.backup.library.merge.keeps` | Merge keeps your groups and settings. |
| `settings.backup.library.mergesArchived.one` | It adds 1 archived group. |
| `settings.backup.library.mergesArchived.other` | It adds %ld archived groups. |
| `settings.backup.library.status.archived.one` | Added 1 archived group |
| `settings.backup.library.status.archived.other` | Added %ld archived groups |
| `settings.backup.library.status.templates.one` | Added 1 template |
| `settings.backup.library.status.templates.other` | Added %ld templates |

## Capturing the open apps into a group: the suggested name, the open apps that can't be added, the limit, the "Add Open Apps" link's title in Settings → Shortcuts & Siri → Links, and the New Group from Open Apps Siri phrase in Settings → Shortcuts & Siri

`core.capture.name.more` is the name offered for a new group: the first app's name and how many other apps it has (“Xcode +3”). Keep the “+” form: it needs no plural forms in any language.

`%@` in `core.invocation.capture.newGroup.phrase` is the app's name. Keep the phrase identical to the first App Shortcuts phrase of New Group from Open Apps in the same language.

| Key | English |
| --- | --- |
| `core.capture.name.none` | Open Apps |
| `core.capture.name.more` | %1$@ +%2$ld |
| `core.capture.unavailable.one` | 1 open app can't be added here: it isn't an app bundle, or it runs from a temporary copy (move it to Applications first). |
| `core.capture.unavailable.other` | %ld open apps can't be added here: they aren't app bundles, or run from a temporary copy (move them to Applications first). |
| `core.capture.limit` | You can add up to %ld apps at once. |
| `core.invocation.capture.link` | Add Open Apps |
| `core.invocation.capture.newGroup` | New Group from Open Apps |
| `core.invocation.capture.newGroup.phrase` | Capture my open apps in %@ |

## Capturing the open apps in the app: the menu bar menu's New Group from Open Apps…, the group window's + menu and Add menu, an empty group's popup, and the review sheet

`%@` in `capture.sheet.title.add` and `capture.sheet.allInGroup` is the group's name; in `capture.sheet.footer`, the app's name. The captions (`capture.sheet.note.*`) stand next to an app's name in the list, joined with “ · ” when there are several. “Name” is the group's name field (`capture.sheet.name`) and the A-to-Z order (`capture.sheet.order.name`): translate each for its place.

| Key | English |
| --- | --- |
| `menuBar.capture.newGroup` | New Group from Open Apps… |
| `menuBar.capture.newGroup.tooltip` | Make a group of the apps that are open now. You choose which ones first. |
| `groupWindow.capture.newGroup` | New Group from Open Apps… |
| `groupWindow.capture.addOpenApps` | Add Open Apps… |
| `groupWindow.capture.addOpenApps.help` | Add apps that are open now to this group. |
| `popup.capture.addOpenApps` | Add Open Apps… |
| `capture.sheet.title.new` | New Group from Open Apps |
| `capture.sheet.title.add` | Add Open Apps to “%@” |
| `capture.sheet.name` | Name |
| `capture.sheet.header` | Open Apps (%ld) |
| `capture.sheet.order` | Order: |
| `capture.sheet.order.recentlyUsed` | Most Recently Used |
| `capture.sheet.order.name` | Name |
| `capture.sheet.windowsOnly` | Select only apps with open windows |
| `capture.sheet.windowsOnly.unavailable` | macOS didn't say which apps have open windows. |
| `capture.sheet.note.hidden` | Hidden |
| `capture.sheet.note.noWindows` | No open windows |
| `capture.sheet.note.protected` | Protected |
| `capture.sheet.note.inGroup` | In this group |
| `capture.sheet.selectAll` | Select All |
| `capture.sheet.selectNone` | Select None |
| `capture.sheet.create` | Create Group |
| `capture.sheet.add.one` | Add 1 App |
| `capture.sheet.add.other` | Add %ld Apps |
| `capture.sheet.footer` | Background apps, Finder and %@ aren't listed. Nothing is opened or quit. |
| `capture.sheet.empty` | No other apps are open. |
| `capture.sheet.allInGroup` | Every open app is already in “%@”. |

## Triggers (Core): why a trigger's occurrence was skipped or missed, the hourly budget, the limits, a trigger that can't run, a triggers file that couldn't be loaded or saved, going back to a version without triggers, and triggers in Import Settings…'s confirmation

The `core.trigger.skip.*` and `core.trigger.missed.*` texts complete a sentence ("Skipped today at 9:00: …", "Missed at 9:00: …"), so they start in lowercase.

| Key | English |
| --- | --- |
| `core.trigger.skip.paused` | triggers were paused |
| `core.trigger.skip.budget` | triggers ran too often and were paused |
| `core.trigger.skip.notNow` | you chose Not Now |
| `core.trigger.skip.noAnswer` | nobody answered |
| `core.trigger.skip.cooldown` | it ran less than a minute before |
| `core.trigger.skip.alreadyRanToday` | it already ran today |
| `core.trigger.skip.echo` | it came right after another automatic action |
| `core.trigger.skip.anotherTrigger` | another trigger ran instead |
| `core.trigger.skip.alreadyDone` | that had just been done |
| `core.trigger.skip.notCurrentGroup` | the group wasn't the current group |
| `core.trigger.skip.notStartedByTrigger` | the group wasn't started by this trigger |
| `core.trigger.skip.groupMissing` | the group no longer exists |
| `core.trigger.missed.macAsleep` | the Mac was asleep |
| `core.trigger.missed.appNotOpen` | the app wasn't open |
| `core.trigger.missed.sessionInactive` | another user was using the Mac |
| `core.trigger.budget.paused` | Triggers paused for an hour: they ran %ld times in an hour. |
| `core.trigger.limit.group` | A group can have up to %ld triggers. |
| `core.trigger.limit.total` | You can have up to %ld triggers. |
| `core.trigger.unsupported` | Made by a newer version of Cybokron Dock Groups: it doesn't run here. |
| `core.trigger.unrunnable` | Can't run: fix or remove it. |
| `core.trigger.persistence.newer` | The triggers file was saved by a newer version of Cybokron Dock Groups (format %ld). |
| `core.trigger.loadFailed.title` | Your triggers couldn't be loaded |
| `core.trigger.loadFailed.kept` | %1$@ Starting without triggers. A copy was kept at “%2$@”. |
| `core.trigger.loadFailed.empty` | %@ Starting without triggers. |
| `core.trigger.loadFailed.suspended` | %@ To protect the existing file, changes to triggers won't be saved until the app is restarted. |
| `core.trigger.saveFailed.title` | Your triggers couldn't be saved |
| `core.trigger.downgrade.notRun` | Version %@ doesn't run triggers. They're kept and run again after you update. |
| `core.trigger.downgrade.openAtLogin` | Cybokron Dock Groups still opens at login; turn that off in System Settings → General → Login Items. |
| `core.backup.triggers.one` | It has 1 trigger. It comes in turned off: turn it on in Settings → Triggers. |
| `core.backup.triggers.other` | It has %ld triggers. They come in turned off: turn them on in Settings → Triggers. |
| `core.backup.triggers.merges.one` | It adds 1 trigger, turned off. |
| `core.backup.triggers.merges.other` | It adds %ld triggers, turned off. |

## Triggers (Core): a trigger's rule as its row and the notice show it, and what happened the last time it came

A rule is its event and its action joined ("At 9:00 on weekdays: start"), so the `core.trigger.summary.action.*` texts start in lowercase; the `core.trigger.lastRun.todayAt` / `yesterdayAt` texts fill the `%1$@` of the last-run lines ("Last ran today at 9:00: …"). Times come from the locale's own format, weekday names from the calendar.

| Key | English |
| --- | --- |
| `core.trigger.summary.time.everyDay` | At %@ every day |
| `core.trigger.summary.time.weekdays` | At %@ on weekdays |
| `core.trigger.summary.time.weekends` | At %@ on weekends |
| `core.trigger.summary.time.days` | At %1$@ on %2$@ |
| `core.trigger.summary.login` | At login |
| `core.trigger.summary.appOpens` | When %@ opens |
| `core.trigger.summary.application.opens` | When %@ opens |
| `core.trigger.summary.application.closes` | When %@ closes |
| `core.trigger.summary.screensWake` | When the screens wake |
| `core.trigger.summary.screensSleep` | When the screens sleep |
| `core.trigger.summary.unsupported` | A trigger made by a newer version |
| `core.trigger.summary.display.anyConnects` | When a display connects |
| `core.trigger.summary.display.anyDisconnects` | When a display disconnects |
| `core.trigger.summary.display.connects` | When “%@” connects |
| `core.trigger.summary.display.disconnects` | When “%@” disconnects |
| `core.trigger.summary.displays.connected` | When these displays are connected |
| `core.trigger.summary.displays.disconnected` | When these displays are no longer connected |
| `core.trigger.summary.wifi.joins` | When the Mac joins “%@” |
| `core.trigger.summary.wifi.leaves` | When the Mac leaves “%@” |
| `core.trigger.summary.ethernet.connects` | When Ethernet connects |
| `core.trigger.summary.ethernet.disconnects` | When Ethernet disconnects |
| `core.trigger.summary.vpn.connects` | When a VPN connects |
| `core.trigger.summary.vpn.disconnects` | When a VPN disconnects |
| `core.trigger.summary.action.showPopup` | show the popup |
| `core.trigger.summary.action.openAll` | open all |
| `core.trigger.summary.action.start` | start |
| `core.trigger.summary.action.finish` | finish |
| `core.trigger.summary.ruleFinishing` | %1$@: %2$@, finish when it ends |
| `core.trigger.summary.rule` | %1$@: %2$@ |
| `core.trigger.lastRun.todayAt` | today at %@ |
| `core.trigger.lastRun.yesterdayAt` | yesterday at %@ |
| `core.trigger.lastRun.never` | Not run yet. |
| `core.trigger.lastRun.recently` | recently |
| `core.trigger.lastRun.started` | Last ran %1$@: started “%2$@”. |
| `core.trigger.lastRun.opened` | Last ran %1$@: opened “%2$@”. |
| `core.trigger.lastRun.shown` | Last ran %1$@: showed “%2$@”. |
| `core.trigger.lastRun.finished` | Last ran %1$@: finished “%2$@”. |
| `core.trigger.lastRun.skipped` | Skipped %1$@: %2$@. |
| `core.trigger.lastRun.missed` | Missed %1$@: %2$@. |

## Triggers: the New Trigger / Edit Trigger sheet

| Key | English |
| --- | --- |
| `triggers.editor.title.new` | New Trigger for “%@” |
| `triggers.editor.title.edit` | Edit Trigger |
| `triggers.editor.when` | When |
| `triggers.editor.application.label` | Application |
| `triggers.editor.application.none` | No app selected |
| `triggers.editor.application.choose` | Choose… |
| `triggers.editor.application.title` | Choose Application |
| `triggers.editor.application.message` | Select an application for the trigger. |
| `triggers.editor.application.invalid` | Choose an app with a valid bundle identifier and executable file. |
| `triggers.editor.application.opens` | An application opens |
| `triggers.editor.application.closes` | An application closes |
| `triggers.editor.do` | Do |
| `triggers.editor.how` | How |
| `triggers.editor.event.time` | At a Time |
| `triggers.editor.event.login` | At Login |
| `triggers.editor.event.appOpens` | When %@ Opens |
| `triggers.editor.event.screensWake` | When the Screens Wake |
| `triggers.editor.event.screensSleep` | When the Screens Sleep |
| `triggers.editor.time` | Time |
| `triggers.editor.days` | Days |
| `triggers.editor.weekdays` | Weekdays |
| `triggers.editor.weekends` | Weekends |
| `triggers.editor.everyDay` | Every Day |
| `triggers.editor.day.on` | %@, on |
| `triggers.editor.day.off` | %@, off |
| `triggers.editor.noDays` | Choose at least one day. |
| `triggers.editor.action.showPopup` | Show the Popup |
| `triggers.editor.action.openAll` | Open All |
| `triggers.editor.action.start` | Start |
| `triggers.editor.action.finish` | Finish |
| `triggers.editor.runMode.notice` | Show a 5-Second Notice |
| `triggers.editor.runMode.askFirst` | Ask First |
| `triggers.editor.runMode.immediately` | Run Right Away |
| `triggers.editor.oncePerDay` | At most once a day |
| `triggers.editor.hint.start` | Starting hides the apps of the group started before, as “%@” is set to. A trigger never quits apps. |
| `triggers.editor.hint.finish` | Finish runs only while “%@” is the current group, and hides its apps; it never quits them. |
| `triggers.editor.hint.screensSleep` | Nobody can answer a notice while the screens sleep, so this trigger finishes the group right away. |
| `triggers.editor.catchUp` | If the Mac is asleep at %@, the trigger runs when it wakes, up to 30 minutes late. |
| `triggers.editor.login.needsLoginItem` | At Login triggers need %@ to open at login. |
| `triggers.editor.login.turnOn` | Turn On Open at Login |
| `triggers.editor.add` | Add Trigger |
| `triggers.editor.save` | Save |
| `triggers.editor.event.displayConnects` | When a Display Connects |
| `triggers.editor.event.displayDisconnects` | When a Display Disconnects |
| `triggers.editor.event.displaysConnected` | When These Displays Are Connected |
| `triggers.editor.event.displaysDisconnected` | When These Displays Are No Longer Connected |
| `triggers.editor.display` | Display |
| `triggers.editor.display.anyExternal` | Any External Display |
| `triggers.editor.display.notConnected` | %@ (not connected) |
| `triggers.editor.display.unnamed` | Unnamed Display |
| `triggers.editor.displays` | Displays |
| `triggers.editor.displays.useCurrent` | Use Current Displays |
| `triggers.editor.displays.none` | No displays chosen: connect them, then click Use Current Displays. |
| `triggers.editor.displays.hint` | Only which displays are connected counts, built-in included: not where they are, their resolution or which one is main. |
| `triggers.editor.finishWhenEnds` | Finish when it ends |
| `triggers.editor.finishWhenEnds.hint` | When it ends, “%@” is finished — its apps hidden — if it's still the current group and this trigger started it. |
| `triggers.editor.event.wifiJoins` | When the Mac Joins a Wi-Fi Network |
| `triggers.editor.event.wifiLeaves` | When the Mac Leaves a Wi-Fi Network |
| `triggers.editor.event.ethernetConnects` | When Ethernet Connects |
| `triggers.editor.event.ethernetDisconnects` | When Ethernet Disconnects |
| `triggers.editor.wifi.name` | Network Name |
| `triggers.editor.wifi.useCurrent` | Use Current Network |
| `triggers.editor.wifi.invalid` | A Wi-Fi network's name has 1 to 32 bytes and no control characters. |
| `triggers.editor.wifi.hint` | The name is matched exactly, capitals included, and any network with this name counts. |
| `triggers.editor.wifi.leavesHint` | Leaving counts when the Mac joins another network or Wi-Fi is turned off — never when the app just can't see the network's name. |
| `triggers.editor.wifi.location` | macOS shows Wi-Fi network names only to apps allowed to use Location Services. Your location is never read. |
| `triggers.editor.wifi.allow` | Allow… |
| `triggers.editor.wifi.openPrivacySettings` | Open Privacy Settings… |
| `triggers.editor.wifi.waits` | You can add the trigger now: it waits until macOS lets the app see network names. |
| `triggers.editor.wifi.allowed` | Location access is allowed: the app reads only the network's name. |
| `triggers.editor.wifi.denied` | Location access isn't allowed: turn %@ on in System Settings → Privacy & Security → Location Services. |
| `triggers.editor.wifi.servicesOff` | Location Services is off on this Mac: turn it on in System Settings → Privacy & Security → Location Services. |
| `triggers.editor.wifi.restricted` | Location access isn't available on this Mac: it's restricted by a profile or Screen Time. |
| `triggers.editor.ethernet.hint` | Ethernet counts as connected while a wired connection — built in, an adapter or a dock — has a network, even when Wi-Fi is used first. It needs no permission. |

## Triggers: the screen locking or unlocking — the rule, the editor's events, hint and note

| Key | English |
| --- | --- |
| `core.trigger.summary.screenLocks` | When the screen locks |
| `core.trigger.summary.screenUnlocks` | When the screen unlocks |
| `triggers.editor.event.screenLocks` | When the Screen Locks |
| `triggers.editor.event.screenUnlocks` | When the Screen Unlocks |
| `triggers.editor.hint.screenLocks` | Nobody can answer a notice while the screen is locked, so this trigger finishes the group right away. |
| `triggers.editor.screenLock.note` | macOS doesn't document when the screen locks, so a lock or an unlock can be missed, for example right after the Mac sleeps or when another user switches in. Nothing runs when it can't be told. |

## Triggers: the notice before a trigger runs

| Key | English |
| --- | --- |
| `triggers.notice.starting` | Starting “%@” |
| `triggers.notice.opening` | Opening “%@” |
| `triggers.notice.finishing` | Finishing “%@” |
| `triggers.notice.showing` | Showing “%@” |
| `triggers.notice.ask.start` | Start “%@”? |
| `triggers.notice.ask.openAll` | Open All in “%@”? |
| `triggers.notice.ask.finish` | Finish “%@”? |
| `triggers.notice.ask.showPopup` | Show “%@”? |
| `triggers.notice.notNow` | Not Now |
| `triggers.notice.startNow` | Start Now |
| `triggers.notice.openNow` | Open Now |
| `triggers.notice.finishNow` | Finish Now |
| `triggers.notice.showNow` | Show Now |
| `triggers.notice.seconds.one` | 1 second |
| `triggers.notice.seconds.other` | %ld seconds |
| `triggers.notice.announcement` | %1$@. %2$@. |

## Triggers: the group window's Triggers section and the archived group's summary

| Key | English |
| --- | --- |
| `groupWindow.triggers.section` | Triggers |
| `groupWindow.triggers.empty` | No triggers. A trigger starts, opens or shows this group when something happens. |
| `groupWindow.triggers.add` | Add Trigger… |
| `groupWindow.triggers.edit` | Edit… |
| `groupWindow.triggers.remove` | Remove |
| `groupWindow.triggers.cantEdit` | This version can't edit this kind of trigger; you can turn it off or remove it. |
| `groupWindow.triggers.toggle.help` | Turn this trigger on or off |
| `groupWindow.triggers.footer` | Triggers run while %@ is open. They never quit apps. |
| `groupWindow.triggers.loginItemOff` | Open at Login is off. |
| `groupWindow.triggers.turnOn` | Turn On… |
| `groupWindow.triggers.paused` | Triggers are paused: none of them runs now. |
| `groupWindow.triggers.archived` | Doesn't run while the group is archived. |
| `groupWindow.triggers.archivedCount.one` | 1 trigger (it doesn't run while the group is archived) |
| `groupWindow.triggers.archivedCount.other` | %ld triggers (they don't run while the group is archived) |
| `groupWindow.triggers.waitingForLocation` | Waiting for Location access. |
| `groupWindow.triggers.waitingForApplicationIdentity` | Waiting: macOS cannot identify every running app. |
| `groupWindow.triggers.identifiedAppsOnly` | Monitor identified applications only |
| `groupWindow.triggers.identifiedAppsWarning` | Only applications identified by macOS are monitored. Unidentified instances may be missed, and a close may be reported incorrectly. This setting applies to all application triggers and resets when Cybokron Dock Groups quits. |
| `groupWindow.triggers.vpnNotWatched` | Doesn't run in this version: macOS doesn't tell reliably when a VPN connects. |

## Triggers: Settings → Triggers

| Key | English |
| --- | --- |
| `settings.triggers.tab` | Triggers |
| `settings.triggers.openAtLogin` | Open at Login |
| `settings.triggers.openAtLogin.detail` | Opens %@ when you log in, so At Login and other triggers can run. |
| `settings.triggers.openAtLogin.approval` | macOS needs your approval in Login Items. |
| `settings.triggers.openAtLogin.settings` | Open Login Items Settings… |
| `settings.triggers.openAtLogin.failed` | macOS didn't change Open at Login: %@ |
| `settings.triggers.status` | Status |
| `settings.triggers.status.running` | Running |
| `settings.triggers.status.pausedUntil` | Paused until %@ |
| `settings.triggers.status.pausedIndefinitely` | Paused until you resume them |
| `settings.triggers.pause` | Pause |
| `settings.triggers.resume` | Resume |
| `settings.triggers.location` | Location Access |
| `settings.triggers.list` | All Triggers |
| `settings.triggers.list.empty` | No triggers yet. Add them in a group's settings in the group window. |
| `settings.triggers.showInGroupWindow` | Show in Group Window… |
| `settings.triggers.footer` | Triggers run while %@ is open. When it's quit, the Shortcuts app's automations can still start a group (macOS 26 and later): in Shortcuts, Automation → Time of Day → Start Group. |
| `settings.triggers.location.allowed` | Allowed |
| `settings.triggers.location.notDetermined` | Not asked yet |
| `settings.triggers.location.denied` | Not allowed: Wi-Fi triggers can't see network names. |
| `settings.triggers.location.restricted` | Not available on this Mac |
| `settings.triggers.location.servicesOff` | Location Services is off: Wi-Fi triggers can't see network names. |
| `settings.triggers.location.hint` | Only triggers that wait for a Wi-Fi network need it: macOS shows network names only to apps allowed to use Location Services. You're asked only when you click Allow… in such a trigger, and the app reads the network's name, never your location. |
| `settings.triggers.location.openSettings` | Open Privacy Settings… |

## Triggers: the menu bar menu's Pause Triggers and Quit's tooltip

| Key | English |
| --- | --- |
| `menuBar.triggers.pause` | Pause Triggers |
| `menuBar.triggers.pause.oneHour` | For 1 Hour |
| `menuBar.triggers.pause.untilTomorrow` | Until Tomorrow |
| `menuBar.triggers.pause.untilResumed` | Until I Resume Them |
| `menuBar.triggers.resume` | Resume Triggers |
| `menuBar.triggers.pausedUntil` | Triggers paused until %@ |
| `menuBar.triggers.pausedIndefinitely` | Triggers paused until you resume them |
| `menuBar.triggers.quitTooltip` | Triggers don't run while %@ is quit. |

## Triggers: an application trigger's approval — its label, status line and tooltip in the trigger lists, the editor's action notes and approval, and why an action was skipped

An application trigger matched by bundle identifier only is *unverified*: it starts turned off and
only Show Popup runs until the user approves its app (Approve This App, while the app is open).
An approved trigger runs every action while the approved version of the app runs. *Needs
re-approval* (the app's code changed; Approve the New Version), *Invalid* (the approval can't be
read; remove the trigger and add it again) and *Verification unavailable* (the running code couldn't
be confirmed as the approved version) run nothing.
`core.trigger.skip.applicationNotVerified` completes “Skipped today at 9:00: …”, so it starts in
lowercase. So does `core.trigger.skip.applicationNotConfirmed`, recorded when an approved trigger's
event came but the app's running code couldn't be confirmed in time (the check was still running,
failed or timed out, or the app changed), so nothing ran.
The `triggers.identity.approve.` keys are the editor's Approve This App / Approve the New Version
button, its hint and the outcome of an approval; a failure says that nothing was approved.
`triggers.identity.approved.signature` follows Approved for the version… in the editor of an approved
trigger and names how the approved code was signed: its `%@` is one of the
`triggers.identity.signature.` names (Apple, Mac App Store, Developer ID). An ad-hoc signature
gets `triggers.identity.signature.adHoc` instead, a whole sentence that says the approval is weaker
because the signature doesn't verify who made the app.
The texts say *approve* for what the user does and *confirm* for the check of the running code
against an approval; *unverified* is the state of a trigger whose app isn't approved.

| Key | English |
| --- | --- |
| `core.trigger.skip.applicationNotVerified` | the app isn't verified, so only Show Popup can run |
| `core.trigger.skip.applicationNotConfirmed` | the app's running code couldn't be confirmed, so nothing ran |
| `triggers.identity.badge.unverified` | Unverified |
| `triggers.identity.badge.needsReapproval` | Needs re-approval |
| `triggers.identity.badge.invalid` | Invalid |
| `triggers.identity.badge.verificationUnavailable` | Verification unavailable |
| `triggers.identity.status.needsReapproval` | Needs re-approval: the app's code changed since it was approved, so this trigger doesn't run. |
| `triggers.identity.status.invalid` | Invalid: its app approval can't be read, so this trigger doesn't run. |
| `triggers.identity.status.verificationUnavailable` | Doesn't run: the running app's code couldn't be confirmed as the approved version. |
| `triggers.identity.detail.unverified` | Matched by bundle identifier only, which another app could also use. Only Show Popup runs, and the trigger starts turned off. |
| `triggers.identity.detail.needsReapproval` | The app was updated or replaced since this trigger was approved for it. Nothing runs until its new code is approved. |
| `triggers.identity.detail.invalid` | The saved approval for this trigger's app can't be read. Nothing runs. |
| `triggers.identity.detail.verificationUnavailable` | This trigger is approved for a specific version of the app, but the code running now couldn't be confirmed as that version (the check failed or took too long), so nothing runs. |
| `triggers.identity.howToReapprove` | To approve a trigger's app again, open the app, edit the trigger and click Approve the New Version. A trigger whose approval can't be read can't be approved: remove it and add it again. |
| `triggers.identity.action.needsVerifiedApp` | %@ (needs an approved app) |
| `triggers.identity.editor.onlyShowPopup` | This app is matched by its bundle identifier only (unverified), so only Show Popup can run. To use other actions, approve the app while it's open. |
| `triggers.identity.editor.chooseShowPopup` | Choose Show Popup to save: other actions don't run for an unverified app. |
| `triggers.identity.sectionNote` | Until you approve its app, an application trigger matches the app by bundle identifier only: it starts turned off and can only show the popup. Once approved, it runs every action while the approved version of the app runs. |
| `triggers.identity.approve.button` | Approve This App |
| `triggers.identity.approve.newVersionButton` | Approve the New Version |
| `triggers.identity.approve.hint` | Approving checks the code of this app as it runs now. The trigger can then run every action, but only while that exact version runs; after an update it waits to be approved again. Approving doesn't turn the trigger on. |
| `triggers.identity.approve.saveFirst` | To approve this app, save the trigger first, then edit it. |
| `triggers.identity.approve.checking` | Checking the app's code… |
| `triggers.identity.approve.adHocTitle` | Approve this app with a weak signature? |
| `triggers.identity.approve.adHocMessage` | This app has an ad-hoc signature, which doesn't verify who made it. Approving trusts only this exact code, and the app needs your approval again after it is updated. |
| `triggers.identity.approve.adHocConfirm` | Approve |
| `triggers.identity.approve.approved` | Approved for the version of this app that was running. Every action can run while that exact version runs; after an update, approve it again. |
| `triggers.identity.approved.signature` | Approved: %@ signature. |
| `triggers.identity.signature.apple` | Apple |
| `triggers.identity.signature.appStore` | Mac App Store |
| `triggers.identity.signature.developerID` | Developer ID |
| `triggers.identity.signature.adHoc` | Ad-hoc signature: it doesn't verify who made the app, so this approval is weaker. It holds only for this exact code. |
| `triggers.identity.approve.notRunning` | Open the app, then approve it: only a running app can be checked. Nothing was approved. |
| `triggers.identity.approve.failure.notApprovable` | This trigger can't be approved now. Nothing was approved. |
| `triggers.identity.approve.failure.alreadyApproving` | An app is already being checked. Try again in a moment. |
| `triggers.identity.approve.failure.triggerChanged` | The trigger changed while its app was being checked. Nothing was approved. |
| `triggers.identity.approve.failure.identifierMismatch` | The running app's code signature doesn't name this app's bundle identifier exactly, so it can't be approved. Nothing was approved. |
| `triggers.identity.approve.failure.unsupportedSignature` | This app isn't signed in a way that can be approved (it's unsigned or has a development signature). Nothing was approved. |
| `triggers.identity.approve.failure.differentVersionsRunning` | Different versions of this app are running. Quit all but one, then try again. Nothing was approved. |
| `triggers.identity.approve.failure.tooManyInstances` | Too many copies of this app are running. Quit some, then try again. Nothing was approved. |
| `triggers.identity.approve.failure.appChanged` | The app quit, opened again or changed while it was being checked. Nothing was approved; try again. |
| `triggers.identity.approve.failure.timedOut` | Checking the app's code took too long. Nothing was approved; try again. |
| `triggers.identity.approve.failure.cancelled` | Checking stopped. Nothing was approved. |
| `triggers.identity.approve.failure.checkFailed` | The app's code couldn't be checked. Nothing was approved. |
| `triggers.identity.approve.failure.notSaved` | The approval couldn't be saved. Nothing was approved. |

## Group links by identity: a link whose group doesn't exist anymore or whose name more than one group has, a rename refused because another group has the name, and the links' footer and version note in Settings → Shortcuts & Siri

| Key | English |
| --- | --- |
| `core.link.groupNotFound` | The group this link opens doesn't exist anymore. It may have been deleted or archived, or renamed if the link names it by name. |
| `core.link.groupAmbiguous` | More than one group is named “%@”, so the link didn't open any of them. Copy the group's link again from Settings → Shortcuts & Siri. |
| `core.rename.nameTaken` | Another group is already named “%@”. Choose a different name. |
| `settings.shortcuts.identityLinks.footer` | Open a link from a script or another app, e.g. with `open` in Terminal. A link names its group by ID, so it keeps working after a rename; the name after the ID is only there to read. A link you write yourself can use the group's name instead (case, accents and punctuation don't matter). Add ?mode=force to a quit link to force quit. |
| `settings.shortcuts.identityLinks.versionNote` | Links copied here need version 0.13.0 or later on the Mac that opens them; an older version only understands links written with the group's name. |

## Per-trigger delays: why a waiting trigger didn't run, and the editor's delay field

A trigger can wait 0 to 3600 seconds after it's accepted (after its notice, if it shows one) before
its action runs. `core.trigger.skip.cancelledBeforeRun` completes “Skipped today at 9:00: …”, so it
starts in lowercase: the trigger was waiting for its delay when something it depends on changed, so
nothing ran. The editor's field reuses `item.launch.delay` (Delay) as its label, and the trigger row
shows the delay, and the time left while it waits, with `item.launch.row.delay` (After %ld s).
These keys are translated in every language.

| Key | English |
| --- | --- |
| `core.trigger.skip.cancelledBeforeRun` | it was cancelled before it ran |
| `triggers.editor.delay.hint` | Seconds to wait, 0 to 3600, before the action runs (after the notice, if it shows one). If anything changes meanwhile — the trigger, its group, a pause, the screen lock, the Mac sleeping — nothing runs. |

## Run what was missed: the editor's option, the notice and the last-run line after the Mac woke

An application trigger can run once for an app that opened or quit while the Mac or its screens
slept or another user was using it (`docs/design/app-presence-catch-up.md`). The editor shows the
option and its note for application triggers only. `core.trigger.afterWake.opened` / `.closed` are
the line under the notice's title (no final period: VoiceOver's announcement adds one); `%@` is the
app's bundle identifier, as in “When %@ opens”. `core.trigger.lastRun.afterWake` wraps the moment of
the last-run line (“Last ran today at 9:00 (after the Mac woke): started “Work”.”), and
`core.trigger.missed.afterWake` completes “Missed today at 9:00 (after the Mac woke): …”, so it
starts in lowercase. These keys are listed in `LocalizationTests.awaitingTranslation` until they are
translated.

| Key | English |
| --- | --- |
| `triggers.editor.afterWake` | Run it after the Mac wakes |
| `triggers.editor.afterWake.note` | Only for an approved app that opened or quit while the Mac or its screens slept or another user was using it, up to 30 minutes. It runs at most once per wake, always with a notice. If the app quits and opens again meanwhile, nothing runs. |
| `core.trigger.afterWake.opened` | %@ opened while the Mac was asleep |
| `core.trigger.afterWake.closed` | %@ quit while the Mac was asleep |
| `core.trigger.lastRun.afterWake` | %@ (after the Mac woke) |
| `core.trigger.missed.afterWake` | it changed too long ago, or too many triggers caught up at once |

## Update download: GitHub kept answering with a server error

Shown in the Software Update window (and Settings → Updates) when GitHub answered the download with
HTTP 5xx after every retry, at the release's download address and at its API address alike; `%ld`
is the HTTP status. Other download failures keep `core.update.install.downloadFailed`.

| Key | English |
| --- | --- |
| `core.update.install.serverUnavailable` | GitHub couldn't serve the download right now (HTTP %ld). Check your connection and try again in a few minutes. |

## Ask for authentication before quitting apps

Settings → Switching's toggle and its footer, the reason macOS shows in its authentication prompt,
and the alert when nothing was quit (`docs/design/quit-authentication.md`).
`core.quitAuthentication.reason` completes the system's own sentence “Cybokron Dock Groups is trying
to …”, so it starts in lowercase and has no final period. `core.quitAuthentication.notInteractive`
names the toggle: use exactly the translation of `switching.quitAuthentication.toggle` there; `%@`
is the app name.

| Key | English |
| --- | --- |
| `switching.quitAuthentication.toggle` | Ask for authentication before quitting apps |
| `switching.quitAuthentication.footer` | Close All, Force Quit, and Start and Finish when they would quit apps, first ask for Touch ID, your Apple Watch or your password. If that's cancelled or fails, nothing is quit. Links, Siri, Shortcuts, the command line and standalone groups' own apps can't ask, so they quit nothing while this is on. Hiding and opening apps never ask. |
| `core.quitAuthentication.reason` | quit apps |
| `core.quitAuthentication.notAuthenticated` | Nothing was quit: authentication was cancelled, failed or isn't available on this Mac. |
| `core.quitAuthentication.notInteractive` | Nothing was quit: “Ask for authentication before quitting apps” is on, and links, Siri, Shortcuts, the command line and standalone groups' own apps can't ask for it. Quit the apps from %@ itself instead. |

## Ask for authentication before quitting apps: turning it off, older versions

Turning the setting off asks for authentication first (`docs/design/quit-authentication.md`):
`core.quitAuthentication.turnOff.reason` completes the system's own sentence “Cybokron Dock Groups
is trying to …”, so it starts in lowercase and has no final period; `….unavailable` is the question
when this Mac can't authenticate (OK / Cancel), `….notAuthenticated` the alert when it stays on.
`core.quitAuthentication.olderVersion.unknown` is a line of the Other Versions… install question;
`%@` is the version. Each names the toggle: use exactly the translation of
`switching.quitAuthentication.toggle` there.

| Key | English |
| --- | --- |
| `core.quitAuthentication.turnOff.reason` | turn off authentication before quitting apps |
| `core.quitAuthentication.turnOff.unavailable` | Authentication isn't available on this Mac; turn off “Ask for authentication before quitting apps” anyway? |
| `core.quitAuthentication.turnOff.notAuthenticated` | “Ask for authentication before quitting apps” stays on: authentication was cancelled or failed. |
| `core.quitAuthentication.olderVersion.unknown` | Version %@ doesn't know “Ask for authentication before quitting apps”: it quits apps without asking, and the setting is lost once it saves your settings. |

## Hide All: why an app couldn't be hidden

`problems.hide.hint` is the second paragraph of the Hide All alert, under the list of apps. The
cause isn't detected (macOS has no public way to tell), so it says what usually prevents hiding.
It is translated in every language.

| Key | English |
| --- | --- |
| `problems.hide.hint` | macOS doesn't hide an app that has a full-screen window, or one that is in another Space. Leave full screen or switch Space, then try again. |

## A website's browser profile: the details editor's toggle, hint, name rule, review note and Turn On, the rows' captions and the confirmation's question

See [launch-action-ui-slice.md](design/launch-action-ui-slice.md). Browser names (Chrome, Edge,
Brave, Firefox), profile names, `chrome://version`, `about:profiles`, `Default`, `Profile 1` and
the characters listed in `item.launch.profile.invalid` stay as they are. `item.launch.profile.turnOn`
is both the editor's button and the confirmation's button. The confirmation's message (the full
address, the browser app and its bundle identifier) isn't localized; a disabled browser in the menu
reuses `item.launch.choice.notOnThisMac`.

| Key | English |
| --- | --- |
| `item.launch.profile.toggle` | Open in Browser Profile |
| `item.launch.profile.hint` | Opens the website in this profile when you open it yourself and the browser isn't running. Chrome, Edge, Brave: the folder name at the end of “Profile Path” in chrome://version, such as Default or Profile 1. Firefox: the profile's name in about:profiles. |
| `item.launch.profile.invalid` | Type the name as the browser shows it: up to 64 characters, no line breaks or invisible characters, no “-” or space at the start, no space at the end, no “..”, and none of / \\ ~ $ \` ; \| & > < \* ? " ' = : |
| `item.launch.profile.review` | This browser profile came in with a backup or can't be used as it was saved, so the item won't open until you check it and turn it on. |
| `item.launch.profile.turnOn` | Turn On |
| `item.launch.profile.row.review` | Browser profile needs review: the item won't open until you turn it on. |
| `item.launch.profile.row.running` | %@ is running: the item opens only after you quit it. |
| `item.launch.profile.confirm.title` | Open “%1$@” in %2$@ with the profile “%3$@”? |

## A website's private window: the details editor's option and hint, the row's caption and the confirmation's question

See [launch-action-private-window.md](design/launch-action-private-window.md). The option sits in
the browser profile part of the details editor and hides the profile field; `%@` in
`item.launch.private.row` and `%2$@` in `item.launch.private.confirm.title` are a browser's name
(Chrome, Edge, Brave, Firefox), which stays as it is. A private-window action that needs review
reuses the browser profile's review texts.

| Key | English |
| --- | --- |
| `item.launch.private.toggle` | Open in a private window |
| `item.launch.private.hint` | Opens the website in a new private window when you open it yourself and the browser isn't running. |
| `item.launch.private.row` | %@ · private window |
| `item.launch.private.confirm.title` | Open “%1$@” in a private %2$@ window? |

## The Shortcuts app's item running a shortcut: the details editor's toggle, name field, hint, name rule and review notes, the row's captions, the confirmation and the launch report's line

See [launch-action-shortcut.md](design/launch-action-shortcut.md) §5. `%@` is the shortcut's name,
which stays as it is; *Shortcuts* is the app's name. The confirmation's message is shown under the
name; its button and the editor's Turn On reuse `item.launch.profile.turnOn`, and the row's
missing-approval note reuses `item.launch.profile.approval.row`. `item.launch.shortcut.notRun` is the
launch report's one line for every reason the shortcut wasn't run; it never names the shortcut.

| Key | English |
| --- | --- |
| `item.launch.shortcut.toggle` | Run a Shortcut |
| `item.launch.shortcut.name` | Shortcut Name |
| `item.launch.shortcut.hint` | Runs this shortcut instead of just opening Shortcuts, when you open the item yourself. Type its name as Shortcuts shows it. The app gives it no input. |
| `item.launch.shortcut.invalid` | Type the name as Shortcuts shows it: up to 128 characters, no line breaks or invisible characters, no space at the start or end, no “-” at the start, and no / or \\. |
| `item.launch.shortcut.review` | This shortcut came in with a backup or can't be used as it was saved, so the item won't open until you check it and turn it on. |
| `item.launch.shortcut.approval.editor` | Approval is missing on this Mac, so the item won't open. To enable it, check the shortcut's name and turn it on again. |
| `item.launch.shortcut.row` | Run a Shortcut: %@ |
| `item.launch.shortcut.row.review` | Shortcut needs review: the item won't open until you turn it on. |
| `item.launch.shortcut.confirm.title` | Run the shortcut “%@” when you open this item? |
| `item.launch.shortcut.confirm.message` | It does whatever this shortcut does, with the permissions you gave Shortcuts. The app passes it nothing: no input, no text, no files. If you rename it, or another shortcut gets this name, that one runs. |
| `item.launch.shortcut.notRun` | The shortcut wasn't run. |

## Launch action approval on this Mac: the editor's and row's missing-approval notes, the restore summary's count

An action that's on needs this Mac's approval (threat model D9). `item.launch.profile.approval.editor`
is shown in the details editor, with Turn On, and `item.launch.profile.approval.row` under the item's
row; `core.backup.approval.disabled` is a sentence of the restore and merge confirmation (`%ld` is the
number of the backup's browser profile or shortcut actions that came in turned off).

| Key | English |
| --- | --- |
| `item.launch.profile.approval.editor` | Approval is missing on this Mac, so the item won't open. To enable it, check the profile and turn it on again. |
| `item.launch.profile.approval.row` | Approval missing on this Mac: the item won't open until you turn it on again. |
| `core.backup.approval.disabled` | %ld browser profile or shortcut action(s) arrived turned off and need approval. |

## Local Suggestions: the menu bar menu's Suggestions section, Settings → Most Used → Suggestions and the review sheet

See [local-suggestions.md](design/local-suggestions.md) §4. `%@` in `menuBar.suggestions.row` is
the row's text (`menuBar.suggestions.newGroup*` or `menuBar.suggestions.addToGroup`); the app names in
`menuBar.suggestions.newGroup*` are joined with a comma. `suggestions-state.json`,
`usage-stats.json` and `usage-cooccurrence.json` are file names and stay as they are.

| Key | English |
| --- | --- |
| `menuBar.suggestions.header` | Suggestions |
| `menuBar.suggestions.row` | %@ — Review… |
| `menuBar.suggestions.newGroup` | New group: %@ |
| `menuBar.suggestions.newGroup.more` | New group: %1$@ +%2$ld |
| `menuBar.suggestions.addToGroup` | Add %1$@ to “%2$@” |
| `menuBar.suggestions.tooltip.one` | Opened together once in the last weeks. Nothing is created until you review it. |
| `menuBar.suggestions.tooltip.other` | Opened together %ld times in the last weeks. Nothing is created until you review it. |
| `settings.suggestions.header` | Suggestions |
| `settings.suggestions.toggle` | Suggest groups from apps you open together |
| `settings.suggestions.detail` | Suggestions appear in the menu bar menu. Nothing is created until you review one and confirm it. |
| `settings.suggestions.needsMostUsed` | Turn on Most Used to use Suggestions: they're made from its history. |
| `settings.suggestions.status` | Status |
| `settings.suggestions.status.off` | Off |
| `settings.suggestions.status.needsMostUsed` | Paused while Most Used is off |
| `settings.suggestions.status.watching` | Watching: %1$ld of %2$ld days |
| `settings.suggestions.status.none` | No suggestions right now |
| `settings.suggestions.status.count.one` | 1 suggestion |
| `settings.suggestions.status.count.other` | %ld suggestions |
| `settings.suggestions.dismissed` | Dismissed |
| `settings.suggestions.dismissed.count.one` | 1 suggestion turned down |
| `settings.suggestions.dismissed.count.other` | %ld suggestions turned down |
| `settings.suggestions.reset` | Reset Dismissed Suggestions… |
| `settings.suggestions.reset.confirm.title` | Reset dismissed suggestions? |
| `settings.suggestions.reset.confirm.button` | Reset |
| `settings.suggestions.reset.confirm.message` | Suggestions you turned down may appear again. Nothing else changes. |
| `settings.suggestions.storage` | Stored on this Mac only, in suggestions-state.json in Application Support. Suggestions never use the network. |
| `settings.suggestions.explain.title` | Turn on Suggestions? |
| `settings.suggestions.explain.message` | %@ suggests groups from the Most Used history: how often you open apps and which ones you open together. It stays on this Mac, in usage-stats.json, usage-cooccurrence.json and suggestions-state.json, and is never sent anywhere. Suggestions start after a week. Nothing is created or opened until you review a suggestion and confirm it. |
| `settings.suggestions.explain.button` | Turn On |
| `settings.suggestions.clear.message` | The Most Used list starts over, Suggestions start watching again and dismissed suggestions are forgotten. Your groups and apps aren't affected. |
| `capture.suggestion.title.new` | Suggested Group |
| `capture.suggestion.title.add` | Suggested for “%@” |
| `capture.suggestion.header.new` | Suggested from apps you open together. Creating the group doesn't open any apps. |
| `capture.suggestion.header.add` | Suggested from apps you open together. Adding the app doesn't open it. |
| `capture.suggestion.list` | Suggested Apps (%ld) |
| `capture.suggestion.notNow` | Not Now |
| `capture.suggestion.notNow.week` | For a Week |
| `capture.suggestion.notNow.month` | For a Month |
| `capture.suggestion.never` | Don't Suggest This Again |
| `capture.suggestion.notNow.help` | Don't show this suggestion for a week. Cancel does the same. |
| `capture.suggestion.unavailable` | This suggestion isn't available any more. |

## Session clock: Settings → Switching's menu bar time

| Key | English |
| --- | --- |
| `settings.sessionClock.menuBarTime` | Show Time in the Menu Bar |
| `settings.sessionClock.menuBarTime.detail` | The menu bar shows the current group's emoji. With this on, it also shows how long ago the group was started, updated once a minute. |

## Session clock: time limit and its notice

| Key | English |
| --- | --- |
| `menuBar.clock.timeLimit` | Time Limit |
| `menuBar.clock.timeLimit.help` | When the time is up, a notice offers to finish the group. Nothing is finished or quit unless you choose Finish. |
| `menuBar.clock.timeLimit.none` | No Time Limit |
| `menuBar.clock.timeLimit.custom` | Custom… |
| `menuBar.clock.left` | %@ left |
| `menuBar.clock.timeUp` | Time was up at %@ |
| `menuBar.clock.timeUp.screenLocked` | Time was up at %@ (screen locked) |
| `menuBar.clock.timeUp.displaysAsleep` | Time was up at %@ (displays asleep) |
| `menuBar.clock.timeUp.sessionInactive` | Time was up at %@ (another user was active) |
| `menuBar.clock.timeUp.missed` | Time was up at %@ (no answer) |
| `menuBar.clock.timeUp.noNotice` | Time was up at %@ (the notice couldn't be shown) |
| `sessionClock.notice.title` | Finish “%@”? |
| `sessionClock.notice.detail` | The time you set is up. Nothing is finished or quit unless you choose Finish. |
| `sessionClock.notice.late.screenLocked` | Time was up at %@, while the screen was locked. Nothing is finished or quit unless you choose Finish. |
| `sessionClock.notice.late.displaysAsleep` | Time was up at %@, while the displays were asleep. Nothing is finished or quit unless you choose Finish. |
| `sessionClock.notice.late.sessionInactive` | Time was up at %@, while another user was active. Nothing is finished or quit unless you choose Finish. |
| `sessionClock.notice.moreTime` | 5 More Minutes |
| `sessionClock.notice.ignore` | Ignore |
| `sessionClock.custom.title` | Time Limit for “%@” |
| `sessionClock.custom.minutes` | Minutes |
| `sessionClock.custom.range` | From 5 to 480 minutes. |

## Session clock: time per group, Settings → Switching and the group window

| Key | English |
| --- | --- |
| `settings.sessionClock.keepTimes.header` | Time per Group |
| `settings.sessionClock.keepTimes` | Keep Time per Group |
| `settings.sessionClock.keepTimes.detail` | Keeps how long each group was started, per day, from Start to Finish, for 90 days. The group window shows today's and this week's time. |
| `settings.sessionClock.explain.message` | %@ will keep how long each group was started, per day, from Start to Finish, for 90 days. It stays on this Mac in session-times.json and is never sent over the network. No app names, window titles or anything about what you do in a group are kept. Clear Time History deletes it. |
| `settings.sessionClock.clear` | Clear Time History… |
| `settings.sessionClock.clear.confirm.title` | Clear the time per group? |
| `settings.sessionClock.clear.confirm.message` | This deletes session-times.json. The Most Used history isn't changed. |
| `settings.sessionClock.clear.confirm.button` | Clear Time History |
| `settings.sessionClock.storage` | Stored only on this Mac in session-times.json (~/Library/Application Support/Cybokron/DockGroups). Nothing is sent over the network, and backups don't include it. |
| `settings.sessionClock.newerVersion` | Time per group was saved by a newer version of %@. It isn't used or changed. |
| `sessionClock.totals.today` | Time Today |
| `sessionClock.totals.thisWeek` | Time This Week |
| `sessionClock.totals.unknown` | Some time couldn't be counted. |

## Group switcher: the menu bar menu's Show Groups, Settings → Shortcuts & Siri → Group Switcher and its status line

| Key | English |
| --- | --- |
| `switcher.menu.showGroups` | Show Groups |
| `settings.switcher.header` | Group Switcher |
| `settings.switcher.toggle` | Show Groups with %@ |
| `settings.switcher.footer` | Hold %1$@ and press Tab to go through your groups, ⇧Tab to go back; release to start the group, or hold ⌘ as you release to open all of its items. Works in every app without Accessibility access. The app in front doesn't receive %2$@. |
| `settings.switcher.status.on` | Works in every app while Cybokron Dock Groups is running. |

## Power source trigger: the editor's events and hint, the rows' summaries and statuses

| Key | English |
| --- | --- |
| `triggers.editor.event.onBattery` | When on Battery Power |
| `triggers.editor.event.onAdapter` | When on Power Adapter |
| `triggers.editor.power.hint` | Runs when the Mac switches between its battery and a power adapter and stays that way for 30 seconds. It needs no permission and never quits apps. |
| `core.trigger.summary.power.battery` | When on battery power |
| `core.trigger.summary.power.adapter` | When on the power adapter |
| `core.trigger.power.noBattery` | This Mac has no battery: this trigger doesn't run here. |
| `core.trigger.power.unknown` | Waiting: the power source can't be read. |

## Settings → Popup: Show Groups in Widgets

| Key | English |
| --- | --- |
| `settings.widgets.share` | Show Groups in Widgets |
| `settings.widgets.share.footer` | Widgets and Control Center show your group names and emoji from a file on this Mac. Turn off to remove it. |
