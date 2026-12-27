# The Auto schedule can also Clean

Started: 2026-12-22 · Owner: maintainer · Repos: `tinysift-core` · Task: MXR-244

## Goal

A person who turns this on gets the space back on the schedule's day without opening the app, and never loses anything that does
not come back by itself.

- Demand evidence: the owner's own ask during the real-window walk of 0.17's schedule (2026-12-22): "thêm option có thể clean luôn
  theo AUTO" (an option for Auto to Clean as well). They never read Review and press Clean on the figure alone
  ([default ticks](2026-12-20-smart-clean-default-ticks.md)).
- Not answered yet, asked on 2026-12-22: what is annoying today, for whom, what is true when it is solved, and what would make them
  turn it off. Every decision below marked "agent" is a recommendation taken so the work can go on, never the owner's word.

## Scope

- Core picks what a scheduled Clean may take and builds its preview.
- The app: an off-by-default choice beside the schedule, the run after a scheduled scan, and its notification.

## Out of scope

- A Clean by hand, its ticks, its confirmation and its routes. The CLI. Release 0.17.
- Emptying the Trash, deleting for good, tools (`brew`, `uv`, ...), administrator deletion, project build output.

## Decisions

| ID | Decision | Observable | By |
| --- | --- | --- | --- |
| A1 | Off until the person turns it on; turning the schedule on does not turn it on. | A new or updated install only scans. | agent |
| A2 | Core chooses the items; the app sends no list. | The call takes no candidate ID. | agent |
| A3 | Only a Safe item of a category whose section is Rebuilt and whose route is a move to the Trash. A category that comes back only by a command (Playwright, Cypress, Puppeteer, Xcode's derived data) stays, and so do old releases of agent tools (`agent-releases`), which only installing that version brings back. Narrower than what a scan ticks for a person, who still sees the list. | Review items other than A8's, Your files, build output, the Trash row, tools and administrator items stay. | agent |
| A4 | Every item moves to the Trash, whatever Settings says about rebuilt items: nobody watched the run, so what it took must still be there. Finder offers no Put Back for these moves: a person drags the item out of the Trash. The disk gains space only once the Trash is emptied. | No item of the preview is permanent. | owner, 2026-12-24, over deleting for good. The schedule only: a low disk deletes for good ([low space](2026-12-27-low-space-clean.md), L4) |
| A5 | A private-looking item and one no installed app claims stay. Models, macOS installers and agent release backups stay because they are Review; an item a running process holds is left by the run's own check. | As stated. | agent |
| A6 | Kept rules, the 15-minute preview, single use, the busy gate and every re-check before acting apply as they do to a Clean by hand. | The run goes through `clean_remove`. | contract |
| A7 | Behind a `DevFlag` until the owner says it is on for release. | A distribution build has no such choice. | AGENTS.md |
| A8 | One Review category goes too: `user-caches` (`~/Library/Caches`), and only a folder whose app or tool is known. A folder inside a vendor's (`Google`, `BraveSoftware`) stays: its owner is read from the vendor's name, whichever app made it. Its other rules are A3 to A6's. | A cache no app claims stays; so does every other Review category. | owner: app caches go ("có, cho tự dọn cache của app luôn", 2026-12-22); agent: only with a known owner |
| A9 | Turning the schedule or `Also clean` off, or opening Smart Clean, Large Files or any sheet before the run starts, stops the scheduled Clean. Turning either off also ends a run under way before its next item; what moved stays in the Trash. | No item moves after the item under way. | agent |
| A10 | What a scheduled Clean did is shown in the app until dismissed; the notification follows the scan's Notify switch and macOS's permission. | An in-app notice after every run that moved or tried to move something. | agent |

A1 changes two promises the owner has to approve before release: `PRODUCT.md` ("Clean changes nothing until the user confirms") and the
schedule's note ("Only looks for space; you choose what to clean."). Turning the option on would be the confirmation.

## Acceptance criteria

1. Core's unattended preview holds exactly the items A3 to A5 allow, and nothing else can enter it. Check: `clean::tests::unattended`.
2. With the option on, a due schedule scans, then moves those items to the Trash, and says what it took. Check: native checks on CI,
   then the real window.
3. With the option off, a scheduled scan changes no file. Check: `ScheduledScanTests`.

## Status

- 2026-12-22, core: `clean_preview_unattended` built test-first, criterion 1 met. Each rule of A3 to A5 was removed in turn and a test
  failed every time.
- 2026-12-22, app: the rule, the order of steps and the words are plain Swift in `ScheduledClean.swift`, built test-first with
  `ScheduledCleanTests` (13 checks), which compile and run alone. Wired behind `DevFlag.scheduledClean`: `Also clean` under Settings › Clean's
  schedule, the run after a scheduled scan, the notification.
- Native checks: not run (CI starts only when the owner asks, and they asked for unit tests here). No test covers the wiring itself:
  `CleanState.cleanUnattended`, the setting, the Settings row. Criteria 2 and 3 are open until the real window shows them.
- 2026-12-22, real window (6e30ed1, owner's Mac, last scan moved back 8 days): the due scan started by itself 30 s after launch, the Clean
  followed with no press, 16 crash reports and logs moved to the Trash, 2 items held by a process stayed, and the toast said `Moved 5,8 MB to
  the Trash, 2 items stayed.` **It took 5.8 MB of 9.3 GB found**: core rates nearly every cache Review (App Caches alone held 7.99 GB), so A3
  as written leaves the option with almost nothing to do. The owner decides how far to widen it.
- The same run showed that Playwright's, Cypress's and Puppeteer's browsers were allowed in although only a reinstall brings them back;
  closed test-first the same day.
- 2026-12-22, A8 built test-first in core. Removing "only this category" or "a known owner" fails a test each. Electron apps' caches
  (`electron-app-caches`) stay: their items carry no owner fact.
- A cache whose tool is running is not in the scan at all, so it waits for a later period: on the owner's Mac that is `sccache`'s 7.6 GB
  whenever a Rust build is recent.
- 2026-12-22, A8 on the owner's Mac, scan and preview only, nothing moved: 13 items, 8.37 GB with `sccache` idle (its cache is 8.29 GB of
  it), 75.7 MB while it ran. No real Clean has run with A8 yet. After one, the next Rust build starts without its cache.
- Known limit: when someone is using the app as the scan ends, that period only scans; the next try is a period later.
- 2026-12-24, High review of #268 (find, break, then check, each by a fresh agent). Fixed: Last scan fell to 0 after the run; a Review
  sheet opened during it kept no ticks; a vendor folder's caches passed as known; the run went on after the person came back or turned it
  off; one log that vanished during the scan stopped the whole Clean; a run could end with nothing said (A10); agent releases went (A3).
  A fresh agent read those fixes: the in-app notice left after 4 seconds with nobody there, and a later notice
  replaced it for good. It now waits, and comes back after a later one.
- Known limits from that review: after a scheduled Clean empties a category, the next scan's figure leaves new items in it out until the app
  restarts, as after a Clean by hand (the Clean still takes them). The running-app check asks by process name, which misses tools that run
  as scripts (`pnpm`, perhaps `brew` and others); only the open-files check covers those. The latter is older than this feature and is its own fix.
- Waits for the owner: whether the person ticks which groups go, the four questions under Goal, and the two promises A1 changes.
