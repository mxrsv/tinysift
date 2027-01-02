# Anonymous usage

Started: 2026-12-26 · Owner: maintainer · Repo: `tinysift`; the receiving route is in the website's repository

## Goal

The maintainer learns whether people who install TinySift use it: once, regularly or never, and whether they allow Full Disk Access. Today
only the download count and the total of bytes freed are known.

## Decisions

| ID | Owner's decision (2026-12-26) | Requirement |
| --- | --- | --- |
| US1 | Measure use, anonymously, with few figures. | Ten signals (`UsageSignal`), one a request, with nothing beside them. |
| US2 | Ask on a card of its own with two buttons, chosen over a checkbox ticked ahead on the welcome. | `Not Now` and `Share Anonymous Usage`. Nothing is recorded or sent before the blue button, or the switch in Settings, is pressed. |

## Rules

| Rule | Why |
| --- | --- |
| The Mac remembers what was reached and sends each signal once; no ID is ever made. | The site never has to recognise a Mac to count who came back. |
| Weeks count from the day sharing was first turned on: week 2 is days 7 to 13, week 5 days 28 to 34. "Opened" is the window or the menu bar popover on screen. | An app that starts at login in the menu bar only is not use. |
| A Clean is a run the person confirmed that removed caches, build output or anything else core's Clean lists, from Smart Clean, Projects or Browsers. A scheduled scan or Clean does not count, nor does emptying the Trash alone, moving worktrees, clearing only cookies or history, or a move from Large Files, Duplicates or Applications. | The question is what people do, not what the schedule does, and one Clean followed by Empty Trash is one Clean. |
| Months are UTC's, as the site's days are. | A signal lands in the month it is about. |
| Off, nothing is recorded, and what waits is dropped. On again repeats nothing. | The person's choice holds at once. |
| A signal that fails waits for a later use of the app, an hour at the soonest. A lost answer can make the site count one twice. | Being offline must not read as leaving. |
| Reset all settings leaves the switch. | As with the cleaned total. |
| Return presses neither button on the card. | Pressing it through the cards must not turn sharing on. |
| The card and **What is sent** also name the cleaned total, a switch of its own that is on by default. | Not Now must not read as nothing sent. |
| Only the release bundle sends or records. | As with `CleanStatsReporter`. |

What it cannot tell: who downloads and never opens, who does not share, and whether two signals came from the same Mac.

## Status

- With the welcome's first clean on ([onboarding](2026-12-24-onboarding-and-tour.md), C6), off in a release today, no card asks: the switch in
  Settings is then the only way in. Where to ask later is open.
- On for release since 2026-12-27, on the owner's yes that day, with the onboarding cards: [`UsageSharing.swift`](../../macos/Sources/Tiny/UsageSharing.swift),
  the card in [`GuidedCleanView.swift`](../../macos/Sources/Tiny/GuidedCleanView.swift), [`SharingSettings.swift`](../../macos/Sources/Tiny/SharingSettings.swift).
- The website's route, its tables and the privacy page went live on 2026-12-27.
- Open: one real signal sent from a release build, seen in the site's table; the owner's look at the running app.
