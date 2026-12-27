# Smart Clean takes the build output nobody is using

Started: 2026-12-24 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who works with coding agents presses Clean once and gets back the build output of worktrees that are merged or idle, without
opening the Projects sheet and without a rebuild in the work they are doing. Today the whole home's Smart Clean leaves build output out
([`ProjectsPageSwitch`](../../macos/Sources/Tiny/ProjectsPageSwitch.swift)), and the Projects sheet ticks only projects untouched for
90 days ([`PROJECT_SLEEP_DAYS`](../../crates/tiny-core/src/clean/projects.rs)).

- Demand evidence: the owner asked why each clean frees so little while the Mac usually has 50 GB or less free (2026-12-24). No outside
  user has asked.
- Pre-build test: done on 2026-12-24 at 16:04 (+07), read-only, on the owner's Mac, each APFS clone counted once. Of 24.8 GB of build
  output in the scanned roots, 20.3 GB belongs to work in use, 1.5 GB is outside git, and D2's rule ticks about 3 GB. The first
  rule tried (a clean worktree that git calls merged, or one idle for a day) ticked 0.06 GB: git does not see a squash merge, and
  an uncommitted change kept a worktree out for good.
- Post-ship check: over the owner's next five Smart Cleans, Project Output is ticked with more than 0 bytes in at least three, and no
  clean forced a rebuild in a worktree the owner or an agent was using. One forced rebuild stops the rule for review.

## Scope

- Core: when build output counts as idle, in the desktop's scan and again right before it goes.
- Smart Clean on the whole home: the Project Output and Recent Projects groups, what the found figure counts, and their words.
- The Projects tile and sheet after Smart Clean took build output, and the other way round.

## Out of scope

