# Clean when space runs low

Started: 2026-12-27 · Owner: maintainer · Builds on: [scheduled clean](2026-12-22-scheduled-clean.md)

## Goal

A person whose startup disk drops below a level they set is told what they can clean, or gets the space back with no press, and never
loses anything that does not come back by itself.

- Demand evidence: the owner's own ask (2026-12-27): a Clean that starts by itself when the disk reaches a set number of GB. They saw the
  drawing of both modes and chose to build both, off by default, with `Clean for me` deleting caches and logs for good.

## Scope

- Settings › Clean, `When space runs low`: `Off`, `Ask me`, `Clean for me`, and the free space it starts under.
- The watch on the startup disk, the scan it starts, the run, its notices and where their clicks open.
- Core: the unattended preview, with every item deleted for good.

## Out of scope

- The schedule (`Scan automatically`), which keeps to the Trash. A Clean by hand. The CLI. Other volumes.
- Emptying the Trash, tools, administrator deletion, build output, AI models, anything of the person's own.

## Decisions

| ID | Decision | Observable | By |
| --- | --- | --- | --- |
| L1 | Off until the person picks a step. | A new or updated install does nothing by itself. | owner |
| L2 | `Ask me` scans and sends one notice. It never cleans. | No preview and no run. | owner |
| L3 | `Clean for me` is set only after one confirmation that names what goes for good and what always waits. No question follows it. | Cancel leaves the setting as it was. | owner |
| L4 | `Clean for me` deletes for good, whatever `Use Trash for rebuilt items` says: a move to the Trash frees nothing. This replaces the scheduled clean's A4 for this feature alone. | Every item of its preview is permanent; one that would go to the Trash even so is left out, and so are what a tool prunes and Xcode's preview builds, since the confirmation says build output waits. | owner |
| L5 | Core picks the items by the scheduled clean's A3, A5, A6 and A8, L4 aside. A8 lets app caches with a known owner go; the owner approved it for the Trash, and here chose words that name "Caches that apps and tools make again" as deleted for good. The app sends no list. | As there. | contract; the route: owner |
| L6 | The level is free space in GB: 20 to start with, 5 to 500 and never more than half of the startup disk; a higher level kept from before reads as that half. At the top the disk sets, the row says `Up to half of this disk.` | The row's stepper, `LowSpaceRule.level`. | owner saw 20 in the first drawing and the bound in the second, 2027-01-02; range by agent |
| L7 | One dip is answered once. It is answered again after the disk was back over the level (L7a) and dropped again, or after 7 days still below it. | A disk that cleaning cannot help is not cleaned over and over. | owner saw it with the drawing |
| L7a | The dip ends once free space is 10% over the level, so a disk that hovers at it is not cleaned every day. | `LowSpaceRule.isOver`. | agent, after review |
| L8 | The disk has to stay below the level for 5 minutes; two scans are never closer than 24 hours; a scan waits until TinySift is not in front and its popover is closed, as well as for what the schedule waits for, and for the person's own first scan while Full Disk Access is still to be asked about. A gap between checks (the Mac slept) starts the 5 minutes again. A new step starts all of it afresh; a new level keeps the 24 hours, and a scan running then asks instead of cleaning, also when the level is back where it was. | `LowSpaceRule`, `isQuietForLowSpace`. | agent |
| L9 | Free space is read again after the scan. If it is back at the level, nothing is cleaned or said. | As stated. | agent |
| L10 | `Off` and `Ask me` are on for release. `Clean for me` stays behind `DevFlag.lowSpaceClean` (`LowSpaceCleanSwitch`) until it has cleaned a real disk, in a virtual machine, and the two promises below have changed. A `Clean for me` kept from a development build reads as `Ask me` in a release. | A distribution build offers two steps and never cleans by itself. | owner, 2027-01-01 |
| L11 | Someone back in the app before the run starts is asked instead. Leaving `Clean for me` ends its run before the next item; `Off` also ends its scan. | No item goes after the one under way. | agent |
| L12 | A run says what it freed, in a notification and in the app until dismissed. Still low, read again once the disk has settled: it says so, and the click opens Large Files. Where macOS shows no notification, or the alerts are paused or in quiet hours, the app shows every notice. | One notice per run. | owner saw the words; the in-app line by agent |
| L14 | Raising the level asks nothing again: what may go does not change, only when. | The stepper. | agent, for the owner to confirm before release |
| L15 | A scan for low space is not the schedule's: the schedule counts from the scan before it. | `ScheduledScan.lastFinished`. | agent, after review |
| L16 | A group turned off in Smart Clean and a folder to leave alone hold here as for the schedule. Until core has the folders, or when a group is turned off while core answers, it asks. | `cleanUnattended`, `leftOutFoldersStand`. | contract |
| L17 | Scan Everything comes first: nothing starts or cleans by itself while it runs, and a scan it finds running counts with the ticks of a hand scan. This holds for the schedule too. | `isQuietForScheduledScan`. | agent, after review |
| L18 | The choice and its level are in no settings file: `Clean for me` is agreed to on each Mac. | `SettingsFile.left`. | contract |
| L13 | The confirmation's button is red, as every deletion for good in the app is; the drawing had it blue. | `isDestructive`. | agent, from the app's own rule |
| L19 | The Smart Clean Result sheet offers `Ask me` in one row after a clean that freed something and was not stopped (emptying the Trash alone is not one): `Tell me when free space drops below 20 GB`, `Turn On`, ✕. On for release, with no switch. While it stands, the GitHub invite waits for a later result. | `LowSpaceInvite`, `BoardResult.asksLowSpace`. | owner, 2027-01-01, on the drawing |
| L20 | It is offered until answered, then never again. A step changed in Settings, also back to `Off`, ends it too, until Reset all settings. Under the run it was answered on, the row says what was turned on, with `Change…` to Settings. | `LowSpaceTests`. | owner saw it with the drawing; Settings' part by agent |
| L21 | `Turn On` is the press on which macOS asks about notifications. With them turned off in macOS the choice stands, and the row offers System Settings. While macOS's question is unanswered the row reads as turned on: the app shows the message itself then (L12). | `AlertMonitor.setLowSpaceAction`. | owner saw it with the drawing |
| L22 | The two notices about a full disk name each other. Settings › Alerts has a `When space runs low` row under `Startup disk almost full` with the step and level and `Set in Clean`, and the alert's row says its level in free space; this group, once on, has a `Startup disk almost full` row with its level and `Set in Alerts`. Either notice still fires by itself. | `LowSpaceCopy.inAlerts`, `LowSpaceCopy.diskAlert`, `DiskAlertCopy`; scenes `settings-alerts`, `settings-clean-low-space`. | owner, 2027-01-02, on the drawing |

