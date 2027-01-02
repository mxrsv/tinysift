# Startup files of removed apps

Started: 2027-01-01 · Owner: maintainer · Builds on: [Login Items page](2026-12-04-login-items-page.md), [widget board](2026-12-13-widget-board.md)

## Goal

An app that was removed leaves the file that starts its helper. Login Items says `App is gone` and can only switch it off. A person can
move such files to the Trash from that sheet, and no file that may still be wanted is ever offered.

- Demand evidence: the owner's pick of this work (2027-01-01) from a drawing of the sheet with these rows first.

## Scope

- `~/Library/LaunchAgents/*.plist` of apps that are gone: listed first in the Login Items sheet, ticked by hand, moved to the Trash.

## Out of scope

- Anything in `/Library`: an administrator changes it in System Settings, as today. Leftovers, which never lists these files.
- The program or any other file of the app. `sift`, which only lists login items and whose output does not change.
- Undo from the sheet: the file waits in the Trash.

## Decisions

| ID | Decision | Observable | By |
| --- | --- | --- | --- |
| S1 | Files go to the Trash and none is ticked for the person. Items that need an administrator stay as they are. | Every visit to the sheet starts with no tick. | owner |
| S2 | A file is offered only when all of this holds: it is a readable launch agent directly in `~/Library/LaunchAgents`, no link on the way; its plist names an app and no such app is installed; no app Spotlight lists anywhere, no app in the app folders and none that runs has the label's or the named id's vendor, or a name that starts with the app's; an app named by its path alone lay in an app folder; its program is missing from an app folder, `/Library` or `~/Library`; nothing runs under its label; the label is not `com.apple.*`, an installed app's id or an extension of one; its files are in no folder macOS asks about. | A gone app's agent whose program is still there keeps its switch and `App is gone`, and so does one whose app was moved to Downloads or whose maker has another app here. | agent, from the tools below |
| S3 | A program missing from anywhere else is never enough: a build folder comes back, a disk may not be connected. | Never offered. | agent |
| S4 | Core freezes the ticked files in a preview used once, and the dialog names exactly those. The move reads everything again and takes a file only when it is the same file and S2 still holds, then repeats uninstall's path checks right before it. | One that changed is skipped and named. | contract |
| S5 | After a file moved, launchd is told to forget the job it read from that very file. Another file's job with the same label is left alone. | `launchctl bootout` only when `print` names the moved path. | agent |
| S6 | No permanent deletion, no administrator, no second route and no retry. | A failure is said on the result line. | contract |
| S7 | Off for release behind `DevFlag.startupFiles` (`StartupFilesSwitch`) until the owner says it is on. | A distribution build's sheet is as before. | owner |

## What other tools do

- [Mole](https://github.com/tw93/Mole) (`lib/clean/hints.sh`) looks at the same folder alone, skips `com.apple.*` and system programs, and
  flags an agent whose program is missing from an app's place, or whose associated app Spotlight does not find. It only hints.
- A [published clean-up script](https://gist.github.com/thomaswitt/c5efaa6635356edfa0b204f05b260893) removes every agent outside a keep
  list, which S2 rules out.

S2 asks for both of Mole's signs at once, since TinySift moves the file, and for Leftovers' rule that nothing of the same vendor is here.
When Spotlight lists no app, or takes over 5 seconds, what is installed is not known and nothing is offered.
Not told: an app renamed to another name altogether, whose startup file carries another maker's label and no app id.

## Checks

- Rust: `login_items::tests::startup_files` (S2 to S6) and `login_items::startup_files::tests` in `tiny-ffi` (S4), on temporary folders with a fake
  launchd and Trash. Swift: `StartupFilesTests`. Scene: `board-login-items-left`.
- The user guide gets its words in the change that turns this on.
- Not done yet: the native checks, the real app's window, and a real move on a Mac.