- Finding build output outside today's roots, or `.build` inside hidden folders.
- Xcode's DerivedData (`xcode-derived`): it stays with Projects. The approved picture does not show it, and it was not measured.
- Moving a worktree itself to the Trash, and the Projects sheet's own start ticks and chips (widget-board D232 to D241).
- The scheduled Clean: build output stays out of it (A3 of [scheduled-clean](2026-12-22-scheduled-clean.md)).
- `sift clean`, which keeps `--idle-days`.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Put build output into Smart Clean first, after 0.17 (owner, 2026-12-24). Reverses the 2026-12-06 decision that only Projects offers it. | The whole home's Smart Clean scans and offers `node-modules`, `rust-targets`, `build-folders` and `python-caches`. | AC5 |
| D2 | Tick a merged worktree that has been quiet for 4 hours, a worktree idle for 1 day, and a main checkout idle for 7 days, uncommitted changes included, since only build output goes (owner, 2026-12-24, with the picture; chosen over ticking every worktree quiet for 4 hours, which freed 0.7 GB more that day at the cost of rebuilds). | The rule under Behavior decides Safe; nothing else is ticked ahead. | AC1, AC2 |
| D3 | Build output in use has its own group, last in the list, unticked and not counted in the found figure (owner, 2026-12-24, on the picture). | Recent Projects reads `In use · not counted`. | AC6 |
| D4 | Build output outside git is listed inside Project Output, unticked (owner, 2026-12-24, on the picture). | A `Not in git` line under `Merged or idle`. | AC6 |
| D5 | Behind a switch, with a High review before anyone asks to merge (owner, 2026-12-24). | A new `DevFlag`; off, both screens read as today. | AC8 |
| D6 | Build it now instead of after 0.17.0, then scan to see how much it finds (owner, 2026-12-25). Amends D1's timing only. | The code stays on its branch; the measurement only reads. | None: no behavior |
| D7 | Turn it on for the next release, and name what is hard to get back in the confirmation, in orange (owner, 2026-12-27, the line on a picture). Ends D5. | The switch and the drawing it replaced are gone. | AC5, AC10 |
| D8 | Tick an idle virtualenv ahead like the rest, though only the person makes one again and a package installed beside the list is lost (owner, 2026-12-27, told both). | The rule below; the confirmation names virtualenvs and the commands. | AC1, AC10 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Last activity is the newest of: the last commit, the worktree's `HEAD` and index times, the manifest's time, and the time of every file `git status` lists as changed or untracked. A listed file that is gone counts by its folder's time. A time that cannot be read, or git without an answer, means in use. | Agent's choice: when in doubt, not ticked |
| A project is in use when a process works in its work tree, whatever its age. The scan reads every process's working directory, as the worktree list does (`BusyFolders` in [`status.rs`](../../crates/tiny-core/src/worktrees/status.rs)); today's `held_at_scan` sees only a process that holds the output folder itself. | Code read, 2026-12-24 |
| Merged counts a squash merge: after some commit of the base every file the branch changed read as on the branch, or one commit of the base changed exactly those files by the same lines. What became of the files later does not count. The base is the remote's default branch as last fetched, since a local one is often behind; TinySift never fetches. Checked on 2026-12-25 against this repository: all 57 squash merges since #222 read as merged and none of the 10 open pull requests did, where comparing with the base's newest state alone found 5. | Agent's choice |
| A branch resting on the base counts as merged only when its last commit was made on that branch, a merge of the base included: one that was only fast-forwarded or reset, and a detached worktree, wait the day, and so does one whose last commit a rebase made, when it was then merged with that commit as it is. A branch started from another one that was squash-merged counts as merged with it, since nothing in it is missing on the base. | Agent's choice, from D2's reason (no needless rebuilds) |
| At most 50 commits of the base, the newest first, are compared line by line with a branch, so a file the base changes all the time cannot hold up a scan. | Review, 2026-12-25 |
| A checkout is in use while another one of its repository runs on its output: one inside a Node project's folder, where `node` looks for packages upwards, or one whose own folder holds a link to a folder in it. The folders above count as well, since a workspace's packages are reached through its root. A worktree git would prune is none, and one that cannot be read counts as in use. The other one's own time is a day, or the chosen days for a main checkout, merged or not. | Review, 2026-12-25 |
| A submodule is in use while a process works in the checkout around it. An edit in a submodule, or in another repository or its worktree inside a project, counts as work in that project. | Review, 2026-12-25 |
| When the running processes cannot be listed, every project is in use. | Agent's choice: when in doubt, not ticked |
| A rescan ticks every Safe folder, unlike other groups, because time alone makes them so; a tick the person cleared stays cleared, also after the folder was in use for a while. A folder a run skipped is not one the person cleared. | Review, 2026-12-25 |
| No confirmation that takes a virtualenv says that apps and tools make its items again; Smart Clean's gives the commands for one with a package list; one without is in the orange line. | Review, 2026-12-25; the words follow D2 of [default ticks](2026-12-20-smart-clean-default-ticks.md) |
| The squash test is a function of its own and never feeds `WorktreeStatus::Merged`, which ticks a whole worktree for the Trash: there a wrong answer loses a worktree, here it costs a rebuild. | Agent's choice |
| The squash test only reads: no `git commit-tree` and no `git merge-tree --write-tree`, which write objects into the repository, and only the inspect-only options of [`project_activity.rs`](../../crates/tiny-core/src/clean/providers/project_activity.rs). | Follows the existing rule for git calls |
| Settings › Clean's `Build output is idle after` (7, 14 or 30 days) keeps deciding main checkouts. The 4 hours and the 1 day are fixed. | Agent's choice: no new setting |
| A virtualenv keeps today's rule even in a worktree, since a build does not bring it back: idle for the chosen days with a clean work tree, never ticked outside git. The new rule must agree as well, so it is in use while a process works in its project or another checkout runs on it. | Agent's choice; ticking it at all is D8 |
| A folder's Smart Clean, which already has both groups, follows the same rule. | One rule in core |
| Project Output's caption is `Next build restores it`. The confirmation keeps naming the projects a hand-ticked Recent Projects takes (`rebuildNote`), but one that also loses a virtualenv or a folder no build gives back as it was. A group with nothing but such folders reads `Hard to get back`, one with nothing but virtualenvs besides reads `Review first`, and the last scan's row says the same after a relaunch. | The approved picture; existing copy. The exceptions: review, 2026-12-26 and 2026-12-27 |
| A project ticked by hand in Recent Projects adds to both the found and the selected figure, so selected is never above found. | Agent's choice |
| Select all leaves Recent Projects out; clearing it clears a hand tick there too. | Agent's choice: "not counted" would otherwise turn into 20 GB with one click |
| Project Output's own box and Select all leave `Not in git` out: only its line's tick, or a folder's own, takes it. Select all counts as on without it and keeps a tick made there. Where the group holds nothing else, its box opens and closes the row until something in it is ticked, then clears it. The figure still counts it, as in the approved picture. | Agent's choice, 2026-12-25: a closed row must not tick what it does not name; agreed by the owner, 2026-12-26 |
| What no build gives back as it was (`HardToRestore`, `EditedInside`) follows the same rule. In an idle project or outside git it is Project Output's third line, `Hard to get back`, and counts as found; in a project in use it stays in Recent Projects, whose click leaves it out. Each folder says why, in the Projects sheet's words. | The line: owner, 2026-12-26, on the picture. The rest: agent's choice |
| A `__pycache__` follows the new rule, since Python writes it again by itself; only virtualenvs keep the old one. | Agent's choice |
| Once a work tree's `HEAD`, index or last commit is recent enough to keep it in use, the scan asks git nothing more about it: the answer cannot change, and git is the slow part. | Agent's choice: scan time |
| Project Output's open row lists `Merged or idle`, `Not in git` and `Hard to get back`, then `Show N folders`; the row keeps its folder icon, since the picture's hammer is Xcode's. | Agent's choice |

## Behavior and error cases