**Before `Clean for me` is on for release**, two promises change with it, and the owner approves the words: `PRODUCT.md` ("Clean changes
nothing until the user confirms") and the website's "Nothing is cleaned until you confirm". `Ask me` keeps both. The desktop guide names
`Clean for me` then.

## Acceptance criteria

1. Core's preview for good holds exactly what L4 and L5 allow, each item permanent. Check: `clean::tests::unattended`.
2. L7 to L9 and L11 hold with a fake clock, disk and engine. Check: `LowSpaceTests`.
3. Turning the schedule off never stops a low-space run. Check: `LowSpaceTests`.
4. The group, the confirmation and the notices read as drawn. Check: scenes `settings-clean-low-space` and
   `blocks-confirm-dialogs` on CI, then the real window.
5. The Result sheet's offer follows L19 to L21. Check: `LowSpaceTests`, and scenes `board-result-low-space*`.

## Status

- 2026-12-27: core and app built. Criteria 1 to 3 pass: core's tests and the Swift logic checks in a Linux container with stand-ins for
  AppKit. The macOS build, the native checks and the scene have not run; the real window has not been seen. No real Clean has run.
- 2026-12-27, High review (find and break, then check, each by a fresh agent). No path to a wrong deletion was found. Fixed: notices that
  said "nothing to clean", "Still low" or "Nothing was removed" when that was not so; a run core refused read as a find; its scans put off
  the schedule; a disk hovering at the level was cleaned daily; Xcode's preview builds went although the confirmation keeps build output.
- 2026-12-30: merged with `main` at `fa2e9e0d` (the new Settings options). Added L16 to L18, and a level moved and put back during the scan
  now asks. The same Linux checks pass; this commit is not built on macOS yet, and no real Clean has run.
- 2027-01-01: merged with `main` at `a22b7c6c`; `Ask me` is on for release, `Clean for me` is not (L10). The same Linux checks run on it.
- Known limit: a disk that ends a run just over the level and then fills up is silent for the rest of the 7 days (L7, L7a). The
  startup disk alert still speaks. A quit in the 30 seconds after a run that left the disk low loses that run's notice.
- Known limit: a click on a notice after the app was reopened opens Review, since a run's result is not kept across launches.
