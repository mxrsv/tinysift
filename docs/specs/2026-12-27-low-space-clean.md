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
| L4 | `Clean for me` deletes for good, whatever `Use Trash for rebuilt items` says: a move to the Trash frees nothing. This replaces the scheduled clean's A4 for this feature alone. | Every item of its preview is permanent; one that would go to the Trash even so is left out. | owner |
| L5 | Core picks the items by the scheduled clean's A3, A5, A6 and A8. The app sends no list. | As there. | contract |
| L6 | The level is free space in GB: 20 to start with, 5 to 500. | The row's stepper. | owner saw 20 in the drawing; range by agent |
| L7 | One dip is answered once. It is answered again after the disk was back at the level and dropped again, or after 7 days still below it. | A disk that cleaning cannot help is not cleaned over and over. | owner saw it with the drawing |
| L8 | The disk has to stay below the level for 5 minutes; two scans are never closer than 24 hours; a scan waits until nobody is using the app, and for the person's own first scan. A new step or level starts this count afresh. | `LowSpaceRule`. | agent |
| L9 | Free space is read again after the scan. If it is back at the level, nothing is cleaned or said. | As stated. | agent |
| L10 | Behind `DevFlag.lowSpaceClean` (`LowSpaceSwitch`), off for release until the owner says so. | A distribution build has no such group. | AGENTS.md |
| L11 | Someone back in the app before the run starts is asked instead. Leaving `Clean for me` ends its run before the next item; `Off` also ends its scan. | No item goes after the one under way. | agent |
| L12 | A run says what it freed, in a notification and in the app until dismissed. Still low: it says so, and the click opens Large Files. | One notice per run. | owner saw the words; the in-app line by agent |
| L13 | The confirmation's button is red, as every deletion for good in the app is; the drawing had it blue. | `isDestructive`. | agent, from the app's own rule |

**Before it is on for release**, two promises change with it, and the owner approves the words: `PRODUCT.md` ("Clean changes nothing until
the user confirms") and the website's "Nothing is cleaned until you confirm". `Ask me` keeps both; `Clean for me` does not. The desktop
guide gains the group then.

## Acceptance criteria

1. Core's preview for good holds exactly what L4 and L5 allow, each item permanent. Check: `clean::tests::unattended`.
2. L7 to L9 and L11 hold with a fake clock, disk and engine. Check: `LowSpaceTests`.
3. Turning the schedule off never stops a low-space run. Check: `LowSpaceTests`.
4. The group, the confirmation and the notices read as drawn. Check: scene `settings-clean-low-space` on CI, then the real window.

## Status

- 2026-12-27: core and app built. Criteria 1 to 3 pass: core's tests and the Swift logic checks in a Linux container with stand-ins for
  AppKit. The macOS build, the native checks and the scene have not run; the real window has not been seen. No real Clean has run.
- Known limit: a click on a notice after the app was reopened opens Review, since a run's result is not kept across launches.