- Entry: a Smart Clean scan. Core returns each output folder as Safe or Review, and Swift ticks exactly the Safe ones, as it does now:
  no second "preselected" flag ([clean contract](../internals/clean.md#project-build-output)).
- The rule, first match wins:

  | The project | Risk | Where it shows |
  | --- | --- | --- |
  | A process works in it, or git or a time could not be read | Review | Recent Projects |
  | In git, and a background job may need the folder | Review | Recent Projects |
  | Outside git or idle by one of the next lines, and no build gives the folder back as it was | Review | Project Output, `Hard to get back` |
  | Outside git | Review | Project Output, `Not in git` |
  | Linked worktree, merged, last activity over 4 hours ago | Safe | Project Output, `Merged or idle` |
  | Linked worktree, last activity over 1 day ago | Safe | Project Output, `Merged or idle` |
  | Main checkout, last activity over the chosen days ago | Safe | Project Output, `Merged or idle` |
  | Anything else | Review | Recent Projects |

- Never offered, as today: a folder holding a file git tracks, or a program keypair.
- Right before each item listed as idle goes, `recheck_idle` judges the project again by the same rule, the working processes included. What
  the person ticked under `Not in git` or in Recent Projects goes as ticked, but a virtualenv not when a process started working beside it since. One that is in
  use again is skipped with "its project was used since the scan" and shows under Stayed.
- Cancel and recovery: as every Smart Clean. A stopped run keeps what went before the stop.
- States:

  | State | Behavior |
  | --- | --- |
  | No build output | Project Output is in the names grid; Recent Projects is not drawn. |
  | Only build output in use | Project Output is in the names grid; Recent Projects is the last row. The found figure does not count it. |
  | git is missing | Nothing inside a git work tree is offered, with git's reason, as today. |

- Projects keeps its tile, its sheet and its figure. Once either screen's Clean took a folder, the other stops offering it without a new
  scan, so no cleanup is offered twice; that was the reason for the 2026-12-06 split.

## Acceptance criteria

1. Core tests over temporary repositories with set times, one per line of the rule's table, on both sides of 4 hours, 1 day and the
   chosen days; an uncommitted file edited an hour ago keeps a project in use, and one edited two days ago does not.
2. Core tests for merged: a merge commit, a squash merge, a squash merge followed by a later edit of the same file on the base, one onto a base that had changed the same file, a branch with no commits of its own, a
   stale local base beside a newer remote one, and no base at all. A test pins that a squash-merged worktree is still not `WorktreeStatus::Merged`.
3. A core test compares the repository's object count, refs and index before and after the scan: git wrote nothing.
4. Core and FFI tests: a project used between scan and run, by a file edit or by a process starting in it, is skipped with its reason and
   its folder is still there.
5. Swift checks: the whole home's scan names the four categories; `xcode-derived` stays out.
6. Swift checks: the start selection is exactly the Safe items; the found figure leaves Recent Projects out until a project there is
   ticked; the group is last whatever its size.
7. Swift checks: a folder one screen's Clean took is gone from the other's list and figure.
8. Scene renders of the sheet, then a real-window screenshot once the owner allows the launch.
9. The checks that `AGENTS.md` lists for `crates/**` and `macos/**` pass. Native checks run in CI when the owner asks.
10. Swift checks: the confirmation names the size and the projects of what is hard to get back, largest first, two of one name by the folder each is in, a virtualenv with no package list by itself and that folder, and nothing when none is taken; it gives the commands for a virtualenv with a package list; every
    dialog built on it keeps the line.

## Constraints

- No new deletion route and no raw deletion call; the tracked-file and keypair guards stay as they are.
- Every git call keeps the inspect-only options and is asked once per repository per scan.
- Tests use temporary homes and repositories. No real clean runs on the owner's Mac.

## Build order

1. Core: last activity with uncommitted files, the working processes and the squash test; then the rule and `recheck_idle`, handed in by
   the app so that a build with the switch off keeps today's rule. Verify: AC1 to AC4.
2. App: the switch, the two groups, the found figure and the words. Verify: AC5, AC6 and AC8.
3. App: Projects and Smart Clean drop what the other took. Verify: AC7.
4. The [clean contract](../internals/clean.md), [desktop clean](../internals/desktop-clean.md), the widget-board spec's Projects lines
   and, when the switch goes, the [desktop guide](../user/desktop.md).

## Status

- Measured on the owner's Mac (2026-12-25, read-only, at `ff55519`, two runs each way): Smart Clean ticks 10.9 GB with build output and
  4.7 GB without. Of the 6.2 GB between them 4.4 GB is in idle worktrees and 1.8 GB in merged ones; 14.8 GB more is in use and 0.7 GB
  outside git. A scan takes 29 s instead of 16 s, `node_modules` alone 11 s of it. Before the squash test above nothing was ticked.
- Done: steps 1 to 4 (pull request 276, with four rounds of High review), `Not in git` and `Hard to get back` on a tick of their own (304,
  325), and the cut-over: on in every build, no switch.
- Next: the running app on the owner's Mac (AC8), and the post-ship check above.
- Blockers: none.
