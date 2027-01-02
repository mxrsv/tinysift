# Clean pipeline

> For maintainers. Using TinySift? See [docs/user/clean.md](../user/clean.md).

Providers, discovery and both execute paths live in
[`tiny-core/src/clean/`](../../crates/tiny-core/src/clean/mod.rs). The CLI's flow is
[`render/clean/mod.rs`](../../crates/tiny/src/render/clean/mod.rs); the app's (scan, preview,
checked removal) is [`tiny-ffi/src/clean.rs`](../../crates/tiny-ffi/src/clean.rs) and
[`clean/removal.rs`](../../crates/tiny-ffi/src/clean/removal.rs). Terms are in the
[glossary](glossary.md).

## Validation first

[`cli_validate.rs`](../../crates/tiny/src/render/clean/cli_validate.rs) refuses the bad flag
combinations before any
filesystem access. `TINY_CONFIRM_HARD` is injected as a boolean (`validate_with_env`) so tests
never set process environment. Core repeats `idle_days > 0` (`validate_options`), because
the app reaches discovery without clap, and refuses a `build_output_safe_days` below
`BUILD_OUTPUT_SAFE_DAYS`, which only the app sets.

## The provider registry

A category exists only when its id appears in `all_providers_with`, `known_category_ids`,
`category_family` and `comes_back` in
[`providers/mod.rs`](../../crates/tiny-core/src/clean/providers/mod.rs), and in the `SECTIONS`
table test beside them. Tests require the providers in `known_category_ids` order, each with an
`inclusion_reason` and a `comes_back` answer; `category_family` panics on an unknown id.
`category_section` derives the desktop section from `comes_back` (Rebuilt, or Your files when
nothing recreates the items), except `node-modules`, `rust-targets` and `build-folders`, which are
Project build output. The `SECTIONS` test fails until a new id gets a deliberate section, so build output never
lands in Rebuilt just because a build restores it.

`clean_places(options)` (`FfiCleanPlace`: `id`, `label`) lists the categories `clean_discover` would
scan with the same options, from the same `select_providers_with`, so a count shown before a scan is
never hard-coded. It is the most a scan can return: a category whose tool or folder is absent
(`available()` false without a `required_tool`) is dropped from the scan result. The
`places` tests fail when the list drifts from the registry, the visibility filter or `category_section`.

Desktop eligibility is deny by default. `desktop_trash_paths()` is true only when cleanup is
exactly "move each listed path to Trash", and `Destructive` risk is always report only
(`desktop_report_only`). Two narrow exceptions each have their own provider flag and their own
sink: `desktop_empties_trash()` (only `trash`) and `desktop_tool()` (uv, pnpm, Bun, pip,
Homebrew, Docker, simulator devices and runtimes). `desktop_report_only` keeps its answer for them (`Destructive`, `NotPerPathTrash`): it
means "no per-path unprivileged route", and the flag decides what the app may do instead.
`needs_admin()` (system simulator caches) stays `NeedsAdministrator`, report-only
([why](#deletion-as-administrator)). The `DESKTOP_TRASH` table test fails
until a new id gets a deliberate decision. A provider whose paths come from a tool's output sets
`roots_from_tool_output()`, and the app refuses its items outside the home folder. Shared helpers (`root_as_item`,
`run_tool`, `is_idle`, ...) sit in the same file;
[`project_activity.rs`](../../crates/tiny-core/src/clean/providers/project_activity.rs) decides
whether a project is idle.

## Selection and discovery

[`discover.rs`](../../crates/tiny-core/src/clean/discover.rs) picks providers by risk unless
`--category` is given, which counts as consent and ignores the `--include-*` flags. A category
that `needs_admin` is left out of the CLI's default selection and appears only when named, so it
is refused with a reason instead of listed and then failed. The app always scans Safe and
Review, and `Destructive` only for the Trash row when it sets `include_trash`
([native discovery](../../crates/tiny-ffi/src/clean.rs)).

`discover_checked` runs each provider in isolation and records found, app running, unavailable
(missing tool or failed probe) or failed. The CLI prints a failed category and a failed
probe and stops before cleanup (`cli_discovery`). The app keeps every outcome. Both leave out `/`, the
home folder, its ancestors and tool-printed paths outside home
([`protected_reason`](../../crates/tiny-core/src/clean/trash_plan.rs)), which the executor would refuse; the CLI
keeps such a cache when its own tool empties it (uv, pnpm, Bun, pip, conda).

App gating has two mechanisms, both `pgrep -a -x` on a process name (`pnpm` adds a third check, below). `-a` counts
`pgrep`'s own ancestors, so `sift clean` sees the terminal, editor, agent or package script it runs inside. `quit_apps()` (default
`requires_app_quit()`) skips the whole category while its app runs. `browser-caches`, `browser-offline-data`,
`chat-caches`, `streaming-caches` and `user-caches` instead drop only a running app's paths
inside `discover()` (`ScanContext::known_running`). Right before each move the app re-checks
`item_apps(path)` and `check_item(path)`. The [CLI executor](../../crates/tiny-core/src/clean/execute.rs)
removes paths through that same check, and asks both with `RunnerProbe` before a tool-backed batch. A failed
probe never means "not running", in the app and in `sift` alike (`RunnerProbe`): it marks the category
unavailable, which stops `sift clean` before anything is removed, or refuses the move, while per-path discovery keeps the path for that re-check
([`process.rs`](../../crates/tiny-core/src/clean/process.rs)).

`pnpm` runs as `node …/pnpm.cjs` under npm and Corepack installs, so a process name cannot show
it. Its `check_item` also asks `command_line_running`, a `pgrep -f` on the command line anchored
on a path component, so `pnpm-lock.yaml` and the store path do not match. `puppeteer` gates per
path: each build folder names its browser (`item_apps`), and an unrecognised path is gated on
every browser. With `CleanOptions::headless_chrome`, `user-caches` lists `Google/Chrome-headless` as an item no open Chrome holds:
`check_item` refuses it while a Chrome runs with `--headless` or a file in it is less than a day old
([`headless_chrome.rs`](../../crates/tiny-core/src/clean/providers/headless_chrome.rs)). `playwright` gates the same way, per build, and offers only builds holding
Playwright's `INSTALLATION_COMPLETE` marker; while `ms-playwright/__dirlock` was touched in the last
minute (an install holds it and touches it every 5 s) it offers nothing, and `check_item` refuses
([`test_browsers.rs`](../../crates/tiny-core/src/clean/providers/test_browsers.rs)). `cypress`
gates on the Cypress process; its discovery also waits while `ditto` (Cypress's unzip) runs, a check
`item_apps` does not repeat, since the app would ask the user to quit a system tool. `codex-releases` and `codex-runtimes` gate on the Codex processes and on ChatGPT
(which installs the runtime).

`agent-releases` ([`agent_releases.rs`](../../crates/tiny-core/src/clean/providers/agent_releases.rs))
has no app gate, because an agent's other sessions run all day: it keeps, per agent (`AGENTS`: Claude
Code, Cursor Agent, Copilot CLI), the release its launcher link in `~/.local/bin` resolves to, the one
before it by version number, every newer one (an updater downloads the next release before it moves
the link) and any release `running_from` does not answer `Nobody` for, at scan and again in
`check_item`. A launcher that is missing, not a link, broken or resolving outside the versions folder
offers nothing. A superseded release is Safe, guarded by those keep rules. Claude Code's
`<version>.backup.<stamp>` files go once `BACKUP_IDLE_DAYS` old, as Review and to the Trash in every mode
(`item_trash_only`, which `removal_for` asks per item; `hard_delete_refusal` makes the CLI refuse `--hard` for them).
Claude Desktop's own `claude-code/<version>` and `claude-code-vm/<version>` follow the same keep rule
with `claude-code-vm/.sdk-version` naming the current one (as Mole reads it): a marker naming a version
missing from either folder keeps all, and nothing of them is offered while `Claude` runs (`item_apps`).

`agent-transcripts` ([`agent_transcripts.rs`](../../crates/tiny-core/src/clean/providers/agent_transcripts.rs)) is
Review in Your files (I1): a session is `<uuid>.jsonl` plus the `<uuid>/` folder beside it, judged together by the
newest file in either (`idle_for`, which fails closed on anything it cannot read), and offered after
`TRANSCRIPT_IDLE_DAYS`; Codex is judged per day folder, which also stays while a Codex process holds a file in it
(`OpenFiles::held_by`: a session resumed there) or would not list its open files (`CannotTell`, fail closed). A project is in use when a `~/.claude/sessions/<pid>.json`
whose process is alive names its folder (`project_folder_name`: every UTF-16 unit of the `cwd` that is no ASCII
letter or digit becomes `-`); a record that cannot be read refuses every project. A session's items carry
`Evidence::AgentProject` with the project folder's last component, traced back by `project_of`: a walk down from `/`
through real folders whose encoded names match, absent when no folder or more than one matches (the folder is gone,
or `a-b` and `a/b` both exist). Codex day folders carry none. Its `hard_delete_refusal`
keeps the CLI's `--hard` from deleting one either. Claude Code deletes its own transcripts after
`cleanupPeriodDays` (30 by default), so `TRANSCRIPT_IDLE_DAYS` is 14 (owner, 2026-11-29): at 30 almost only
Codex's were found. `agent-logs` offers entries of
`~/.claude/debug` and `shell-snapshots` after `LOG_IDLE_DAYS`, as Safe, except anything since the oldest live
session's `startedAt` (`oldest_live_start`, less an hour): a snapshot is written once at a session's start and
read for every command, so its age says nothing about use.

## Project build output

The project providers (`node-modules`, `rust-targets`, `python-caches`, `build-folders`) share one
walk of each dev root per scan ([`project_walk.rs`](../../crates/tiny-core/src/clean/providers/project_walk.rs),
kept in the `ScanContext`): each walker keeps its own rule of what it records and where it stops,
the walk goes into a folder while any walker wants it, and unreadable entries count only for the
walkers that read them. A rule changes there, never in a provider's own walk. A project's git
activity is asked once per scan too, so a `package.json` judged for `node_modules` is not asked
again for `.next` or `dist`.

`node-modules`, `rust-targets` and `build-folders` list build output inside projects.
`build-folders` offers a folder by its name plus proof: the project file that names its tool beside it, the
tool's own files inside it, or both, and its `check_item` repeats that proof. `RULES` holds the plain cases and
`named_proof` the ones that ask for more
([`build_folders.rs`](../../crates/tiny-core/src/clean/providers/build_folders.rs)). A new rule goes in the table and in
the `PROVEN` test, which takes each piece of proof away in turn. Never add a folder by name alone, because git
ignores it (`out` often holds sources and videos), or one that holds results a build does not give back (Unity's
`Build`, Unreal's `Saved` and `Binaries`).

Some folders are known by what their tool writes, whatever their name: cargo's target (`CACHEDIR.TAG` naming cargo and
`.rustc_info.json`), SwiftPM's scratch folder (its tag) and a virtualenv (`pyvenv.cfg` and nothing at the top but a virtualenv's
own entries, since `python -m venv .` turns the project folder into one). The walk sees the file in a listing it reads anyway
(`marked_for`). A tag in a folder that holds a manifest or `.git` marks nothing, and a tag alone proves nothing, as any
program may write one (`cache_tag`).

A folder that takes hours, a download or a guess to restore carries `Evidence::HardToRestore` and is never Safe: the
engines' import caches (Unity, Unreal, Godot), `zig-out`, PHP's `vendor`, Bundler's `vendor/bundle`, Elixir's `deps`, `.terraform`, a
virtualenv beside no package list (listed only when it holds nothing but a virtualenv's own entries) and a `node_modules` no
lockfile covers (`has_lockfile`: its own, or one above that names it as a workspace package). The Projects sheet ticks build output
beyond the Safe items (a sleeping project), so `FfiProjectOutput.unticked` and `CleanState.staysUnticked` keep
these and the ones the guards below mark out of the start ticks. The Projects sheet says why under the folder
([`ProjectsModel.whyUnticked`](../../macos/Sources/Tiny/ProjectsModel.swift)), one reason per folder: a changed file first, then what is hard to restore, then a job.
When the mark is all that keeps such a folder from Safe, `leave_to_user` adds `Evidence::IdleProject`, so Smart Clean can tell it from one in use.

The CLI offers only projects
idle for `--idle-days`, as Review. The app sets `all_build_output` and lists every project, so the
Review default would hide most of the disk: an item is Safe when the project is in a git work tree
and its manifest, last commit and working tree are all older than `build_output_safe_days` (the
app's choice, 7 by default and never fewer) with every fact checked, and Review when it is active, outside git (`NotGitRepo`: a manifest's age
alone proves nothing) or git cannot tell. The commit and the working tree are the whole work
tree's, asked once per repository per scan from its root (`repository_activity`): one idle folder
of a repository in use still serves the rest of it. The category stays Review, so Swift preselects exactly
the Safe items by risk. Do not add a separate "preselected" flag that bypasses risk.

With `quiet_worktrees` on top (every Smart Clean scan; the Projects page and the CLI never set it) Safe
asks instead when the work on the project stopped
([`project_quiet.rs`](../../crates/tiny-core/src/clean/providers/project_quiet.rs),
[spec](../specs/2026-12-24-smart-clean-build-output.md)): a linked worktree whose work is on the default branch, squash merges
included, after 4 hours, any other linked worktree after a day, a main checkout after `build_output_safe_days`. The last activity is
the newest of the commit, the checkout, the manifest and every uncommitted file, so an old uncommitted change no longer keeps a
project in use for good. A process working in the project, an unreadable time or git without an answer makes it Review, and so does a
checkout at work on another one's output (`borrowers`). Repositories inside the project, submodules too, are asked themselves. Its test for
a squash merge never feeds `WorktreeStatus::Merged`, which ticks a whole worktree for the Trash: there a wrong answer loses work, here
it costs a rebuild. A path git lists never becomes an argument of a later call, except the folder after `-C`, and a commit only when it is
an object's name: a path on the base can read `--output=<file>`, which empties that file. No build brings a virtualenv back, so one is Safe only when both rules say so; a
`__pycache__` follows this one.

A folder that holds a file git tracks is never offered, and `check_item` repeats the test through
`refuse_tracked` right before acting, in the CLI executor too. When git cannot list the tracked
files (no Command Line Tools), the folder is not offered either, and `FfiCleanCategory.refused`
says why with git's first stderr line. A folder that holds tracked files is noted as refused too
(`git tracks files inside it`), so the Projects page can show it as kept.

More guards protect what no build brings back
([`build_guards.rs`](../../crates/tiny-core/src/clean/providers/build_guards.rs),
[`launch_agents.rs`](../../crates/tiny-core/src/clean/providers/launch_agents.rs)):

- A folder a LaunchAgent or LaunchDaemon runs from is refused (`LaunchAgents::run_from`): the job names the folder or runs in the
  project folder around it, and for `node_modules` names any file of that project. The job may not run during the scan, so no
  process shows it. A job that names anything else in the same repository may start the program through a script, and a linked
  command may load the project's `dist`, so there the folder is Review with `Evidence::JobMayNeedIt` (`may_need`), as everything is while the user's own jobs cannot all be read. The plists are
  searched as text. A folder a link in `~/.local/bin`, `~/bin`, `/usr/local/bin` or `/opt/homebrew/bin` leads into or through is refused
  too, and so are the `node_modules` and virtualenv of a project it leads into (`npm link`). `check_item` repeats both refusals, and
  the recheck of an item offered as idle repeats `may_need`.
- A folder holding a git repository is refused, by the scan and by `check_item` (`repository_refusal`). SwiftPM's `checkouts` and
  CMake's `_deps` are the tools' own clones and pass.
- A `node_modules` with a file newer than the install's record (`.package-lock.json`, `.modules.yaml`, `.yarn-integrity`,
  `.yarn-state.yml`) by over a minute is Review with `Evidence::EditedInside`; dot folders are tools' caches and do not count.
  A workspace package is judged by the workspace's record. Without one (Bun, npm before 7) an edit cannot be told. The scan sees
  both while it sizes the folder.
- A .NET `bin` or a `.dart_tool` holding a database is Review with `Evidence::HardToRestore`: a program run from there wrote it.
  The recheck of a Safe one looks again (`refuse_if_database`).

The walk leaves out a folder kept only in iCloud (`is_dataless`), whose listing would download it, one on another volume, and an
installed Conda, Emscripten or Flutter (`is_installed_tool`), wherever it lies. The CLI never lists output whose only manifest is
the tool's own file inside it: that file does not say when the project was last used.

A name does not prove a folder rebuildable: `anchor build` and `cargo build-sbf` write
`target/deploy/<program>-keypair.json` once and reuse it as the program's on-chain id, git
ignores `target/`, and `BuildOutput` is deleted for good in Permanent mode. `keypair_refusal`,
shared by discovery (`assess_build_output`, before any git call) and `refuse_tracked`, refuses a
folder whose `deploy` is a real directory (`symlink_metadata`) holding a name ending
`-keypair.json`, or one that cannot be listed; both are noted as refused with the reason. A
`deploy` that is a symlink or a file passes, since removal never follows it. A folder named
`deploy` is looked into itself as well, so the guard refuses it even though nothing offers it.
`rust-targets` does not drop such a project: `around_program_keypair` offers the real folders
beside a `deploy/` that holds a keypair (`debug`, `release`, `sbf-solana-solana`, `idl`, `types`)
one by one, each through `assess_build_output`, and notes `deploy/` as refused; loose files stay.
`recheck_idle` judges such a part by the manifest beside its `target/` (`manifest_of`). A
`deploy/` that cannot be listed still refuses `target/` whole.

`python-caches` follows `all_build_output` like the others: the desktop lists every project's
virtualenvs (Safe or Review by the same rule, through `assess_build_output`) and every
`__pycache__` git does not track (one `git ls-files` per repository, `tracked_pycache_dirs`), and
`check_item` repeats the tracked-file test.

### Projects

[`projects.rs`](../../crates/tiny-core/src/clean/projects.rs) groups what those four categories
offered and refused into one record per project for the Projects page; the folders stay ordinary
clean candidates, so preview, consent and the busy gate are unchanged. FFI `clean_projects`
returns `FfiProject` records from the Projects page's own last scan ([a page's own scan](#a-pages-own-scan)),
read-only and outside the operation gate; Smart Clean's scans never feed it. A project is the git work tree holding the output (an
agent worktree is its own project, named `<project> · <worktree>` under a `workspaces` folder; a linked git worktree, whose `.git` is a file whose `gitdir:` names an admin folder holding `commondir`, is flagged `linked_worktree` / Swift `linkedWorktree`, and a submodule is not; the app hides a flagged project only while it shows that worktree's own row, so nothing is counted twice and nothing becomes unreachable), or,
outside git or when the work tree reaches up to the home, the nearest folder holding a manifest.
`xcode-derived` is offered one folder per project (`<Name>-<hash>`, not the whole DerivedData root) so the Projects page
can file each under its project: the `WorkspacePath` in the folder's `info.plist` names the workspace, and the
project is the folder holding it. A folder whose workspace is gone, or that names none (`ModuleCache.noindex`), is a project
on its own with no activity, so it never sleeps and is never ticked for the user.
Its activity is read in full (`full_activity`, no early exit on a fresh manifest or commit): the newer of the
manifest edit and the last commit, or "now" with uncommitted changes. It sleeps when git answered
(`activity_proven`), nothing is uncommitted and the last fact is more than `PROJECT_SLEEP_DAYS` (90) old,
whatever the idle setting says. Outside git, or when git cannot answer, a project never sleeps and a client
must not tick it for the user. Kept output (tracked files, a program keypair) has no candidate and size 0.

A scan can be days old when Clean runs, and `npm install` keeps a folder's inode, so the
fingerprint does not notice a project back in use. Right before acting on build output offered
as idle (Safe, or with `Evidence::IdleProject`: `offered_as_idle`), or on a virtualenv, the checked
executor, the app's and `sift clean`'s, asks `recheck_idle`, which judges the project again by the
same rule (`refuse_if_used_since`) and skips it with "its project was used since the scan"
([`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)). One context
lasts the whole run, so a project is judged once however many of its folders go. Other Review build
output, of a project in use or outside git that the user ticked on purpose, is not judged again. A
virtualenv with no package list is, without `quiet_worktrees`, only refused while a process works
beside it. The scan itself still has no age: sizes and the Review sheet's idle days are the scan's.

## Mapping actions

The CLI removes paths through the desktop's [`execute_checked`](#the-desktops-checked-removal), one category at a time;
only a tool category (uv, pnpm, Homebrew, Docker and the like) runs its provider's `execute`, whose default refuses.
[`execute.rs`](../../crates/tiny-core/src/clean/execute.rs) maps the menu choice to one exec
action per provider with `map_action`:

| Menu choice | `trash` provider         | every other provider     |
| ----------- | ------------------------ | ------------------------ |
| Trash       | refused before execution | `ExecAction::Trash`      |
| Hard delete | `ExecAction::EmptyTrash` | `ExecAction::HardDelete` |

A tool category removes for good under either choice. [`removed_for_good`](../../crates/tiny-core/src/clean/providers/mod.rs) names those
from the providers themselves, so the plan and the menu of `sift clean` never call one recoverable. The menu has a Trash row only
when a path still selected after the review can go there and the Trash itself is not selected (`Destination`).

A path's action then becomes a `Removal` (`removal_of`): Trash moves through `FinderTrash`, so Put Back works; Hard delete
is `Removal::HardDelete`, which the desktop never plans, except that `trash_in_every_mode` categories still go to the Trash
and an item with a `hard_delete_refusal` stays; the Trash row is `EmptyTrash`. `execute_checked` compares each item with
what the scan saw: `CategoryGroup.seen` (`SeenAtScan`) carries the fingerprints and discovery roots the CLI's own
discovery recorded. It is never serialized, and a path without a fingerprint is not removed.

The Trash row runs first (`run_order`): a model that Hard delete moves to the Trash must not be emptied with it, nor
make the Trash differ from what the scan listed. When emptying fails or times out, nothing is moved there after it. A folder deleted only in part is in `ExecReport.partly_removed` with
the bytes it freed, as well as in `failed`.

Excluded paths and overlapping selected ancestors/descendants leave each group before
anything runs; retained overlaps are explained in the existing failure report. A path that fails or is kept is
recorded in `ExecReport.failed` and the run continues; an error from a tool as a whole
aborts the remaining groups, after earlier groups were already acted on.

## A scan replaces only the categories it covers

`clean_discover` with category IDs scans those categories and, only when the scan completes,
replaces their candidates ([store](../../crates/tiny-ffi/src/clean/discovery_store.rs)). Every
other category keeps its candidates, IDs and results; an empty list scans by risk flags and
replaces everything, which is what a caller that always scans everything sees. The rest follows
from that, and each part is a trap if it slips:

- **Nothing is stored before the scan completes.** A cancelled or failed scan leaves every
  category and every preview as it was. A category the scan covered but did not report (its tool
  or folder is absent) is dropped, because the scan replaced it; one reported as running, failed
  or unavailable shows that state, not its earlier result.
- **Candidate IDs are `d{scan}-{n}` with a session-unique scan number**, so a replaced
  category's old IDs are refused ("scan again") and a kept category's IDs stay valid. Never
  derive an ID from the merged set's size.
- **Each candidate holds the options its scan used** (`idle_days`, `all_build_output`, ...).
  [`providers_scanned_with`](../../crates/tiny-ffi/src/clean/removal.rs) builds providers once
  per distinct options value and keeps only the categories scanned with it, so a category is never
  guarded by another scan's options. The categories counted are those of the run's items and of
  every candidate an item covers, which the executor gates too; a covered category left out is
  skipped as `UnknownCategory`. Options are compared without the category list, which no provider
  reads, so scans with equal settings share one build.
- **Derived values come from the merged set.** Each candidate keeps every shared block its walk
  saw (`shared_seen`); `shared` is recomputed from them after each merge, because a block one
  scan cannot complete another can. Covered and overlapping paths are computed at preview time
  over the merged set.
- **A preview is stale, not replaced, by a rescan.** `consume_preview` refuses it when a
  selected candidate is gone or the set of candidates under an item's path changed since the
  preview was built; a preview of untouched categories runs until its TTL. A scan and a run still
  never overlap: a run is a write, and the [gate](../../crates/tiny-ffi/src/session.rs) refuses
  a write while any feature's scan runs, and every scan while a write runs.

## Folders to search for projects

`FfiCleanOptions.project_folders` (spec [settings redesign](../specs/2026-12-14-settings-redesign.md) S8) adds folders of the home to the
[dev search roots](glossary.md) of one scan. `judge_added` in
[`project_roots.rs`](../../crates/tiny-core/src/clean/providers/project_roots.rs) refuses a folder outside the home or on another volume, one
reached through a link, a hidden one, one that holds what macOS, apps or tools installed, and a cloud app's; every scan judges the list again, so a
folder that changed since is left out. A folder inside a root, or around one, never makes two roots overlap. The app asks
`check_project_folders` ([`project_folders.rs`](../../crates/tiny-ffi/src/project_folders.rs)) for the reason it shows. The walk of an added folder steps over
apps and other packages, and over a folder named as a cloud app names its own (`with_added_roots`), since the Desktop and Downloads can hold
either. Removing a folder discards the results found with it, so nothing in it can be cleaned before a new scan. What is found there passes
the same idle, app and Kept path checks as in any other root. `sift` passes no folder.

## Folders to leave alone

`set_left_out_folders(folders)` ([`left_out.rs`](../../crates/tiny-ffi/src/left_out.rs), spec
[settings redesign](../specs/2026-12-14-settings-redesign.md) S8 and S26) gives the session the folders the person wants left alone.
The app sends the whole list at launch and after each change, before it stores it.

- **One list, every cleanup scan.** The home's scan, a folder's, the Projects and Browsers pages', a scheduled one, Large Files and Duplicates
  read it from the session, so no new caller can forget it. [`LeftOutFolders`](../../crates/tiny-core/src/clean/left_out.rs) in core compares
  each folder both as given and with its links resolved. The walks do not enter such a folder; what a category finds some other way is dropped
  after its scan (`without_left_out` in [`discover.rs`](../../crates/tiny-core/src/clean/discover.rs)).
- **A path around one is dropped too.** A cache folder that holds a left-out folder would take it along, so it is not listed, nor is a
  tool category whose command works on such a place (`tool_works_in`).
- **Whole folders of the user's too.** The Browsers scan drops a profile whose data is in, or holds, such a folder, with its Privacy clean, and
  `worktree_list` drops such a worktree, so neither can be named to a write.
- **It only takes away.** No safety rule reads it, and it is not protection: a Kept path is what stops every clean. Uninstall, Storage, Docker,
  Leftovers and `sift` do not read it. It decides what is listed, at the scan: a tool's own command, such as `brew cleanup` or `pnpm store prune`,
  may still tidy a place that came into its reach after that.
- **A change drops every scan and preview** of Smart Clean, Projects, Browsers, Large Files and Duplicates, since they may hold what is left out
  now. The worktree list goes too. An Undo stays. It is `Busy` while a scan or a write runs, and `InvalidInput` for a path that is not absolute or is `/`.
- Duplicates does not see a copy in a left-out folder, so a file whose other copy is there is not listed. That errs towards keeping.

## A scan of one folder

`clean_discover_in(root, options, …)` is Smart Clean's folder scan ([`clean.rs`](../../crates/tiny-ffi/src/clean.rs)).
`root` is checked first by the helper Large Files uses ([`folder_in_home`](../../crates/tiny-ffi/src/lib.rs)): absolute,
an existing folder, inside the home once resolved, and for Clean not a link itself; anything else is `InvalidInput`. Clean
also refuses, as `NotProjectFolder`, a folder in `Library`, in a hidden folder of the home at any depth, or in or at a macOS
package such as an `.app` (`clean_folder_root`, `providers::folder_scan_allowed`): those hold apps' and tools' own files, an
editor's extension or a language's packages, whose `dist`, `node_modules` and `__pycache__` the project rules would offer as
build output that comes back, and an installed extension's code does not. Either way nothing is scanned. The walk of a folder
scan also steps over every package inside the folder (`ScanContext::skipping_packages`, `package_dir::is_package`); the
whole-home scan walks as before. Core then sets `CleanOptions::root`, and
[`all_providers_with`](../../crates/tiny-core/src/clean/providers/mod.rs) builds only the build-output providers
(`FOLDER_CATEGORY_IDS`: `node-modules`, `python-caches`, `rust-targets`, `build-folders`), each walking from that folder
instead of the home's project folders with every rule it applies there.

- **Two slots, never merged.** The session keeps the home's discovery and, apart from it, the folder's (`Scope::Home`,
  `Scope::Folder`), each with its own preview. A folder scan replaces only the previous folder scan; the home's
  candidates, IDs and preview stay valid. IDs come from one counter, so a candidate or preview ID names its slot:
  `clean_preview*` takes every ID from one slot (a mix is `PreviewInvalid`), and `clean_remove`/`clean_execute` find
  the slot by the preview ID. Removal is unchanged: a candidate keeps its options, `root` included, so
  `providers_scanned_with` rebuilds the folder's providers.
- **Rules per slot.** `clean_protection` and `clean_unkeep` answer about the home's candidates, `clean_folder_protection`
  and `clean_folder_unkeep` about the folder's; `clean_keep` answers about its candidate's slot. A rule write drops
  every slot's preview, the pages' included.
- `clean_discard_folder` forgets the folder slot (the app's way back to the whole home); nothing is scanned.

## A Clean with nobody watching

`clean_preview_unattended(mode, skipping)` ([`unattended.rs`](../../crates/tiny-ffi/src/clean/unattended.rs), spec
[scheduled clean](../specs/2026-12-22-scheduled-clean.md)) builds the preview a scheduled Clean would run, or a Clean the app starts
because the disk runs low (spec [low space](../specs/2026-12-27-low-space-clean.md)).
The app asks for it once a scheduled scan has finished ([`ScheduledCleanFlow`](../../macos/Sources/Tiny/ScheduledClean.swift)), only while
the person's own choice is on and nobody is using the app, and only in development builds (`ScheduledCleanSwitch`). [`LowSpaceFlow`](../../macos/Sources/Tiny/LowSpace.swift) asks the same way after a scan
for low space, only for `Clean for me`, which a release does not offer (`LowSpaceCleanSwitch`).

- **Core picks the items.** The call takes no candidate ID, so a wrong list from the app cannot widen it. It reads the home's scan only,
  and fails as `PreviewInvalid` when there is none.
- **Deny by default.** An item enters only when it is Safe, its category's section is Rebuilt and needs no command to come back
  (`ComesBack::Rebuild`, such as Playwright's browsers), it is not an old agent release, the scan could fingerprint it, its action is a move to the Trash, and no fact marks it private-looking or
  without an owning app. This is narrower than what a scan ticks for a person: build output and Review items stay, with one exception.
  A folder that holds anything left out stays too, by the preview's own rule.
- **`skipping` only narrows it.** It names the categories of the groups the person turned off in Smart Clean, which the scan may still have
  read for the folders around them.
- **The one Review exception** is `user-caches`, and only a folder with an `OwningApp` fact outside a vendor's
  folder (`is_owned_app_cache`): inside `Google`, that fact names Chrome whichever app made the cache. A Review rating is
  about a person reading the row first, so never widen this to another category without the maintainer's word.
- **One route for the whole run**, whatever Settings says about rebuilt items. The schedule passes `Trash`: every item moves there. A low
  disk passes `Permanent`, since the Trash frees nothing: the same items, less any that a permanent run would still move to the Trash,
  so nothing goes anywhere the person was not told of. Only the choice `Clean for me`, confirmed once, may pass it.
- `None` means nothing to take, a Kept rule on every item included. Run a preview with `clean_remove`, with every check it makes.

## A page's own scan

`clean_discover_page(page, options, …)` is the Projects or Browsers page's own scan of its categories
([`clean.rs`](../../crates/tiny-ffi/src/clean.rs), spec [independent page scans](../specs/2026-12-10-independent-page-scans.md)).

- **Its own slot, in the result and in the gate.** Each page keeps a discovery and a preview of its own (`CleanScope::Projects`,
  `CleanScope::Browsers`) beside the home's and the folder's, and holds a scan slot of its own (`ScanSlot::CleanProjects`,
  `ScanSlot::CleanBrowsers`). So a page's scan runs beside Smart Clean's and never replaces, clears or merges into its results,
  nor Smart Clean's into the page's. The home's and the folder's scans still share `ScanSlot::Clean` and wait for each other.
- **Named categories only.** `options.category` must not be empty and `root` must be unset (`InvalidInput`); a rescan replaces
  only the categories it names, as the home's does.
- **Writes are unchanged.** A run or a rule write takes the gate alone, so it waits for every scan, a page's included, and every
  scan waits for it. The same folder can sit in two slots at once; whichever page removes it first wins, and the other slot's
  preview is refused at `consume_preview` or skips the gone path at execution, never acting on another path.
- **Rules per slot.** `clean_page_protection` and `clean_page_unkeep` answer about the page's candidates; `clean_keep` finds its
  candidate's slot as before.

## The desktop's checked removal

`sift clean` shares the last step here, [`execute_checked`](#mapping-actions), and none of the session around it.
The app never calls `CleanProvider::execute`. `clean_discover` keeps each candidate's path,
fingerprint and discovery roots in the session under an opaque ID, so Swift never sends a path
back. `clean_preview_with_mode` (`clean_preview` is the same with `Trash`) excludes paths the
[saved rules](#desktop-persistent-protection) hold, drops paths another selected path covers,
excludes any that would carry an unselected candidate along (the explicit-selection
contract: any candidate inside the path, or a Review one at the same path; a Safe one another
category listed at the very same path goes with it) and fixes how each item will be removed. A preview is single-use and expires.
[`execute_checked`](../../crates/tiny-core/src/clean/checked_execute.rs) revalidates each path, and
everything it covers, just before acting, through the
[`Trash`](../../crates/tiny-core/src/clean/finder_trash.rs) seam and the other sinks below.
Cancellation, and an Automation denial of a move (a Finder route, as uninstall's), stops the run. Scan and execute refuse to start when `HOME` is not
the account's home folder (`FfiError::UntrustedHome`).

**The delete mode is frozen in the preview.** `removal_for` in
[`trash_plan.rs`](../../crates/tiny-core/src/clean/trash_plan.rs) turns the mode, the item and
what it covers into a `Removal`, per item from its evidence too (`FfiPreviewItem.permanent`), so one
category can go both ways; changing the mode means building a new preview. Merging never
widens: a cache folder that holds a path which only goes to the Trash goes to the Trash with it.

| `Removal` | Chosen when | Sink |
| --- | --- | --- |
| `MoveToTrash` | Trash mode; Your files always, unless the person asked (`DeleteAsAsked`); `huggingface`, `lmstudio-models`, `macos-installers` and `npx-packages` always (`trash_in_every_mode`: an imported model does not download again, an installer takes hours to, a package may keep its own data beside its code); an agent release backup always (`item_trash_only`); an item no app claims (`Evidence::OwningAppUnknown`, a `user-caches` folder that neither Spotlight nor `KNOWN_TOOLS` names an owner for, or the cache of a uv that is not found), or one carrying it, always: the denylist cannot know every app that keeps data there; a uv, pnpm, Bun or pip cache in Trash mode | [`NativeTrash`](../../crates/tiny-core/src/clean/native_trash.rs): `NSFileManager trashItemAtURL`, no Finder, no Put Back |
| `Delete` | Permanent mode and the item and all it covers are Rebuilt or Project build output, none of them a folder no app claims | `SafeDelete` ([`fs_safe.rs`](../../crates/tiny-core/src/clean/fs_safe.rs)): no symlinks, no other volume |
| `HardDelete` | never by the desktop: `sift clean`'s Hard delete, which the person confirmed for these paths; refused where only the Trash may take the item | `SafeDelete` |
| `DeleteAsAsked` | never by `removal_for`: only `clean_remove_for_good`, for a regular file of `may_skip_trash`'s categories with a size and a name that does not look private | `SafeDelete` |
| `RunTool(Prune)` | uv, pnpm, Bun, pip in Permanent mode, tool found | the category's tool |
| `RunTool(Request)` | simulator runtimes, both modes (no Trash route) | `simctl runtime delete` |
| `RunTool(Remove)` | every pnpm store with `CleanOptions::every_pnpm_store`, both modes: other folders link into a store, so moving it breaks them | `store prune` of the pnpm that names the store ([`pnpm_stores.rs`](../../crates/tiny-core/src/clean/providers/pnpm_stores.rs)) |
| `RunTool(Remove)` | Homebrew, Docker, simulator devices, both modes (no Trash route), tool found | `brew cleanup --prune=30`, `docker … prune --filter until=168h`, `simctl delete <udid>` |
| `EmptyTrash` | the `trash` row, both modes, only with `include_trash` | Finder |
| `DeleteAsAdministrator` | none at present: `needs_admin` categories are report-only on the desktop | [`elevated_delete`](#deletion-as-administrator) |

The ordinary permanent-delete [walker](../../crates/tiny-core/src/clean/fs_safe/remove_tree.rs)
opens each ancestor and directory relative to a pinned parent descriptor with `O_NOFOLLOW`.
It checks the opened directory's identity and device before reading its entries; child mutations
use single names with `unlinkat`, so replacing a directory with a symlink cannot redirect the
walk to its target. There is no pathname fallback. Clean's `Delete` is best effort
(`remove_recursive_one_device_each`, `Delete::delete_each`): an entry that fails (locked, denied,
replaced, on another device) stays, is recorded with its error, and its siblings are still removed;
the folders holding it then stay with `ENOTEMPTY`, which is not recorded as a second failure.
A folder its owner left read-only (`0555`, as Go's module cache does) cannot have entries
unlinked, so the walker gives the owner write and search access on the folder's open descriptor
first (what `go clean -modcache` does) and puts the mode back if the folder stays; a folder
`fchmod` refuses (a lock, a system flag) fails with its own error.
Failures at the item's ancestors or the item itself leave everything, and the walk starts only
from the device and inode discovery fingerprinted (`FileIdentity`, compared on the
descriptor-relative stat), so a root replaced after the last check is refused whole. A child gone
between its stat and its open counts as removed; one turned into a symlink or a file is refused as
changed. The CLI's Hard delete is this same walk; uninstall keeps
the fail-fast form (`remove_recursive_*`, `Delete::delete`), which stops at the first error.
This is not an atomic filesystem transaction: a real directory substituted before the initial
identity read can still be selected; an opened directory renamed elsewhere remains the same
object and can still be traversed. The final identity check and `unlinkat` are separate calls,
so a last-moment replacement entry can be unlinked, but its symlink target is never followed.
Concurrent additions leave their folder with `ENOTEMPTY`, recorded as a failure.

`gated_items` rechecks the table at run time against the providers, so a plan can never delete what
only goes to the Trash, never delete a tool's store, and never give a `needs_admin` category any
other removal. `execution_order` runs the administrator batch first, then `Delete`, prunes and
requests, `EmptyTrash`, `MoveToTrash` and last `RunTool(Remove)`, so emptying the Trash never takes
what the same run moved there, and a folder moved in the run (App Caches' `Homebrew` in Trash mode)
moves whole before `brew cleanup` could empty part of it, which would leave its moved bytes
overcounted. Results stay in plan order. Nothing is retried another way: a failed move is not deleted, a
failed deletion is not moved or escalated. A failed `EmptyTrash` (a timeout included) skips every
`MoveToTrash` after it with `SafetyCheckFailed`, because Finder may still be emptying and would take
what the run moves in. A denied Empty Trash only fails its row: Finder never started, and moves need
no Automation, so they go on. The empty script runs under
`with timeout of 540 seconds`, below the runner's 600, since AppleScript's default two minutes would
report a large Trash as failed while Finder keeps going.

`clean_execute` keeps its old report and refuses a preview that removes anything for good
(`InvalidInput`, unspent). `clean_remove_for_good` is `clean_remove` with a list of the preview's items to delete in place of
moving them to the Trash: each must be marked `can_skip_trash` ([`trash_plan::can_skip_trash`](../../crates/tiny-core/src/clean/trash_plan.rs),
deny by default), or the call is `InvalidInput` and the preview stays unspent. They run as `Removal::DeleteAsAsked`, through the same
rechecks and guarded deletion as `Delete`, and never enter the Trash. `clean_remove` runs any preview and reports `FfiRemovalOutcome` per
item. It is the only place that builds the real `OsascriptDelete`, and it panics under
`cfg!(test)`; tests call `remove_clean` with fakes.

**Freed, moved and requested are three numbers.** Bytes freed are measured, never discovery
sizes. A `Delete` counts them itself: the best-effort walker applies the
[`freed_size.rs`](../../crates/tiny-core/src/clean/freed_size.rs) rule to each regular file as it
unlinks it (its `fstatat` blocks and links, a descriptor-relative `getattrlistat` for APFS
sharing and a second one when the file's private size decides), so a hard-linked inode counts
once its last link in the item goes and a clone family once every member goes (`TreeRemoval::freed`); only a failed deletion walks what it left. Removals done
by another process (`DeleteAsAdministrator`, Finder's `EmptyTrash`, `RunTool(Prune)`,
`RunTool(Remove)`) cannot be counted from here, so right before each, among the slow checks, the
item is measured by the same rule and once more right after it
([`measure.rs`](../../crates/tiny-core/src/clean/checked_execute/measure.rs)); the item freed
`before - after` (saturating). The run's `bytes_freed` is the sum. A `RunTool(Remove)` item
that names no file (Homebrew's `<homebrew:cleanup>`, Docker's placeholders) is measured by its
provider instead (`CleanProvider::tool_freeable`): Homebrew sizes its dry run's paths again (the
scan's list while it is fresh, so neither measurement spawns `brew`),
Docker reads its kind's Reclaimable; one that cannot tell counts 0, as a ceiling. Items are measured one after
another, so a hard link or clone family split between two removed items counts with the second,
once. Bytes moved to the Trash free nothing until the Trash is emptied; bytes requested belong to a
tool that finishes in the background (simulator runtimes). Each result carries a `RemovalExtent`:
`Removed`, `PartlyRemoved` (a failed removal that freed bytes or removed an entry; its
`bytes_left` is what is still there), `NotRemoved`, `MovedToTrash` or `Requested`. A partly removed
item is still `DeleteFailed`, `Failed` or `ToolFailed`, and counts what was measured as freed.

**Every failure has one cause.** `ItemResult::failure` (FFI `cause` and `raw_error`) carries a
[`FailureCause`](../../crates/tiny-core/src/clean/failure_cause.rs) beside the raw error text, for
a skip, a failure and a partial removal (its first entry left). An `io::Error` maps by errno:
`ENOENT` already gone, `ENOSPC`/`EDQUOT` disk full, `EBUSY`/`ETXTBSY` in use, `EROFS` protected by macOS, `ENOTEMPTY`, `ELOOP`,
`ENOTDIR` and a refused replacement changed since the scan. `EPERM`/`EACCES` look at the entry and
its folder again: a system flag on either (`restricted`, `schg`, `sappnd`, `sunlnk`) is protected by
macOS, a lock the user set (`uchg`) on either is other, another owner of either needs an
administrator, anything else is no permission (Full Disk Access). A denied Empty Trash is its own
cause, `AutomationDenied`, since only the Automation setting fixes it. Skip reasons map too (`AppRunning` in use, `Changed` changed since
the scan, `/System` protected); an item the user's saved rule keeps has no failure. The raw text is
for the run report only, never the screen.

The preview's selection total is the union of the selected items: `freed_size.rs` counts a hard
link or clone family only when it lies wholly inside an item, so an inode split between two items
counts in neither. Discovery therefore keeps those `SharedBlocks` (`retain_completable` drops what
no selection could complete), and `freed_together` adds back the blocks that items share only with
each other.

A size walk ([`walk_files`](../../crates/tiny-core/src/clean/fs_safe.rs): the sizes providers
measure on disk, the Trash row, uninstall's sizes and the measures around a removal) never enters a
folder on another device than its root, since `Delete` never enters one either: a volume mounted
inside an item frees nothing. One route still crosses volumes: the project walk can find build output
on a volume mounted inside a dev root. Both the app and the CLI then refuse it.

**Figures count only what surely goes.** The preview's `bytes_to_free` leaves out prunes: neither
`uv cache prune` (uv 0.8.16: only `--ci`) nor `pnpm store prune` (pnpm 12.18.0: only `-y`) has a dry
run, so a prune has no estimate, and its cache's size is `bytes_prune_up_to`, a ceiling the client
shows as "up to" and keeps out of its button; Bun and pip, which have no dry run either, and
Docker (`DesktopTool::Remove { sure: false }`: Reclaimable counts data its filtered prune keeps)
join it, and the FFI marks all of them `prunes`. A tool removal whose size is its dry run's
estimate (`Remove { sure: true }`: Homebrew, simulator devices sized on disk) counts in
`bytes_to_free` and in `found_bytes`. Requested removals and moves are never in it either.
The scan's progress figure (`found_bytes`) counts only categories whose `desktop_action` is
`MoveToTrash` without a tool, `EmptyTrash`, or `RemoveWithTool` with a sure size
(`discover_checked_counting`); the CLI still counts
every category. Docker's figure is `docker system df`'s Reclaimable column, never Size.

**Tool commands** need `tool_commands` in the options; without it every tool row stays
`ReportOnly{NotPerPathTrash}` (`FfiDesktopAction::RemoveWithTool` with it, for `Remove` tools), so an app that does not know the option cannot preselect a found uv into a
whole-cache Trash move. The command runs through the bounded `CommandRunner::output`
([`tool_command.rs`](../../crates/tiny-core/src/clean/providers/tool_command.rs)): absolute path,
stdin closed, no shell, never elevated, killed after ten minutes. The app's runner (`ToolRunner::new`)
starts each tool in its own process group and kills the whole group, because Corepack's pnpm runs the
real `pnpm-native` as a child that a plain kill would leave pruning; the CLI's runner keeps the
terminal's group so Ctrl-C reaches the tool. A prune is measured among the
slow checks like every removal that frees space, and once more afterwards. A prune walks the
cache twice. A tool that cannot be found keeps the row report only; the app never deletes a tool's store
by hand. uv is the exception: without it `desktop_trash_paths()` is true, with or without `tool_commands`, and its default cache goes as a folder no app
claims, so no scan ticks it and it only goes to the Trash
([traps](traps.md#deletion)). `ToolLookup::app()` searches `PATH`, then the nvm `bin` folder for pnpm, then
`/opt/homebrew/bin` and `/usr/local/bin`, then per-user folders (uv in `~/.local/bin` and
`~/.cargo/bin`; pnpm in `~/Library/pnpm`, `~/.local/share/pnpm`, `~/.volta/bin`), because a
Finder-launched app has a minimal `PATH`. `pip-cache` names its `pip3` by absolute path instead
(Homebrew's, then the Command Line Tools'), never the `/usr/bin` shim. Every tool runs with `COREPACK_ENABLE_NETWORK=0` and
`COREPACK_ENABLE_DOWNLOAD_PROMPT=0` so a Corepack shim never downloads a package manager or waits
for an answer, and pnpm runs in the account's home, ignoring a pnpm version pinned there ([`runner.rs`](../../crates/tiny-core/src/runner.rs)).

**The Trash row** lists `~/.Trash` as one `Destructive` item. Its fingerprint also holds the
directory's mtime (`PathFingerprint::of_listing`), so a Trash that changed since discovery is
skipped instead of emptying files the user never saw.

**User data in cache-looking places (SF1).** `user-caches`, `npm` and `yarn` skip the entries of
[`never_cache.rs`](../../crates/tiny-core/src/clean/providers/never_cache.rs) (Spotify, Cypress,
Playwright, Playwright MCP's browser profiles, Camoufox, Buzz, llama.cpp, Kitty, Poetry virtualenvs, renv, pnpm `dlx`, `npx`, Yarn Berry), and a folder that holds
one is not offered whole (`npm` offers its other children). A category that names a place on purpose
(`puppeteer`, `playwright`, `cypress`, `huggingface`) is not a broad sweep and does not use the list. `user-caches` names the owner of a
folder a known tool fills with downloads and builds only (`KNOWN_TOOLS` in
[`user_caches.rs`](../../crates/tiny-core/src/clean/providers/user_caches.rs): Homebrew, Yarn, SwiftPM, pip, Deno, Electron, …)
without asking Spotlight, and gates it on the tool's processes. A folder that the `app-update.yml` of an installed app names
(`updaterCacheDirName`, electron-updater's downloads) is that app's too (`updater_folder` in
[`named.rs`](../../crates/tiny-core/src/uninstall/named.rs), read from the apps in `/Applications`, `~/Applications` and one folder below):
the whole name must match, never a `-updater` ending, and every app that names the folder holds it while it runs. Each `user-caches` item also carries `Evidence::Modified` with the newest
modification time of the files its size walk counted (`size_all_newest_checked`), for the Review row's age; those checks run after the list above and
`TOOL_STATE`, so a tool folder holding state is still never offered.

**Spotify's folders.** No category lists `~/Library/Caches/com.spotify.client` or
`~/Library/Application Support/Spotify/PersistentCache`: both may hold songs saved for offline listening, and nothing on
disk tells those from the cache ([`streaming_caches.rs`](../../crates/tiny-core/src/clean/providers/streaming_caches.rs),
[`never_cache.rs`](../../crates/tiny-core/src/clean/providers/never_cache.rs)).

**Browser folders (SF1).** `browser-caches` and `browser-offline-data` take their folders from
[`browsers::discover`](../../crates/tiny-core/src/browsers/discovery.rs), one item per folder per profile, tagged
`Evidence::BrowserProfile`, and gate each on its own browser. Their name lists hold cache folders only; a test pins
that no cookie, login, preference, history, extension or site-storage file lies at or under an offered path.
`Service Worker/CacheStorage` is its own category, Review and `TrashOnly`, because it can hold what a user saved
for offline reading; the app leaves it out of its ticked-ahead set. Safari's rule names the network cache itself
(`SAFARI_NETWORK_CACHES`) in `~/Library/Caches/com.apple.Safari`, where Safari 27.4 has it, and in its container, never the folder around it:
WebKit's defaults keep `ServiceWorkers`, `CacheStorage` and `HSTS` beside `NetworkCache`, and no category offers those. Without
Full Disk Access macOS answers `lstat` for that cache and refuses its contents (`EPERM`), so `refused_safari_roots` opens it; a root
it refuses is noted as refused and its cache not offered, so it does not read as empty and the other browsers stand;
`refusal_needs_access` tells it from a safety check's refusal, and Smart Clean then lists Browser Caches as needing Full Disk Access
([WebKit](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/WebsiteData/Cocoa/WebsiteDataStoreCocoa.mm)). A Chromium browser or Firefox whose profile list
`discover` cannot read (a `DiscoveryIssue`, or no `profiles.ini`) gets no folders. `user-caches` offers
`~/Library/Caches` around `claimed_folders`, the same list `browser-caches` offers: a child with no claimed folder
in it is offered whole, one with claimed folders inside is listed child by child (`unclaimed`), so a deleted
profile's folder or another app's cache in a vendor folder is still offered and no path is offered by both. The
same split leaves out what `go-cache` and `yarn` list (`tool_claimed`: `go env GOCACHE`, `yarn cache dir`, when the
tool is found), so `go-build` and `Yarn/v6` are theirs alone (D4) and the rest of `Yarn` stays here. Those
parts keep the vendor folder's gate plus their browser's process names, and the IDE Local History check applies to
each part ([`browser_caches.rs`](../../crates/tiny-core/src/clean/providers/browser_caches.rs),
[`user_caches.rs`](../../crates/tiny-core/src/clean/providers/user_caches.rs)).

`browser-profiles` ([`browser_profiles.rs`](../../crates/tiny-core/src/clean/providers/browser_profiles.rs)) takes the
same allow-list in every Chrome, Brave, Edge, Arc and Vivaldi profile `discover` reads, less `browser-caches`' own
`Code Cache` and `GPUCache`, and at each data root (`GrShaderCache`, `GraphiteDawnCache`, `Crashpad/completed`, …),
gated on the browser's process names and on its data root's `SingletonLock`, at scan and before removal.

**Toolchains (I3).** `nvm-versions` and `rustup-toolchains`
([`toolchains.rs`](../../crates/tiny-core/src/clean/providers/toolchains.rs)) keep what anything names: nvm's
`default` alias resolved as nvm does (`resolve_node`: a number prefix takes the newest installed match, an alias
follows its file under `~/.nvm/alias`, anything else it cannot resolve keeps every version), rustup's
`default_toolchain` and `[overrides]`, the `rust-version` of every `Cargo.toml`'s `[package]` or
`[workspace.package]` (`same_version`: `1.91` keeps `1.91.0-…`), and the `.nvmrc`, `.node-version` and
`rust-toolchain(.toml)` files of the
dev roots and of the home folder, found in one `PinWalk` both providers of a scan share (the checks before
removals share a walk at most `FRESH_FOR` old), and for nvm the paths MCP configs and launch agents name
(`named_by_configs`). The walk fails closed: a folder or pin file it cannot read keeps everything. Only
version-pinned rustup toolchains are candidates, never while `RUSTUP_HOME` names another rustup, and `rustup
toolchain uninstall` (`DesktopTool::Remove`) removes them; any toolchain or version `running_from` does not answer
`Nobody` for, or that a process holds a file in (the executor's own open-file check skips tool removals), stays.
The app's scan ticks `rustup-toolchains` ahead, since `rustup toolchain install <version>` brings one back, and never `nvm-versions`: a Node version
takes the npm packages installed in it along for good ([`CleanCatalog.tickedAhead`](../../macos/Sources/Tiny/CleanCatalog.swift),
[default ticks](../specs/2026-12-20-smart-clean-default-ticks.md) D2).

**Electron app caches.** `electron-app-caches`
([`electron_app_caches.rs`](../../crates/tiny-core/src/clean/providers/electron_app_caches.rs)) takes only the names in
`CHROMIUM_CACHES`, `CRASHPAD_COMPLETED` and `HTTP_CACHES` directly inside `~/Library/Application Support/<App>`, each a real folder through real folders, and
`Cache`/`CachedData` only beside one of `CHROMIUM_CACHES` (Crashpad alone proves nothing). An app is in use, at scan
and in `check_item`, when its `SingletonLock` names a live pid, another host or cannot be read
(`singleton_lock_in_use`), when `OpenFiles::holder_inside` names a holder in its folder (many Electron apps write no
`SingletonLock`), or when a process has the folder's name (`item_apps`). At scan the last
two hold the folders under the app's name (`note_held`, a helper named by its app when that runs), and a lock alone refuses them. Browser data roots, and the paths
`chat-caches`, `vscode` and `streaming-caches` list, are left to them. With `CleanOptions::web_app_profiles` it also looks in the web
profiles nested at the places [`web_profiles.rs`](../../crates/tiny-core/src/clean/providers/web_profiles.rs) names, under the same checks,
and `app-offline-data` ([`app_offline_data.rs`](../../crates/tiny-core/src/clean/providers/app_offline_data.rs)) lists the
`CacheStorage` of the same folders, Trash only. Nested profiles and offline copies are then refused when no process list can clear their app
(`known_not_running`), and left out of the scan too, so nothing is ticked that a Clean refuses. A Clean takes the caches that prove a
profile first; `ProvenProfiles` keeps that proof, for the same folder by device and inode, as long as the process runs, so neither the rest of
that Clean nor a later one refuses the profile.

**App containers.** `sandbox-caches` and `group-caches`
([`app_containers.rs`](../../crates/tiny-core/src/clean/providers/app_containers.rs)) read `~/Library/Containers` and
`~/Library/Group Containers`, where macOS asks the person about a program without Full Disk Access. They run only when the caller sets
`CleanOptions::app_containers`, even when named (`CleanProvider::allowed_by`): the app sets it while it observes the access, `sift` when
`--category` names one. A container is offered only for an installed app (one Spotlight query for both), entry by entry of its one
`Library/Caches`; a group, only for an installed vendor. `KEPT_APPS` names the apps whose cache may be the only copy or whose loss locks the
person out. An app of theirs that runs, or a file open inside, holds the entries at scan (`note_held`) and refuses them at
removal; an unreadable process list leaves them out of the scan and refuses them at removal.

**Re-check before a move (SF2).** `validate` skips an item whose owning app runs (`AppRunning`, cause
`InUse`) and one whose fingerprint differs (`Changed`, cause `ChangedSinceScan`): a file's size or
mtime, a folder's identity. A folder's contents are not compared, since caches churn between scan and
confirmation (only the Trash row also compares its listing). A `MoveToTrash`, a `Delete` or a `HardDelete` is also
skipped as `InUse` while a process holds the path or something still on disk inside it: its
executable, its working folder or an open file, read in one libproc pass that answers for two seconds
([`open_files.rs`](../../crates/tiny-core/src/clean/open_files.rs)). That answer is a floor, and a
read that fails counts as nothing held: another user's processes, a file mapped without a descriptor
and a file read and closed again (a runtime loading its modules, so build output is rarely caught)
are not seen. "Nothing holds it" never stands in for the app gate, and never proves a path unused. A
tool's removal, Empty Trash and deletion as administrator are not asked, and neither are
uninstall or the worktree move, which keep their own gates. Over FFI the skip is
`HeldByProcess` with the process's name, apart from `AppRunning`, because a shell or a background
helper is not an app the user can quit. A scan asks the same question once, when its last category is
done, and names the holder on every candidate a removal would ask about
([`in_use_by`](../../crates/tiny-ffi/src/clean/records.rs)), so a client leaves that item unticked
instead of offering it and skipping it again after the next scan. The removal still asks for itself:
the scan's answer is as old as the scan. A category that prunes with its tool in the delete mode is
marked too, since its items are moved in the Trash mode. `running_from` asks the same pass a narrower question, whether
a process runs a file at or inside a path, and has a third state: a live process
that will not name its file makes it `CannotTell`, which a caller that must not guess treats as held. `started_from`,
which only the caches of Electron apps and containers ask, answers for one such process: one whose file was deleted or replaced (an app
updated while a helper of it ran) counts as running where it was started (`macos_proc::started_from`), unless that path is relative,
goes through a link or belongs to another user's process. That place is no proof, so toolchains, agent releases and transcripts keep the strict answer. `held_by` asks
whether a process of given names holds a file at or inside a path, and is `CannotTell` while one of them would not list
its descriptors (`files_unread`) or a live process would not name itself.

**Placeholders.** A simulator runtime has no path: its item is `<simulator-runtime:UUID>` with
`Evidence::SimulatorRuntime`. Homebrew's cleanup (`<homebrew:cleanup>`) and Docker's kinds
(`<docker:images>`, `<docker:build-cache>`) are placeholders too, removed by `RunTool(Remove)`. Because every file-system check would resolve that relative name
against the working directory, `validate` skips only the file checks for it (rules, fingerprint,
volume, roots, protected paths) and still runs the app probe and `check_item`; only its tool acts
on it.

The [path validator](../../crates/tiny-core/src/clean/checked_execute.rs) checks every parent
with `symlink_metadata`, including parents above a discovery root. A provider's root is not
a trusted boundary: a tool may return the candidate itself as its root. A path containing
any symlink parent is skipped, including system aliases such as `/var`; the executor never
canonicalizes it into a different path to move.

## The space goal

[`clean/goal.rs`](../../crates/tiny-core/src/clean/goal.rs) holds the one price order and the one goal selection; callers stage the keys it returns and never sort or pick themselves.

- Price order, cheapest first: the app writes it again, build output of a sleeping project, a download, build output of an active project. Inside a class: unused longest first (unknown date last), then largest first.
- `select_for_goal` counts only bytes deleted for good in the run: sizes of items whose removal is a delete or a tool removal with a sure size. Held, kept, private-looking, report-only, administrator-only, Trash-only, not-recoverable, Trash-in-every-mode and unknown-owner items never count, and in Trash mode nothing counts (`after_trash_bytes` says what the Trash would hold).
- It takes the items that start ticked first, then unticked ones that download again (named in `beyond_default`). The sum of sizes is a promise only after the preview confirms `bytes_to_free`.
- The app reaches it through `clean_goal` ([`clean/goal.rs`](../../crates/tiny-ffi/src/clean/goal.rs)): Swift sends what the sheet's own figure for the ticks leaves of the gap, and two lists of unticked items that one click on a listed group would tick ([`SpaceGoal.swift`](../../macos/Sources/Tiny/SpaceGoal.swift)): first what a scan ticks ahead and what an app or a build makes again, then (`among`, taken only after all of the first) what the app leaves to a look of its own, such as Android's SDK. A simulator system in use is asked about alone, and only when all of that falls short. The sheet suggests the shortest start of core's list that reaches the goal. Nothing outside the two is ever picked, and two are never sent: old Node versions, since their npm packages do not come back, and the Gatekeeper history, which frees next to nothing. It also sends the delete mode and the Projects result (`None` drops all build output; Smart Clean's sheet sends an empty list, so build output counts at the highest price); its facts are matched to the home's candidates by path, since the Projects page scans into a slot of its own. The FFI fills the facts core cannot know: held by a process, kept by a rule, report-only, administrator-only, "up to" prunes. It also leaves out every candidate whose path overlaps another candidate's, so no size counts twice and no ancestor carries an unselected item along.

## Simulators

`system-simulator-caches` is `/Library/Developer/CoreSimulator/Caches`, mostly `dyld/`: Safe,
`needs_admin`, refused while Xcode, Simulator, `xcodebuild`, `xctest`, `XCTRunner`, `simctl` or
`launchd_sim` (each booted device's init) runs (`SIMULATOR_ACTIVITY`, checked again by the root
shell after the dialog, which can stay open while a simulator boots headless) and, unless `xcrun
--find simctl` exits 72 (the only proof `simctl` is absent), while any simulator is booted. A
booted or unknown answer, including a failed lookup (a broken `DEVELOPER_DIR` exits 1, a hung
`xcrun` times out), refuses every entry with a reason rather than offering any. It never gates on
`simdiskimaged`, `CoreSimulatorService` or `SimLaunchHost`: they run without Xcode, so the caches
would never be offered.

`simulator-devices` lists the devices `simctl list devices -j` reports unavailable, as Review in
Rebuilt (such a device cannot boot; Xcode makes devices again for an installed runtime). The
desktop deletes each reviewed one with `xcrun simctl delete <udid>` after checking `simctl` still
lists it unavailable (one list per run, at most 30 s old; `xcrun --find` once per provider), never `simctl delete unavailable`, which would also take unticked devices.
It offers the tool only with a Devices folder, so a Mac without one spawns no `xcrun`.

`simulator-runtimes` joins `xcrun simctl runtime list -j` (keyed by image UUID) with
`list devices -j` (keyed by `runtimeIdentifier`) on `runtimeIdentifier`, never on display names:
the runtime list names an image by its full version ("iOS 26.4.1") while devices group under the
short one ("iOS 26.4"). An image is offered only when it is Ready, deletable, the only image for
its identifier and used by no device; `check_item` repeats the join before the delete. Deletion is
asynchronous and can stick in "Deleting", so it is reported as requested.
With `CleanOptions::used_simulator_runtimes`, an image devices use is offered too, as Review with
`Evidence::SimulatorsUse`, while every one of them is shut down; the check before the delete asks
again. One listed as unused must still be unused (`recheck_idle`), and one with a recent `lastUsedAt` but
no device in the sets read is left out. Deleting it leaves those devices unavailable, with their apps' data, until Xcode downloads
the runtime again ([`simulator_runtimes.rs`](../../crates/tiny-core/src/clean/providers/simulator_runtimes.rs)).

`npx-packages` lists `<npm cache>/_npx/<hash>` only with `CleanOptions::npx_packages` or when
`sift` names it, as Review and to the Trash in every mode (`trash_in_every_mode`): a package may keep
its own data beside its code. A folder is locked while a process was started from it or holds a file
in it, or while something in it changed within the last day
([`npx_packages.rs`](../../crates/tiny-core/src/clean/providers/npx_packages.rs)).

Without `simctl` (Xcode not installed), `simulator-runtime-images` reports the runtimes from
CoreSimulator's image registry and nothing more: only System Settings > General > Storage removes
them. It reads one key path at a time with `plutil -extract`, because `plutil -convert json`
rejects the registry's `<date>` and `<data>` values. The disk images lie under
`/System/Library/AssetsV2`, which TinySift only sizes.

Cleanup never touches `/System`. `inside_system` refuses it (case-insensitively, and any `..`) in
the CLI's guard on a tool's items, `validate` and the administrator route's allowlist.

## Deletion as administrator

**The desktop no longer routes anything here.** macOS denies the deletion even as root: the
kernel logs `System Policy: rm deny(1) file-write-unlink` for
`/Library/Developer/CoreSimulator/Caches`, because the platform policy asks TCC for Full Disk
Access and `do shell script … with administrator privileges` runs through
`Security.framework/authtrampoline`, which TCC treats as the responsible process instead of
TinySift. The app's own Full Disk Access therefore never applies, and the password dialog always
ends in `Operation not permitted`. [`desktop_action`](../../crates/tiny-ffi/src/clean.rs) reports
`needs_admin` categories as `ReportOnly { NeedsAdministrator }` instead; the route and its FFI
records stay until the app drops them.

[`elevated_delete.rs`](../../crates/tiny-core/src/clean/elevated_delete.rs) documents the route;
this is why it is shaped that way. A helper would be a resident root process, which the spec rules
out, and a bundled binary run as root is unsafe because `/Applications/TinySift.app` is
user-owned. One `/usr/bin/osascript` call with a constant script shows one macOS dialog per Clean
and keeps nothing; the root shell runs only `/bin/sh`, `/usr/bin/pgrep` and `/bin/rm`.

- **The batch runs first.** After the same `prepare()` checks every item gets, one call takes all
  items that passed. Cancelling the dialog (AppleScript error -128) changes nothing: the run stops
  with `AuthenticationCancelled`, every item is `NotAttempted`, and no other sink runs (OC3).
- **The allowlist is checked twice.** Unprivileged, `check_system_cache_path` accepts only an
  absolute, UTF-8 path without NUL, outside `/System`, directly inside `CACHES_ROOT`, not a symlink,
  under real folders; one refusal refuses the whole batch before any dialog. The root shell
  receives bare names, never paths, and checks again: `cd -P` into the root and `pwd -P` equal to
  it, the name is not empty, `.`, `..` or containing `/`, and `[ -L ]` is false.
- **The root shell guards on running tools.** Exit 75 means a simulator tool is running (the name
  is on stderr) and becomes `Skipped(AppRunning)`; exit 70 means the guard or the root check could
  not run and becomes a failure. The fixed `PATH` and `env_clear` keep this process's environment
  out of the root shell. There is no timeout, because the dialog waits for the user, so the UI must
  read as waiting for authentication.
- **The outcome is what is left on disk.** After the call each path is `lstat`ed unprivileged:
  gone is `Deleted` and freed, present is `DeleteFailed`. The script's exit status is never trusted
  alone.
- **A failure never escalates.** A failed administrator deletion is not retried another way, and no
  other failure is ever retried as administrator.

The CLI never runs `sudo`: `execute` refuses a `needs_admin` category with
`needs administrator rights; the sift CLI never runs sudo`.

## The desktop's checked uninstall

[`tiny-ffi/src/uninstall.rs`](../../crates/tiny-ffi/src/uninstall.rs) is the app's uninstall,
built like Clean's Trash path: Swift names IDs and never sends a path.

1. `uninstall_list_apps` lists the installed apps under opaque app IDs (name, bundle id, path for
   display, size, last-used days, a `blocked_reason` for an app that is part of macOS
   or is named like a Homebrew cask, and `homebrew`, the cask Homebrew's own record gives it). It
   replaces the previous listing and any preview. `uninstall_list_app_names` is the names-first
   form for the Apps table: same records with size 0 and no last use, each with its architecture
   (`FfiNamedApp.kind`, `FfiAppKind`, from the executable's Mach-O header), holding the Apps scan
   slot only while it reads names and bundle ids. `uninstall_app_details(app_id)` then reads one
   app's size and last-used date (seconds since 1970) outside the gate; it never replaces the
   listing or a preview, so app ids stay valid, and a preview of an app whose details have not
   arrived measures the bundle itself.
2. `uninstall_preview(app_id, by_name, homebrew)` reads the app's identity again, builds core's `Plan` with a fresh
   inventory for the O5 twin check, freezes it with `build_checked_plan` (trusted home,
   `/Applications`, the bundle's `CFBundleExecutable`) and stores it under a single-use preview ID
   that expires after 15 minutes. It reports the bundle id it used and whether leftovers were
   searched (`leftovers_searched`; with a missing or invalid id, O1, only the app is listed and
   `leftovers_skipped_reason` says why). Items carry opaque item IDs, the ownership class (app,
   cache, data, named, report-only or uncertain with its reason) and `selectable`. A path held by a
   saved "always keep" rule, by Tiny's own storage or by an undecidable rule check shows `held_by`
   and is not selectable, like Clean. The reply also says whether the app is running now
   (`Running`, `NotRunning` or `Unknown`). A new preview replaces the old one. The O5 inventory
   is wider than the listing ([`twin_inventory`](../../crates/tiny-ffi/src/uninstall/catalog.rs)):
   the top level of `/Applications`, the bundles one level inside its folders that are not
   bundles (`Utilities`, a vendor's suite; real folders only) and the top level of
   `~/Applications`, since a copy there shares every leftover, and the apps in
   `/System/Applications`, which can claim a name (below). A symlink that resolves to the app
   being removed is that app, not a twin (`same_entry`). The CLI's `sift uninstall` still checks
   the top level of `/Applications` only.
3. `uninstall_execute(preview_id, item_ids, token, progress)` takes the exclusive rules lease
   (`Busy` or `ProtectionUnavailable` spend nothing), then refuses with `InvalidInput`, still
   without spending the preview, for an unknown item ID, an empty selection, a report-only,
   uncertain or held item, or a selection without the app bundle (the desktop never removes
   leftovers alone). Rules that differ from the preview's snapshot give `ProtectionChanged` and
   drop the preview. It then consumes the preview, repeats the O5 check with a fresh inventory
   when a leftover is selected (another installed copy of the bundle id, or an unreadable
   inventory, refuses; a bundle-only run is not rechecked), refuses with `NameClaimed` when another
   app now claims the name of a selected `named` folder, and runs
   [`execute_checked_uninstall`](../../crates/tiny-core/src/uninstall/checked.rs) through the
   `Trash` seam. Only refusals after the preview is spent (`AppRunning`, `AppCheckFailed`,
   `ExecutableUnknown`, the twin and name checks, `InconsistentPlan`) arrive as
   `FfiError::UninstallRefused` with a typed `FfiUninstallRefusal`; the client must build a new
   preview. Once moving starts the reply is a per-item report (`MovedToTrash`, `Failed` with
   `source_still_present`, `Skipped` with a reason, `NotAttempted`) plus an optional
   `FfiUninstallStop` (cancellation, Automation denial, rules changed or unreadable, the app
   started mid-run). The run-time `Kept` skip stays as defence in depth.

### An app Homebrew installed

`brew uninstall --cask` deletes an app for good, so TinySift moves the app to the Trash itself and has Homebrew only clear its record
([`cask/uninstall.rs`](../../crates/tiny-core/src/cask/uninstall.rs)). The app asks for it with `homebrew: true`; `sift` refuses
a cask by its name.

- **Which cask.** The link Homebrew leaves in the Caskroom names the app's path; a record with no link counts only when the cask is named
  like the app. Either way the app `brew` would delete (the receipt's target, in the folder `config.json` says the cask was installed to)
  must be that path. A Caskroom without its `bin/brew` is not read. The list reads files only.
- **Which casks.** The receipt (`.metadata/INSTALL_RECEIPT.json`) must list exactly one app, and besides it only tools inside that app,
  links in Homebrew's prefix and the `quit` directive, which asks the apps the cask names to quit. `pkgutil`, `delete`, `kext`,
  `launchctl`, a package or `sudo` is `NeedsPassword`; any other artifact, directive (`signal` can kill an app) or Ruby block, known or
  not, is `MoreThanTheApp`; a cask another installed one depends on (by its receipt, or when the preview asks `brew info --installed`, by
  today's definition) is `NeededByAnother`. `Unreadable` is everything that leaves in doubt
  what `brew` would remove: no receipt, no saved JSON cask file (`brew` would then use today's definition) or one that disagrees with the
  receipt, two casks that claim the app, or a `brew.env` that turns our settings off (`HOMEBREW_NO_AUTOREMOVE`, which keeps `brew` from
  removing formulae too, `HOMEBREW_NO_SUDO`). Those move nothing: the app shows the `brew uninstall --cask` command to copy, or for
  `NeededByAnother` only why. `zap` never runs.
- **Renamed casks.** `brew` follows an old name to the cask that has it now and uninstalls both. The preview asks `brew info` which cask it
  would act on; another answer, a failed one, or an old name of the cask still installed as its own is `Unreadable`.
- **The run.** The record is read again once the preview is spent, and one that differs from the review refuses the run
  (`PreviewInvalid`). After the bundle's outcome is `MovedToTrash` and `lstat` finds nothing at its path, the checks above run once more,
  `brew info` included, and then `brew uninstall --cask --force <token>`, also when the run was stopped later. Two do not: whether another
  record claims the app, and whether today's definition of an installed cask needs this one, which `brew` refuses itself. With something at the path
  (`AppPresent`) or a record that names another path now (`RecordChanged`) `brew` does not run: it would delete an app. Nor does it when a
  check gives no answer (`Unsure`), as after a `brew` that stopped halfway and took the receipt with it.
  The sheet's result line offers `Try Again`, and nothing there gives a Terminal command: run later with no checks, `--force` can delete
  another copy of the app. A record `brew` left half removed stays `Unsure`.
- **The result** is whether the cask's Caskroom folder is gone, not `brew`'s exit code. While it is there the session keeps the record,
  and `uninstall_retry_homebrew` runs `brew` again under the operation gate with the same checks; Swift passes no name.

**Folders found by name.** With `by_name`, core also lists the folders the app keeps under its own
name ([`named.rs`](../../crates/tiny-core/src/uninstall/named.rs)): a direct child of
`~/Library/Application Support`, `Caches` or `Logs` whose whole name equals the bundle's
`CFBundleDisplayName` or `CFBundleName`, letter case aside, and the folders the app's own files name (`declared_folders`:
Chromium's, JetBrains' and electron-updater's keys, one or two levels deep). No other variant is tried, and nothing is
looked up by name without a valid bundle id. Such an item is `Ownership::Named`, which only
`Consent::PerItem` (the desktop's review) may remove: `Consent::Explicit`, the CLI menu's one answer
for everything, and `-y` never do. It becomes report-only when another app in the inventory claims
the name (declared name, file name, bundle id, or executable unless that app is background-only),
when the name is on the fixed list of macOS and shared folders, when two folders differ only by case,
or under an O5 doubt. The desktop also holds it when a folder of apps could not be read
(`claims_known`), and refuses the run with `ClaimsUnknown` when that is found only then. A run with a
selected named folder that a running program uses (its executable, working folder or an open file, as
Clean asks) is refused with `FolderInUse` before the bundle moves, and the folder is skipped if a
program starts using it after that. A command-line tool that uses the same name is not visible to core. The app
asks for `by_name` only while [`NamedLeftoversSwitch`](../../macos/Sources/Tiny/UninstallState.swift)
is on, so a release build does not look.

**The app's other entries and its parts.** With `by_name`, [`family.rs`](../../crates/tiny-core/src/uninstall/family.rs) also looks for the
app's own identifier in the places the exact rule leaves out, which are its data like the rest, and for identifiers that extend it
(`<id>.Share`). One of those is report-only when another installed app has it, itself or in a helper inside it (`OtherParts`), or when the next word names an
edition; the app's when only its bundle holds a helper with it (or for `Caches/<id>.ShipIt`), which `sift` (`NameSearch::Narrow`) never concludes, since it sees only the top level of `/Applications`; and `Ownership::Named` otherwise. A launch agent under another name that runs a
program inside the bundle is report-only. A run rechecks every selected leftover against a fresh inventory (`LeftoverClaims`) and refuses with
`NameClaimed` when an app that has the identifier was installed since the preview. Each path is listed once, and an item inside another that can be
removed is not listed beside it; one that holds a kept item is kept too (`settle_nested`).

**Leftovers of apps that are gone.** [`uninstall_gone_apps`](../../crates/tiny-ffi/src/uninstall/gone.rs) lists what apps no longer on
this Mac left in `~/Library`, for the Applications sheet's Leftovers list. The scan is read-only. It holds a scan slot of its own (`ScanSlot::GoneApps`). Core
([`gone.rs`](../../crates/tiny-core/src/uninstall/gone.rs)) lists an app only when its name is a valid bundle identifier that is not
macOS's own; nothing in the app folders (the bundles inside each app included), in Spotlight, in the
hidden and tool folders Spotlight skips (five levels down), among the plug-ins of `/Library` and `~/Library` (`PLUG_IN_DIRS`), linked folders of apps or plug-ins included, running, or in a LaunchAgents or LaunchDaemons folder (a job whose program is gone does not count, unless that was on another drive or behind a link) shares its
first two labels (three below a host or runtime many share, such as `com.github` and `com.electron`), and no installed command-line tool has
a name the identifier gives its app or its vendor (`paintcli` and `com.robots.paintcli`; a link to a program that is gone is no tool), which keeps its
vendor's others off the list too;
it left a container or a saved window state, or settings and other data under one identifier; and all of it could be read and is unchanged for 14 days (`IDLE_DAYS`). One that is
unread or changed since, whether it proves an app or not, keeps its vendor's others off the list too. A folder with a plain
name in `Application Support`, `Caches` or `Logs` joins the one listed app whose identifier names the app so (`Notion` and
`notion.id`), when nothing on the Mac goes by it (no app, tool, running program, part of macOS or label of a present identifier) and no app,
running program, tool or launch job's program is inside it
([`gone/names.rs`](../../crates/tiny-core/src/uninstall/gone/names.rs)). A gone app with such a program in anything it left is not listed, and keeps its vendor's others off the list too. An app whose vendor still has something on the Mac, a gone app whose container has
something visible in its `Data` beside `Library`, `SystemData`, `tmp`, links and empty folders, or a document never saved in `Library/Autosave Information`
(`holds_documents`: a person may have made it, such as a drawing or a virtual machine; what an app keeps elsewhere below `Library`,
in a container or not, cannot be told from its settings and is still offered), and a folder of 10 MB or more in
`Application Support` that nothing explains, are told in `unsure` with the reason: they have no ID, are never frozen in the listing, and so no call
can move them. Identifiers that share their first three labels are one row (four
after the second labels in `SHARED_SECOND_LABELS`, such as `com.github` or `uk.co`), and so are those that extend a shorter one found. An app on a drive that is not connected, which the confirmation says, one outside the app folders that Spotlight has not
indexed and that is not running, or a helper more than six levels inside its app can still be listed. The call
fails, rather than list everything, when Spotlight knows no app or a folder of apps or launch jobs cannot be read. With
`with_containers`, an app Spotlight has no identifier for is read itself, and a folder only named like an app is passed over. An app on the Mac
whose identifier, or a helper's, still cannot be read is named above the list, since it may own a row; macOS's own on the system volume are not. Group containers are
left out, since apps share them. Other apps' containers are read only `with_containers`, which the app passes with Full Disk Access seen
on: without it macOS would ask, and an application Spotlight has inside another app's container without an identifier is not opened but
counts by its file name; with access its own files give the identifier. The category `app-orphans` stays as
it was for the CLI.

The list is also the preview of a move: it is stored, frozen by core, under a single-use listing ID that expires like an uninstall
preview, and nothing in it starts ticked. `uninstall_move_leftovers(listing_id, app_ids, token, progress)` refuses with `InvalidInput`,
spending nothing, for an unknown, held or empty selection and for a list only for looking (`movable` false: containers were not read, a
place could not be listed, or an app on the Mac could not be identified); a changed rule set drops the listing (`ProtectionChanged`). Under
the gate and the rules lease it then spends the listing and scans again. A new scan that cannot tell enough refuses the whole run
(`ClaimsUnknown`, `Io` or `Operation`), and Stop during it is `Cancelled`. Before each item the scan is repeated if it ended longer ago than
`RESCAN_AFTER`, since Finder can hold one item for minutes. An app the latest scan does not list with the same items, sizes and last change, or one of whose items a program has open, keeps everything; one that comes back halfway, or whose plain folder something new goes by, keeps the rest
([`execute_checked_leftovers`](../../crates/tiny-core/src/uninstall/checked/leftovers.rs)); every item then passes the uninstall's own
rule, identity, folder and volume checks right before Finder moves it to the Trash. There is no permanent route. The reply is the
uninstall's per-item report.

List, preview and execute share the session gate with Clean and Storage: the list holds the
Apps scan slot, so it runs beside another feature's scan, and preview and execute are writes,
refused while anything else holds the gate. Process reads and
signals ([`processes.rs`](../../crates/tiny-ffi/src/processes.rs)) stay outside it. Preview and execute also take the `UntrustedHome` check and the saved-rules store;
the list reads neither. Lock order is the gate, the
rules lease, then the short uninstall-state lock, which is never held across a probe, Trash call
or callback. Tests inject the inventory (`AppCatalog`), probe and Trash, so none reads
`/Applications`, calls `defaults`/`mdls` or Finder.

## Put Back

Clean remembers what each run moved to the Trash and puts it back, one item or several
([`put_back.rs`](../../crates/tiny-core/src/clean/put_back.rs), [`clean/put_back.rs`](../../crates/tiny-ffi/src/clean/put_back.rs),
[spec](../specs/2026-12-25-smart-clean-put-back.md)). Swift names a run and its items by ID, never a path.

| Call | Gate | What it does |
| --- | --- | --- |
| `clean_keep_put_back(on)` | none | Whether Smart Clean's own runs are also kept on disk. Off until the app asks, so a release with the switch off writes nothing. |
| `clean_put_back_runs()` | none | Read-only. Smart Clean's runs of the last 30 days with something that may still be in the Trash, newest first: this session's and the kept ones. |
| `clean_put_back_run(run_id)` | none | Read-only. The run's items, each looked for in the Trash again: `InTrash`, `PutBack`, `Gone`, `Replaced` (something else has its name, or a file changed there), or `Unreadable` when macOS refuses to say. `None` for a run neither this session nor the file knows. |
| `clean_put_back(run_id, item_ids)` | takes it | Puts those items back. One outcome per item, and the run as it is after. |

- `FfiRemovalReport.put_back_run` names the run; it is `None` when nothing moved with a known place in the Trash. What was deleted, pruned or
  emptied is never in a run. The session holds its last 250 runs in memory, the past ones it
  listed and a folder's and the Projects sheet's too; the last two are never listed as past cleans nor kept on disk.
- The file ([`store.rs`](../../crates/tiny-core/src/clean/put_back/store.rs)) is `~/Library/Application Support/Tiny/put-back.json`, owner-only,
  written once a run ends: paths, sizes, the volume's UUID, inode, kind, length, dates and app names, never contents. An item ends after 30
  days, once it is back, once its Trash folder is there, on its own volume, without it, or once a later run has its place there; the file drops it at the next
  launch, clean or Put Back. It holds 200 runs, 10,000 items (with what they carried) and 16 MiB at most: the oldest runs go first, and a
  run too large on its own is not written. One whose volume or creation date is another one now, whose original is outside the home and
  `/Library/Logs/DiagnosticReports`, or that is not right in one of the account's own Trash folders (the home's, a volume's, iCloud Drive's)
  is not listed. A file moved to the Trash again by someone else (another date added) counts as
  gone. A damaged file, or one of a newer version, shows no past runs and takes no writes; a run that could not be written (a full disk too)
  goes back in its own session only, and nothing says so. `clean_keep_put_back(false)` empties the file: the app calls it when the
  Develop menu turns the switch off, never at launch, since another TinySift may be keeping the file.
- The restore is [`undo_moves`](../../crates/tiny-core/src/clean/undo.rs), shared with Large Files and Duplicates: the item must still be
  the one that was moved (fingerprint), its folder must exist and not be a symlink, and `renamex_np(RENAME_EXCL)` replaces nothing. The apps
  the provider names (`item_apps`) must be closed, and so must a program only the category knows how to look for
  (`blocks_put_back`: Gradle, pnpm, headless Chrome, the app of a container or of an app data folder, a browser by its lock), asked for
  the item and for all it carried; no answer keeps the item in the Trash. A category whose programs run or write inside the item itself
  (toolchains, agent releases and transcripts, npx, build output in projects) asks nothing: such a program would have to make the folder again first, and Put Back
  replaces nothing. A new category whose `check_item` looks for a program that keeps state beside the item implements it too.
- A Trash or folder macOS refuses to read is `NoPermission`, never `NotInTrash` or `FolderMissing`.
- The app shows it only with the `smartCleanPutBack` switch on ([`SmartCleanPutBack.swift`](../../macos/Sources/Tiny/SmartCleanPutBack.swift)).

## Large Files

[`tiny-ffi/src/large_files.rs`](../../crates/tiny-ffi/src/large_files.rs) is the app's Large Files page,
built on [`tiny-core/src/clean/large_files/`](../../crates/tiny-core/src/clean/large_files/mod.rs). It follows Clean's
consent contract and adds no second removal path: Swift names file, preview and move IDs, never a path to act on, and
every move goes through `Trash` (the app passes `NativeTrash`). Nothing here deletes for good.

| Call | Gate | What it does |
| --- | --- | --- |
| `large_files_scan(token, progress)` | takes it | Read-only. Replaces the earlier scan and any preview. Returns `FfiLargeFile` records (`id`, `path`, `name`, `group`, `reason`, `frees_bytes`, `frees_is_exact`, `matched_app_path`, and for group 5 `kind`, `app_name`, `app_bundle_id`, `app_running`, `preview_path`, `shared_bytes`, `last_changed`, and for group 1 `keeper_path`, `keeper_bytes`, `keep_rule`, `duration_ms`, `keeper_duration_ms`, `width`, `height`, `audio_tracks`, and for an archive copy `extracted_path`, `extracted_entries`; every row carries `lens` and `follows_size_filter`, and groups 3 and 4 `downloaded_from`) and `unreadable_folders`. Groups 3 and 4 list from 100 MB. |
| `large_files_scan_with(options, token, progress)` | takes it | The same scan with `FfiLargeFilesScanOptions`: `root` as `large_files_scan_in` (`None` is the whole home) `wider` and `media_libraries` (both default off, see "Wider rules"; the app always sets `wider`), `device_backups` (default off, see "iPhone and iPad backups") and `groups_3_4_min_bytes` (default 100 MB), the size filter for groups 3 and 4 only (`Limits::with_size_filter`). A minimum under the 100 MB floor, or a `root` outside the home, is `InvalidInput` before anything is scanned. The app scans once at the floor and filters its own list, so a change of filter keeps the picks: it hides a row whose `follows_size_filter` is set (every group 3 and 4 row, by `frees_bytes`, and a group 5 file that frees nothing the home walk handed over, by `shared_bytes`) under its choice. |
| `large_files_size_filters()` | none | `floor_bytes` (100 MB), `choices_bytes` (100 MB, 500 MB, 1 GB) and `default_bytes` (100 MB), so the app types none of them. |
| `large_files_scan_in(root, token, progress)` | takes it | `large_files_scan` for one folder of the home ([`large_files.rs`](../../crates/tiny-ffi/src/large_files.rs)): the whole scan runs, so a copy is still a copy wherever its pair lives, then only the files inside `root` are listed and a later move reaches only them. `root` must resolve to an existing folder inside the home (`folder_in_home`), else `InvalidInput` before anything is scanned. The list goes to the folder slot: it replaces only the previous folder scan and its preview, and the home's list, preview and Undo stay as they were. |
| `large_files_discard_folder()` | none | Forgets the folder slot's list, preview and Undo (the app's way back to the whole home). |
| `large_files_preview(file_ids)` | none | Builds the preview of the slot the IDs belong to (the home's scan or the folder's, each with one preview, one move's Undo, and IDs from one counter) from IDs of its current scan. Unknown IDs and an empty list are refused; a file a saved "always keep" rule holds is returned in `held_ids` and left out. Unreadable rules fail it (`ProtectionUnavailable`). Replaces any earlier preview. |
| `large_files_move(preview_id, token, progress)` | takes it | Spends the preview, then moves. Returns one result per item (`FfiItemOutcome`, `FfiFailureCause`, `bytes_moved`, `trashed_path`) and a `move_id`. |
| `large_files_undo(move_id)` | takes it | Puts the move's files back. One outcome per file. |

**Preview and session.** A preview expires after `PREVIEW_TTL` (15 minutes, on two clocks), is spent before the first
move (a replay is `PreviewInvalid`, "already used"), is stale once a rescan replaces the list, and is dropped
(`ProtectionChanged`) when the saved rules differ from those it was authorised against. The lease on the saved rules is
taken before the preview is spent, so a busy or unreadable store fails without spending it. Only the preview's IDs
move; a move that is `Busy` leaves the preview usable. Lock order: session gate, saved-rules lease, then a short state
lock that never spans a Trash call or callback.

**Checks before each file** ([`move_run.rs`](../../crates/tiny-core/src/clean/large_files/move_run.rs)), in Clean's
order and with its pieces: cancellation, the rules unchanged, `/System`, the saved rules for the path, the path still
the file the scan saw (`PathFingerprint`: a file's size and mtime), what must stay for it still there (a copy's
original or an archive's unpacked copy; else `KeeperChanged`), not a symlink, on the home volume, inside a folder the
scan listed through real folders, and not a protected path; then the rules again and cancellation. A refusal is a skip
with its RM2 cause (`failure_cause.rs`) and the run goes on; cancellation, a denied Automation or a changed rule set
stops it and the rest are `NotAttempted`. A file a process holds is skipped as `InUse`
([`open_files.rs`](../../crates/tiny-core/src/clean/open_files.rs)), and a device backup is asked about again, of a
fresh reading, after it was measured; a running-app check is not done (an installer has no
owning app).

**What a move reports.** A move frees nothing by itself (FG3). `bytes_moved` is the file's private allocated bytes
measured right before the move (`private_allocated_bytes`: blocks shared with an APFS clone do not count, and a
hard-linked inode counts only when all its links lie inside the measured path, otherwise 0), i.e. what emptying the Trash frees; `bytes_moved_is_upper_bound` is set when the volume could not vouch
for every block. `frees_is_exact` on a record has the same meaning.

**Undo** ([`undo.rs`](../../crates/tiny-core/src/clean/undo.rs)) uses the Trash location the move
reported (`Trash::move_to_trash_reporting`; `NativeTrash` returns Foundation's resulting URL) and the file's
fingerprint from the move. Per item it refuses, and says why, when the location is not in a `.Trash`/`.Trashes`, the
item is gone from the Trash, something else is there now, the original folder is gone, or the original path is taken.
It renames with `renamex_np(RENAME_EXCL)`, so a file created between the check and the move is never replaced. Items
that went back return to the scan's list (same IDs); items that did not stay in the move and can be tried again. A
later move replaces what Undo takes. Emptying the Trash (the app asks Finder through the Trash row) ends Undo.

**Scan, step 1: Installers** ([`installers.rs`](../../crates/tiny-core/src/clean/large_files/installers.rs)). Direct
children of `~/Downloads`, `~/Desktop` and `~/Documents` ending in `.dmg`, `.pkg`, `.iso` or `.xip` (regular files, not symlinks) whose
private bytes are at least `INSTALLER_MIN_BYTES` (100 MB). A file is listed only when an app bundle directly inside
`/Applications` or `~/Applications` has the same normalised name
([`name_match.rs`](../../crates/tiny-core/src/clean/large_files/name_match.rs): lower case, separators ignored, version,
architecture and "installer" tokens cut after the first word). The reason is `<App> is installed in Applications`, or
`A newer <App> is installed in Applications` only when both versions parse and the installed
`CFBundleShortVersionString` (read with `plutil`) is higher. Anything else is not this group's. A file that frees
0 bytes is not offered. Tests inject the roots, the threshold and the version table (`InstallerRoots`,
`scan_installers_above`, `AppVersions`), so they never read the real home.

**Scan, step 2: May be your only copy and Other large files**
([`discovery.rs`](../../crates/tiny-core/src/clean/large_files/discovery.rs)). One read-only walk of the home
(`scan_home`): folder listings and file metadata only, nothing hashed, cancellable, progress every 2000 entries. A file
is looked at only when its allocated blocks reach the smaller threshold; then its private bytes must be above 0 and reach
the group's threshold, and a file whose private bytes are 0 (a full clone, or a hard link with another link elsewhere) goes to group 5
instead, see step 3. **Sizes (LV-L5):** nothing under `SCAN_FLOOR_BYTES` (100 MB) is listed by any group; groups 1 and
2 list from it, groups 3 and 4 from `Limits::only_copy_min_bytes` / `other_min_bytes`, 100 MB by default
(`DEFAULT_SIZE_FILTER_BYTES`) and the size filter's choice through `large_files_scan_with` (`SIZE_FILTER_BYTES`). A file of
a kind group 3 holds (LV-L6, [`row_words.rs`](../../crates/tiny-core/src/clean/large_files/row_words.rs)) is `OnlyCopy`
("only_copy") whatever its age. The kind alone puts it there and nothing is compared with another file, so the app titles the group
"May be your only copy" ([`LargeFilesModel.swift`](../../macos/Sources/Tiny/LargeFilesModel.swift)) and never says that it is. The kinds: a video (`mp4 mov mkv m4v avi webm`), audio (`wav aif aiff flac mp3 m4a aac`), a disk
image no installed app matched (`dmg iso img sparseimage toast`; step 1 claims the matched ones), an archive not
unpacked beside it (`zip tar gz tgz bz2 xz zst 7z rar xip`; step 2b takes the unpacked ones), a database dump
(`sql dump`) and an AI model (`gguf safetensors onnx pt pth ckpt`, or a `.bin` inside a hidden folder whose folder or
the folder above it is named `models` or `model`, such as whisper.cpp's `~/.local/share/whisper-cpp/models/ggml-*.bin`;
in the user's own folders a `.bin` is never a model, since a glTF buffer sits under `models` too; `MODEL_EXTENSIONS`,
`is_model_file`); reason `<Kind> · changed N days ago`. Any other file whose modification date is 90 days old is
`OtherLarge` ("other_large"), reason `<kind> · not changed for N days`; Spotlight's last-used date (`mdls`, asked only
for a file that already passed every other test) wins when newer, and then the reason says `not used for N days`. The
kind comes from the extension (`Installer package`, `Virtual disk`, ... or `<EXT> file`). **Downloaded from:** a listed
group 3 or 4 file whose `com.apple.metadata:kMDItemWhereFroms` attribute (a binary plist array, read with `getxattr`,
never following a symlink, [`where_from.rs`](../../crates/tiny-core/src/clean/large_files/where_from.rs)) names an
http(s) or ftp URL says so: `Disk image from github.com · changed 3 days ago`; only the host leaves core
(`downloaded_from`), since a URL can carry a token. **Smart Clean beats groups 3 and 4 (LV-L5 (3)):** a group 3 or 4
file directly in `~/Downloads` whose age (the newer of its change date and Spotlight's last-used date; a group 3 file
asks Spotlight only once its change date alone passes) exceeds `Limits::old_downloads_days` (Smart Clean's `idle_days`,
30 by default, the value the app scans with) is left out, because Smart Clean's Old Downloads (`downloads_old.rs`) lists
every visible regular file there neither changed nor opened for that long. Groups 1 and 2 keep such a file: a copy, an
installer or an unpacked archive is the more specific reason; a kind is not. A file an installer row claimed is left out.
**Lens:** every row carries `LargeFile::lens` ([`lens.rs`](../../crates/tiny-core/src/clean/large_files/lens.rs),
`video installer archive virtual_machine audio other`), decided from the extension or a group 5 item's owner, never from
the group. **Hidden folders (LV-L5, amended 2026-12-11):** the walk enters a hidden folder only to find AI models
(`HomeWalker::models_in_hidden`, which Duplicates leaves off): inside one, a file that is not a model is passed by its name
before its metadata is read, no app-owned group 5 item is reported, and a folder that cannot be listed is not added to
`unreadable_folders` (a root-owned folder left by `sudo` is no warning the user can act on). A hidden model that frees
nothing still becomes a group 5 row, as any file does. The names in `HIDDEN_FOLDERS_SKIPPED` are never entered at any depth
(`.Trash`, `.git`, `.colima`, hidden build output, editors' extension trees, virtual environments, language version
managers and package managers' and toolchains' folders), nor are the home folders in `SMART_CLEAN_HIDDEN_FOLDERS`, which
Smart Clean lists: the model stores (`~/.cache/huggingface/hub`, `~/.lmstudio/models`, `~/.ollama/models`,
[`ai_models.rs`](../../crates/tiny-core/src/clean/providers/ai_models.rs)), uv's, Puppeteer's, Codex runtimes' and NuGet's
caches, and the agents' releases, sessions, logs and worktrees. Both lists match names without letter case, as APFS does.
Nothing checks the second list against `providers/`: a new category over a hidden home folder adds its folder there, or
Large Files lists that folder's models as well. Never listed (NL1), and never entered:
symlinks (nothing outside the home is reached), hidden file names, `~/Library`, `~/Music/Music`, `~/Movies/TV`, app bundles and package libraries by extension
(`app photoslibrary musiclibrary tvlibrary fcpbundle imovielibrary ...`) and any folder with an extension that macOS
treats as a package (`NSURLIsPackageKey`, [`package_dir.rs`](../../crates/tiny-core/src/clean/large_files/package_dir.rs);
a bundle-bit package without an extension is still walked), a folder on another volume than the home (`st_dev`), VM and
disk bundles (`utm vmwarevm pvm sparsebundle`: one group 5 item when their marker is inside, see step 3), a folder that
holds a `.vbox` file (a VirtualBox machine, one group 5 item), Smart Clean's build-output folder names
(`node_modules target build DerivedData Pods ...`), a folder with a `.git` entry (the home itself is exempt, so a
dotfiles repo does not hide everything), and an iCloud placeholder (`SF_DATALESS`). The walk is added to the move's
scanned roots, so a group 3 or 4 file moves and undoes through the same checks. Tests inject the limits, "now", the
Spotlight table and the claimed set (`Limits`, `HomeWalk`, `LastUsed`).

**Wider rules** (spec [2026-12-25](../specs/2026-12-25-large-files-wider-scan.md), `FfiLargeFilesScanOptions::wider`,
`HomeWalk::repos`). Off, everything above holds. On, the walk differs in five ways, for Large Files only (Duplicates
shares the walk and never sets `HomeWalker::wide`):

- **Git projects are searched** ([`repos.rs`](../../crates/tiny-core/src/clean/large_files/repos.rs)). After the walk one
  `git ls-files` per project asks which large files its index holds, halving the group while any is tracked, so no answer
  is matched by name (git may spell a name with other case or Unicode form than the disk). The call has the options every
  inspected repository gets (`run_git`) and is not made when the config could fetch (`fetch_refusal`), when git answers for another folder than the project (a broken
  `.git`, a `core.worktree`), or when commits exist but the index is gone. A project inside
  another is asked for both, since `git init` in a tracked folder leaves its files in the outer index;
  a home that is a git project itself counts here, though its loose files are listed as in any home. A name outside ASCII is compared composed and in
  lower case. A tracked file is
  in no group, as a copy either; any other reads `<Kind> in project <name> · git has no copy`, a claim about the index
  only, not about old commits. A project git cannot answer for lists nothing and is returned in `unchecked_projects`.
  Linked worktrees come from the project's `.git/worktrees`; each must be a real folder of the home on its volume, reached
  through no symlink and outside the folders the walk or Smart Clean keeps apart, and is searched once.
- **Build output needs evidence** ([`build_folders.rs`](../../crates/tiny-core/src/clean/large_files/build_folders.rs)): a
  project file beside the folder or a tool's marker inside it. Only `node_modules` and `__pycache__` go by name.
- **No age rule.** Group 4 lists a file of any age, reason `<kind> · changed N days ago`; `last_changed` is set for every
  row and the app filters by it. Old Downloads still keeps its own files.
- **A document package is one row** ([`packages.rs`](../../crates/tiny-core/src/clean/large_files/packages.rs)): a known extension
  (`DOCUMENT_KINDS`: `logicx band key pages numbers ...`) with no code bundle marker and no `.git`. Any other package macOS
  names is a group 5 item outside git projects, since it may be a library its app is using; inside one it is not listed. A package that cannot be read whole goes to
  `unreadable_folders`; one with an iCloud placeholder or another volume inside is not listed. A folder's fingerprint does not change
  with a file deep inside, so `PlannedMove::package` keeps a `PackageStamp` (entries, lengths, newest change) that is read
  again right before the move; any difference is a skip (`Changed`).
- **Media libraries are group 5 items** (`media_library` in
  [`owned.rs`](../../crates/tiny-core/src/clean/large_files/owned.rs)): Photos, Music, TV, Final Cut Pro and iMovie. The first three only
  with `media_libraries`, which the app sets when it has Full Disk Access (`asks_before_reading`): without it macOS asks the person before
  a scan reads one, so the walk neither lists nor enters it. Music's is `~/Music/Music`, or iTunes' `~/Music/iTunes`. Media outside a
  library is an ordinary file.
- **Git is asked again at the move** (`MoveContext::repos`): `git add` leaves a file's fingerprint as it was, so a file any project around it
  tracks by now is a skip (`Changed`), and so is one git cannot answer for (`SafetyCheckFailed`). Scan and move ask for the same projects
  (`projects_asked`): none for a file whose only project is the home itself, and installers are asked for at the scan too (`drop_tracked`). Without Apple's command line tools git is never
  started, since `/usr/bin/git` would offer to install them: every project then counts as unchecked.

The walk reads folders on four threads (`WALK_THREADS`) for both features; files are handed over on one thread, in an
order that does not depend on the threads.

**Scan, step 2b: Copies, the original stays**
([`copies.rs`](../../crates/tiny-core/src/clean/large_files/copies.rs),
[`video_facts.rs`](../../crates/tiny-core/src/clean/large_files/video_facts.rs)). `Group::Copies` ("copies") is
decided inside `scan_home`, after the walk: the walk keeps every video (`mp4 mov mkv m4v avi webm`) whose allocated
blocks reach `Limits::copy_min_bytes` (100 MB), and `find_pairs` groups them by stem and parent's parent folder (one
folder, or sibling folders such as `Raw/x.mp4` and `Backup/x.mp4`) and file size. Headers are read only for a group of two or more:
`matroska` for `.mkv`, `mp4` for `.mp4 .mov .m4v`, header only, never decoding. An MKV first passes
[`mkv_guard.rs`](../../crates/tiny-core/src/clean/large_files/mkv_guard.rs): a declared size past its parent or the file,
nesting deeper than 16 or a SeekHead chain longer than 8 makes it unreadable, since the crate allocates a declared size
before checking it (an allocation failure aborts; `catch_unwind` only covers panics). `mp4` already bounds every box by
its parent and the file. The facts are length, picture size of the
first video track and audio-track count; a file the parser cannot read, that panics (caught) or that lacks one fact
(an MKV without a Duration, an MP4 without `moov`) is never in a pair. The facts only describe a pair, they never prove
one: `same_content` reads both files whole and compares every byte, and a file that cannot be read, changed since the walk
or met a cancel is no copy. So a recording saved in two containers (OBS's `.mkv` and its remuxed `.mp4`) is not offered,
since its bytes differ. The file that stays: `.mp4`, else `.mov`, else the first path; `KeepRule` names which. The other file is the row (`copy: Some(CopyOf)`): it leaves groups 3 and 4, needs
100 MB of private bytes (a clone that frees nothing stays in group 5), and `reason` is words only
(`Same content as <file name>`); the app builds its sentence from the `FfiLargeFile` fields
`keeper_path`, `keeper_bytes`, `keep_rule`, `duration_ms`, `keeper_duration_ms`, `width`, `height`, `audio_tracks`. The
file that stays remains in whatever group it was in. Both halves need 100 MB, so a small proxy is not an original. Safety:
`PlannedMove::must_remain` makes the move skip (`Changed`) when the file that stays is gone or changed since the scan, and
`large_files_preview` refuses a request that holds a copy together with its keeper (`InvalidInput`).

**Scan, step 2c: Copies, an archive unpacked beside it**
([`archive_beside.rs`](../../crates/tiny-core/src/clean/large_files/archive_beside.rs)). The walk keeps every `.zip` whose
allocated blocks reach `copy_min_bytes`; after the walk its central directory is read (names, sizes, kinds; nothing is
decompressed; Zip64 sizes and offsets are read; more than 50 000 entries or a directory over 32 MB is not checked). The
unpacked copy is where Archive Utility puts it: beside the archive when every entry shares one top-level item, else in a
folder named after the archive. It is a copy only when every listed file is there, a regular file of the same size and not an
iCloud placeholder, every folder is a folder and every link a link; `__MACOSX/` and `.DS_Store` entries are left out, and a
name that is absolute, holds `..`, a backslash or invalid UTF-8 makes the archive unchecked. The row is `Group::Copies`
with `extracted: Some(Extracted)`, reason `Its contents sit unpacked beside it in <name>`, and needs 100 MB of private
bytes; it leaves group 3, and so does every unpacked file the archive lists, from groups 3 and 4 (the archive holds a
copy of each, so none is the only copy, and the archive's row explains them); a file in that folder the archive does
not list stays where it was. Tarballs stay group 3 archives (listing them means decompressing them whole). Safety: the
preview's `must_remain` is the largest unpacked file with its fingerprint, and `must_stay_unpacked` is the unpacked
item, checked again with `extracted_beside` right before the move, so the move skips (`Changed`) once any listed file
is gone or a different size, whichever route took it; `large_files_preview` refuses the archive together with any file
inside its unpacked copy (`InvalidInput`). Which rows belong to that copy is told by device and inode, in the scan and in
the preview: the archive may spell a name in another letter case or Unicode form than the disk, or reach it through a link
at any depth. The preview also refuses a document package that holds one of the unpacked files.

**Scan, step 3: Remove these elsewhere**
([`elsewhere.rs`](../../crates/tiny-core/src/clean/large_files/elsewhere.rs)). `Group::Elsewhere` ("elsewhere") is
listed and never movable: `Group::movable()` is false and `large_files_preview` refuses its IDs (`InvalidInput`), alone
or among others, before anything is spent. It holds two kinds of row. (1) Items of a known app library (`LIBRARIES`, a
table of id, app name, bundle ID, process name, home-relative folder, bundle extension, kind): UTM's
`~/Library/Containers/com.utmapp.UTM/Data/Documents/*.utm` and Cap's
`~/Library/Application Support/so.cap.desktop/recordings/*.cap`, one row per bundle, any size. The name is the VM's
`Information › Name` from the XML `config.plist` (the bundle name when it is binary or lacks it) plus
`· UTM virtual machine`, or `Cap recording · 30 Oct, 5:10 PM` from the date in the bundle name (else `pretty_name` in
`recording-meta.json`, else the bundle name). It frees its private bytes (FG-L1); `last_changed` is the newest file date
inside; the preview is UTM's `screenshot.png` or Cap's `screenshots/display.jpg` (else another image there); the owning
app is the `.app` of that name in the Applications folders, and `app_running` is the app probe (`pgrep -x`) at scan time
(an unknown answer is false; task 11's move asks again). (1b) Items an app owns
([`owned.rs`](../../crates/tiny-core/src/clean/large_files/owned.rs), LV-L5, LV-L6), each one row with the owner named
(`app_name`, `app_bundle_id`, `matched_app_path` when its `.app` is in an Applications folder or ships with macOS),
`kind`, `lens` and a reason `<where to act>, not here · <checked fact>`; one that frees less than
`Limits::owned_min_bytes` (the 100 MB floor) is left out. The walk lists, without entering: a `.pvm` holding `config.pvs`
(Parallels Desktop), a `.vmwarevm` holding a `.vmx` (VMware Fusion), a `.utm` holding `config.plist` outside UTM's
library (UTM), a folder holding a `.vbox` file (VirtualBox), and a `.sparsebundle` holding `Info.plist` and `bands/`
(Disk Utility, kind `Disk image`). A bundle with one of these extensions but no marker is neither entered nor listed.
`KNOWN_LOCATIONS` are the places the walk skips, each opened only to measure an item and name its owner:
`~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw` or `Docker.qcow2` (Docker Desktop);
`~/.colima/_lima/<instance>` and `_lima/_disks/<name>` holding `diffdisk`, `basedisk` or `datadisk` (Colima); each
folder of `~/Library/Application Support/MobileSync/Backup` (Finder, named by `Info.plist`'s `Device Name` when the plist
is XML; with `device_backups` a finished one is a row of its own instead, see "iPhone and iPad backups"); and every visible, local (not `SF_DATALESS`) file of `Limits::cloud_min_bytes` (`CLOUD_MIN_BYTES`, 500 MB, not
moved by the size filter) under `~/Library/CloudStorage/<App>-<account>` (Dropbox, Google Drive, OneDrive, Box by the folder's first word,
else that word), skipping git work trees; and each `*.bundle` holding `rootfs.img` in
`~/Library/Application Support/Claude/vm_bundles` (Claude Desktop's VM, read on the owner's Mac on 2026-11-29: 11 GB),
which TinySift never removes and `agent-releases` never offers. The other paths follow each app's documented layout and
were not read on a real Mac; tests use fixtures. A location that exists but cannot be listed (device backups without Full Disk Access) is added to
`unreadable_folders`. Items on another volume are not listed. (2) FN1: every large file whose private bytes are 0. The
installer scan hands over installer-type files of 100 MB or more in Downloads, Desktop and Documents whatever their name,
the home walk any file of the groups 3 and 4 minimum or more, both before the age and name tests; a path found twice counts once,
as the installer scan's. The walk's rows carry `follows_size_filter` (`FreesNothing::follows_size_filter`), so the app's size
filter hides them under its choice as it hides groups 3 and 4: a scan at the 100 MB floor then shows no more of them under
a raised filter than a scan at that size. The installer scan's keep group 2's 100 MB. The reason comes
from `sharing_of`: if the file is an APFS clone and a file with the same clone ID sits inside a known library, it reads
`Frees nothing: UTM's Windows VM holds the same data` (and `app_name` is that app; reasons carry no formatted numbers, the app writes the size from `shared_bytes` in its own locale); if the clone's partner is
elsewhere, `Frees nothing: another copy on this Mac uses the same space`; if it is not a full clone,
`Frees nothing: its space is shared with other files`. `shared_bytes` is its allocated size and `frees_bytes` is 0. Rows
sort by what they free, or share. Tests use fixture libraries, `clonefile` pairs and an injected probe
(`ElsewhereRoots`, `AppProbe`).

**iPhone and iPad backups** ([`device_backups.rs`](../../crates/tiny-core/src/clean/large_files/device_backups.rs),
`FfiLargeFilesScanOptions::device_backups`). Off, every backup is a group 5 row, as above. On, a backup that passes every
test here is a row of `Group::DeviceBackups` ("device_backups"), which can move; any other stays in group 5. A backup may be
the only copy of what a device held, so the rules are deny by default:

- **One row is one whole backup:** a direct child folder of `MobileSync/Backup`, reached through real folders, of at least
  `Limits::owned_min_bytes`. No file inside a backup is ever listed, also when the scan's `root` lies inside one. A dated
  folder Finder keeps beside the current backup (`<id>-<date>-<time>`) is a backup of its own.
- **It is finished.** `Manifest.db` (or `Manifest.mbdb`, before iOS 10) is a regular file, and `Status.plist`, where there is
  one, says `SnapshotState` `finished`; a `Status.plist` that cannot be read counts as unfinished.
- **It names itself.** `Info.plist` gives the device's name and `Last Backup Date`, since the confirmation must say which
  backup goes. `backup_device` (from `Product Type`) and `backup_encrypted` (`Manifest.plist`'s `IsEncrypted`) are left out
  when the backup does not say.
- **It moves as a document package does:** its `PackageStamp` is taken before anything in it is read, and read again before
  and after the move measures it, so a backup Finder wrote to since the scan is skipped as `ChangedSinceScan`. One a process
  holds open is skipped as `InUse`, and so is every backup while `AppleMobileBackup` runs (`BACKUP_TOOL`), since a restore
  writes nothing and may hold no file at the moment of the check. That name was not checked on a real Mac. The one route is the Trash, and Undo puts it back.

The app asks for them while `DeviceBackupsSwitch` is on ([`LargeFilesBackups.swift`](../../macos/Sources/Tiny/LargeFilesBackups.swift)),
which no release does yet. It lists them first, never ticks one, offers no Select all, and leaves them out of every figure of
space to win (`countsInTotal`: the card, the board's tile, Scan this Mac). The confirmation lists each by device, date and
time, says which is encrypted or the newest,
and asks to check iCloud or the device first. The file names and keys follow published descriptions of the format and were
not read on a real Mac; tests use invented backups.

## Duplicates

[`tiny-ffi/src/duplicates.rs`](../../crates/tiny-ffi/src/duplicates.rs) is the app's Duplicates page, built on
[`tiny-core/src/clean/duplicates/`](../../crates/tiny-core/src/clean/duplicates/mod.rs). It follows Large Files' consent
contract and moves through the same [`move_run`](../../crates/tiny-core/src/clean/large_files/move_run.rs): Swift names
group, member, preview and move IDs, never a path to act on. Nothing here deletes for good.

| Call | Gate | What it does |
| --- | --- | --- |
| `duplicates_scan(token, progress)` | Duplicates scan slot | Read-only. Files of 1 MB and up (`MIN_FILE_BYTES`), or of 100 KB and up for photos and documents (`MIN_PHOTO_OR_DOCUMENT_BYTES`), in the home with identical bytes, in groups (`FfiDuplicateGroup`: `id`, `bytes`, `kind`, `members`, the suggested `keeper_id` and `keep_reason`, `frees_bytes` for every copy but that keeper), plus `shared_group_count`, `unreadable_folders`, `unread_files`, `files_checked`, `bytes_read`. Progress names three stages: `list` (files checked), `compare` (candidates), `read` (bytes read of bytes to read). Replaces the home's list, preview and Undo. |
| `duplicates_scan_in(root, token, progress)` | Duplicates scan slot | The same for one folder inside the home (`folder_in_home`, else `InvalidInput`); kept in the folder slot, so the home's list, preview and Undo stay. |
| `duplicates_scan_with(root, options, token, progress)` | Duplicates scan slot | Either of the two above with `FfiDuplicatesOptions`; all are off by default. `identical_folders` adds [folder groups](#identical-folders) and a fourth stage, `folders` (sets of candidate folders). `icloud_drive` looks in [iCloud Drive](#icloud-drive) too; a scan of one folder ignores it. The app does not call it yet. |
| `duplicates_discard_folder()` | none | Forgets the folder slot. |
| `duplicates_evaluate(selections)` | none | What a pick frees, per group and in all, with each member's figure and lock for the chosen keeper. Reads nothing from disk. The app calls it on a keeper change, and on a tick only for that group and only when its figure can differ from the sum of each copy's own (a clone family, a link outside the group, a locked copy); the local sum shows until it answers ([`DuplicatesState`](../../macos/Sources/Tiny/DuplicatesState.swift)). |
| `duplicates_preview(selections)` | none | One `FfiDuplicatesSelection` per group (`group_id`, `keeper_id`, `member_ids`). Refuses an empty pick, unknown IDs, the keeper among the copies, a group twice and a locked copy; a copy a saved rule holds goes to `held_ids`. Returns the copies, each group's keeper (`suggested` or the user's pick) and the figure. |
| `duplicates_move(preview_id, token, progress)` | takes it | Spends the preview, then moves every link of each copy with `must_remain` set to its group's keeper. One result per link. |
| `duplicates_undo(move_id)` | takes it | Puts the move's links back; a copy whose links are all back is listed again. Undo lasts until the next scan. |

**Matching** ([`matcher.rs`](../../crates/tiny-core/src/clean/duplicates/matcher.rs)). Large Files' home walk
(`walk_home_files`, shared, with every NL1 skip) plus `.tinyignore`; then size buckets; links of one inode are one member;
a BLAKE3 hash of the first and last 16 KB; a full BLAKE3 hash of what still matches. Reads run on a 4-thread pool of their
own, open with `O_NOFOLLOW` and check the inode and length again; a file that fails is left out and named in
`unread_files`, never matched by a guess. No hash is kept for the next scan: a write through a
memory map can leave every time stamp as it was, and a stale hash would call two different files identical. Cancellation is read per entry and per 1 MB chunk; a cancelled scan keeps the
previous list.

**Figures** ([`figures.rs`](../../crates/tiny-core/src/clean/duplicates/figures.rs)). A copy counts its private bytes. A
full APFS clone of the keeper, and a copy whose hard link or clone lies outside the group, free nothing and are locked
(`FfiDuplicateLock`). Clones of one another, with the keeper outside their family, free one copy's blocks only when every
member of the family goes. A group that frees nothing with its suggested keeper is not listed; it is counted in
`shared_group_count`.

**Keeper** ([`keeper.rs`](../../crates/tiny-core/src/clean/duplicates/keeper.rs), K1). First rule that separates the
keeper from the next copy: outside `~/Downloads`, `~/Desktop` and a folder named like a copy (`Old`, or holding `copy` or
`backup`); the original name over one that marks a copy of it (`report (1).pdf`, `report copy.pdf`), when both are in the group and the original is not in a worse place;
the oldest creation date; a copy in iCloud Drive; the shortest path; path order. `keep_reason` names the rule that decided. When that
keeper frees nothing because other copies' blocks are also held outside the scan, the first of those copies is suggested
instead (`shares_space_outside`), but never one in Downloads, on the Desktop or in a backup folder in place of one that is not.

**Before each link moves**, Large Files' checks run, and the keeper must still be the file the scan saw with its bytes on
this Mac (an iCloud eviction does not change its fingerprint, so `SF_DATALESS` is read apart). Otherwise the copy is
skipped as `KeeperChanged` (cause `ChangedSinceScan`), so a keeper that moved, changed or vanished keeps every copy of its
group.

### Identical folders

[`folders.rs`](../../crates/tiny-core/src/clean/duplicates/folders.rs) runs only when the scan is asked for it. Two folders match
when they hold the same names at the same places, at any depth, and every file has the same bytes. Candidates come from the
files the scan already hashed; a folder with a listed file that has no copy is out. Each candidate is then listed whole
([`folder_listing.rs`](../../crates/tiny-core/src/clean/folder_listing.rs)) and its files under the size floor are read.

- **Never offered:** a folder holding anything the walk passes over (a symlink, a hidden item, a package, build output, a virtual
  machine, another volume, an iCloud placeholder, a file with a resource fork, which its bytes do not show, an unreadable item, a file
  `.tinyignore` names), the home's own folders
  (`~/Documents`, `~/Pictures` and the like), the folder the scan started at, and a folder of one file, which stays a file
  group. `.DS_Store` alone is allowed and not compared, since Finder writes it in any folder it shows.
  A folder whose listed file is only a hard link of the other folder's, with no third copy, has no match either.
- **Keeper.** Rule K1, with the folder's own name judged too: `Work backup` loses to `Work`.
- **One group per file.** Folders with more matched files are compared first, and no folder lies in two groups. A file group
  wholly inside folder groups is dropped. One with a copy elsewhere keeps that copy and the file in the suggested keeper folder,
  which is locked (`InFolderGroup`): it goes only with its folder. When the only copy elsewhere is in a better place than
  those folders, the group is dropped as well. What is dropped, copies inside one folder included, shows after the next scan.
- **Records.** A folder group is an `FfiDuplicateGroup` with `kind` `folder` and `files_in_each`, and is evaluated, previewed, moved and
  undone by the same calls. Its figure counts hard links and clone families over the whole folder
  ([`freed_size.rs`](../../crates/tiny-core/src/clean/freed_size.rs)); a copy Finder made on APFS is all clones, frees nothing and
  is not listed.
- **Before a folder moves**, the file checks run, then, after its size is measured, both it and the keeper folder are listed
  again, the one that goes last (`FolderCopy` in [`move_run.rs`](../../crates/tiny-core/src/clean/large_files/move_run.rs)). One new, missing, replaced or edited
  entry in it skips it as `Changed`, in the keeper as `KeeperChanged`. A saved "always keep" rule on anything inside holds the
  folder. A picked file whose keeper lies in a folder that goes too, or went earlier, stands on the same file in the folder that
  stays, and the preview names that one. Undo puts back a folder as it is in the Trash, even if something in it was removed there.

### iCloud Drive

With `icloud_drive` the scan also walks `~/Library/Mobile Documents/com~apple~CloudDocs`, never the other apps' folders beside it. The
same rules hold there, for a scan of one folder inside it too: its own `Desktop` and `Downloads` are low places for a keeper, and
its top folders of the home's names are never offered whole. The home's `.tinyignore` applies there; one inside iCloud Drive is not read. A copy there, or in the
home's Desktop or Documents when iCloud Drive holds a way to that folder, is marked `in_icloud_drive`: moving it takes it off the
user's other devices too, so with all else equal it is the one kept (`in_icloud_drive`). macOS may later take a kept copy off this Mac
and leave it in iCloud only. A folder or file reached by two paths counts once.

**Nothing is downloaded.** The walk skips what iCloud took off this Mac (`SF_DATALESS`), and every thread of a Duplicates scan, of the
home too, and the move hold macOS's policy that makes reading such a file fail
([`no_download.rs`](../../crates/tiny-core/src/clean/no_download.rs)), for one evicted between the walk and the read. A copy evicted
since the scan is skipped as `Changed`: moving it would free nothing. When macOS refuses the policy for the walk, or that folder is a
symlink, iCloud Drive is not opened and is listed in `unreadable_folders`.

### Other drives

`duplicates_drives()` lists the drives a scan may look at and `drive_folders` names the picked ones, or folders on them
([`drives.rs`](../../crates/tiny-core/src/clean/duplicates/drives.rs)). The home is always looked at too.

- **Never listed:** a network share, a read-only volume, one macOS keeps out of Finder, a mount outside `/Volumes`, a disk image, a
  Time Machine drive, a drive with macOS on it, and the volume the home is on. A drive `diskutil` says nothing about is left out as well.
- **Shown, never moved.** A copy there is locked (`OnAnotherDrive`), because Finder may delete at once on a drive with no Trash. Its
  record names the `drive`, and `may_be_backup` says that a folder above it is named like a backup. So every figure is about the
  home's drive alone. A group is listed even when its only other copy is on a drive and the figure is 0.
- **Keeper.** A copy on the home's drive is suggested before any on another one (`on_this_mac`). The user may keep the drive's
  instead and move the home's; if the drive is unplugged by then, the move is skipped as `KeeperChanged`.
- **Folders** are matched on the home's drive only. A drive that is gone, or whose place another disk took, is not read and is
  listed in `unreadable_folders`.

## Browsers

[`tiny-ffi/src/browsers.rs`](../../crates/tiny-ffi/src/browsers.rs) is the read side of the app's Browsers page, built on
[`tiny-core/src/browsers.rs`](../../crates/tiny-core/src/browsers.rs). `browsers_scan(token, progress)` takes the Browsers
scan slot and returns `FfiBrowsersReport`: a `generation` and each installed browser (`kind`, `name`, `bundle_id`,
`running` from Clean's `pgrep` check, `None` when it cannot answer) with its profiles (`id`, `name`, `user_name`,
`avatar`, `highlight_color`), each profile's `space`, privacy counts (`FfiProfilePrivacy`) and extensions. A refused or
broken file never fails the call: it is an `FfiBrowserIssue` on the browser, the profile's privacy or its extensions,
and `PermissionDenied` is the app's cue for its Full Disk Access guide. An extension's `icon_path`
([`manifest.rs`](../../crates/tiny-core/src/browsers/extensions/manifest.rs)) is its manifest's largest `icons` entry of at
most 128 px, as an absolute path inside the version folder it was read from: a path that leaves the folder (`..`), a
symlink, or a missing or unreadable file gives the next smaller size, then `None`, and the app draws the puzzle-piece symbol.

`browsers_discover()` answers before any scan: the browsers [discovery](../../crates/tiny-core/src/browsers/discovery.rs)
finds under the same home, as `FfiDiscoveredBrowser` (`kind`, `name`, `bundle_id`), in the order a scan lists them. It
reads `Local State` and `profiles.ini` only, never a profile's database, ends no Undo, stores nothing and holds no slot
of the gate, so the page can draw the browsers it will scan while a scan or a write runs.

**On-device AI model.** `FfiBrowser.ai_model_bytes` is the size of Chrome's `OptGuideOnDeviceModel` folders, in its data root and
its profiles ([`ai_model.rs`](../../crates/tiny-core/src/browsers/ai_model.rs)); 0 for every other browser. No category offers
them: Chrome downloads a deleted model again, and [removes it itself](https://support.google.com/chrome/answer/16961953) once
On-device AI is off. The sheet shows the size with a button to that setting and counts it in no figure
([`BrowserGroupModel.aiModelBytes`](../../macos/Sources/Tiny/BrowsersModel.swift)).

**Space (B12).** `FfiProfileSpace` holds the bytes of the profile's folders that `browser-caches` and
`browser-offline-data` offer, listed by the same
[`profile_space_folders`](../../crates/tiny-core/src/clean/providers/browser_caches.rs) the two providers use and sized
with Clean's `dir_size_checked`: `cache_bytes`, `code_cache_bytes`, `other_bytes` (`Storage`, `GPUCache`) and
`offline_bytes` (`Service Worker/CacheStorage`). No category offers, and Space does not count, `Service Worker/ScriptCache`
or `Service Worker/Database`: removing a worker's scripts while its registration stays can drop the site's push
subscription (B33). It is measured for a running browser too, whose folders Clean
leaves out at discovery, so the page can show what an open browser holds. A Clean takes only Clean's items, whose
`FfiEvidence::BrowserProfile` carries the same `kind` and `profile_id`. On the development table page a running browser's
ticked Space counts this measure in the button's figure until it quits (`BrowsersCleanPlan.waiting`): its Clean first asks
to quit the browser through the app's Quit, scans again, and only then asks for the Clean, whose confirmation shows the items'
own figure ([`BrowsersState.requestClean`](../../macos/Sources/Tiny/BrowsersState.swift)).

**Privacy consent.** The cookie keys and history rows a privacy write would delete never cross to Swift. Each scan keeps
every profile's full `ProfilePrivacy` in the session under its `generation`, replacing the previous scan; a cancelled
scan keeps the old one. `browsers_clean_privacy(generation, kind, profile_id)` consents to exactly that profile's
stored `cookies_to_remove` and `history_to_remove` (`BrowsersState::consented`); core then takes only what a fresh scan
of the same folder still lists, and reports the rest as skipped (`now_kept`, `not_found`). A replaced generation, a
profile already cleaned under it, or a scan from before [the folders to leave alone](#folders-to-leave-alone) changed is `PreviewInvalid`. A refusal before anything changed (the browser runs, a file
changed, the backup or the Undo store failed) leaves the consent usable, so the user can quit the browser and press
Clean again without a new scan.

**Write ([`remove_privacy`](../../crates/tiny-core/src/browsers/privacy/write.rs)).** Holds the write gate, so it never
overlaps a Browsers scan. Refuses Safari (B18, B20) and a running browser: Clean's `pgrep -x` names
(`BrowserKind::app_names`; case counts, so Firefox's include its process name `firefox`), or any live process whose
outermost `.app` has a bundle id the browser owns, which catches helpers and, for Firefox, Developer Edition and Nightly,
which share its profiles ([`running.rs`](../../crates/tiny-core/src/browsers/privacy/running.rs)); an unknown answer refuses too. Every file it
may touch (each database with its `-journal`, `-wal`, `-shm`, and Chromium's `Visited Links`) is copied into a backup
folder that moves to the Trash through `NativeTrash` and is checked there before one transaction edits the databases.
Chromium loses the listed `cookies` rows, the `urls` rows with their `visits`, and their `icon_mapping`, `top_sites`
and `omni_box_shortcuts` rows (only when no kept row has the URL); `Visited Links` moves to the Trash and Chrome rebuilds
it. Firefox loses `moz_cookies` rows (per container) and `moz_places` rows with their `moz_historyvisits`, never a row a
bookmark or keyword points at (`foreign_count > 0`). Refusals map to `FfiError::BrowserPrivacyRefused` with an
`FfiBrowserPrivacyRefusal` (`Running` is the app's cue for the quit line). An edit that fails before its commit
(opening, locking or `BEGIN EXCLUSIVE` fails, e.g. a browser that started holds the database past the busy timeout)
committed nothing: the unfinished Undo record is dropped (the backup stays in the Trash), the write is refused as
`Running` when the browser now runs, else `Changed`, and the consent stays usable. Only a failed commit, which may have
changed a file, is `BrowserPrivacyFailed`, carrying an `undo_id` when a file did change, and spends the consent.

**Schema check.** No browser's schema version is read (not Chromium's or Firefox's `meta` table, not
`PRAGMA user_version`). What is checked is table and column names, found through `PRAGMA table_info`: the scan
([`stores.rs`](../../crates/tiny-core/src/browsers/privacy/stores.rs)) needs the tables and columns it reads, and a
missing one, or a value of another type, makes that profile's privacy report-only (`supported` false with an
`UnknownSchema` issue); the write ([`schema.rs`](../../crates/tiny-core/src/browsers/privacy/schema.rs)) checks the
columns its deletes key on, on copies before the backup and again inside the transaction, and refuses as `Unsupported`.
A browser update that keeps those names but changes what they mean is not detected.

**Undo (B10, B25, [`undo.rs`](../../crates/tiny-core/src/browsers/privacy/undo.rs)).**
`browsers_undo_privacy(kind, profile_id, undo_id)` holds the write gate, refuses a running browser, and puts the
recorded files back byte for byte from the backup in the Trash, which stays there. Every copy is written beside its
file and checked before the first one is renamed into place, so a full disk stops it with nothing changed; an Undo that
stopped partway can be run again, since a file that already hashes as its original counts as put back. It applies only to the profile's
latest clean, only until its next scan (every `browsers_scan` runs `scan_profile_recorded`, which raises the profile's
generation first, so a later Undo is `Expired`), and only while every file is still exactly what the clean left
(`ChangedSinceClean` otherwise). The app must not rescan while it offers Undo. The store is one owner-only file,
`~/Library/Application Support/Tiny/browser-privacy/undo.json`, with an exclusive `flock` for each write, Undo and scan
raise ([`undo_store.rs`](../../crates/tiny-core/src/browsers/privacy/undo_store.rs)); a store that cannot record a scan
makes that profile's privacy an `Unreadable` issue rather than leave an old Undo valid over a newer scan.

**Not cleaned.** Privacy leaves these in place, so a removed site can still show there: Chromium `keyword_search_terms`,
`segments` and `visit_source` in `History`, history annotations, and favicons no mapping points at any longer;
Firefox `moz_origins`, `favicons.sqlite` and `moz_annos`. Safari history is never edited (it syncs through iCloud),
and Safari cookies are not scanned in this build. Edits stay on this Mac: a browser's sync account keeps its copy.

## Docker objects

[`docker.rs`](../../crates/tiny-core/src/docker.rs) lists each image, container, volume and the
build cache of the engine on this Mac and removes the picked ones. It is separate from the `docker`
and `docker-volumes` categories, which prune whole kinds. The app reaches it through
[`docker_scan` and `docker_remove`](../../crates/tiny-ffi/src/docker.rs), which the app's Docker page called
before the board cut-over; the board's Docker tile reads `docker_scan`, in development and canary builds only
([desktop guide](../user/desktop.md#sheets)).
A removal takes the scan's generation, once, within `PREVIEW_TTL`, under the write gate.

- Only a `unix://` engine is read. A scan keeps the daemon's id, and a removal refuses the whole
  run when the same context or socket no longer leads to it.
- The scan is the consent: an id it did not list, a running container, or an image or volume whose
  containers are not all selected refuses the run before any command.
- Order: containers, images, volumes, build caches. An image or volume stays when one of its
  containers was not removed.
- Right before removal an image's tags and a volume's creation time and labels must match the scan,
  and no container may have been made from a tagged image, or the row ends `Changed`.
- No `rm` is forced and `container rm` keeps anonymous volumes. The build cache goes through
  `builder prune --filter until=168h` only, and a builder's own through the same `buildx prune`.
- An image is old when it has a tag, no container is made from it, and `LastTagTime` (its last pull, build or tag on this Mac,
  not the publisher's `Created`) is 30 days back or more. Docker's older image store does not note a pull, so there only an
  image that came from no registry is dated. `docker run` does not move that time, so an old image is only suggested, never ticked ([`is_old_and_unused`](../../crates/tiny-core/src/docker/inventory.rs)).
- A `docker-container` builder keeps its cache in the volume `buildx_buildkit_<node>_state`, which Docker counts as a volume.
  [`builders.rs`](../../crates/tiny-core/src/docker/builders.rs) reads which builders exist from buildx's own folder
  (`buildx ls` would connect to every builder, remote ones too). A running builder whose nodes are all on this engine is listed
  with `buildx du`, starts ticked like the engine's own old cache, and is pruned with `buildx prune --filter until=168h` after its
  saved nodes are read again. A stopped builder's volume is named as cache and waits for its container; the volume of a builder
  that is gone is offered, unticked. When the folder is missing or any file in it cannot be read, or the volume has a label or another
  container, it stays an ordinary volume. The engine's own cache is left alone when a saved builder has, or may have, the context's name,
  because buildx would prune that builder instead.
- Picks a run did not reach are ticked again after the next scan only for the same daemon and the same objects
  ([`carriedRows`](../../macos/Sources/Tiny/DockerState.swift)).
- While the engine is off, the sheet shows the size of its disk file and of every other runtime's on this Mac
  ([`runtime_disks`](../../crates/tiny-core/src/docker.rs)); none of them is started.
- Build cache is counted without the records it shares with images
  ([`read_sizes`](../../crates/tiny-core/src/docker/inventory.rs)): Docker counts those bytes in both, and removing
  an image would then read as freed while the cache still holds its layers. The two `system df` reads run one after
  the other, because Engine 20.10 refuses a second while one runs.

## Desktop persistent protection

Always keep is a policy owned by Rust; only the desktop app edits it. A
[rule](../../crates/tiny-core/src/clean/protection.rs) is one absolute path plus a scope: `File`
covers exactly that path, `Directory` also everything inside it. A candidate is held when it
equals the rule path, lies inside a `Directory` rule, or is a strict ancestor of the rule path,
because moving it would carry the kept path along, found by discovery or not. Components are
compared one by one, never as string prefixes. A scan spells a path as its provider found it
and a person picks one as the system shows it, so one item can arrive under two spellings that
differ by a symlink in the folders above it (`/var/folders/…` and `/private/var/folders/…`).
Each path is therefore compared twice, as spelled and at its real location (the folder
holding it with every symlink resolved, then its own name), and a rule holds a candidate when
any spelling of one relates to any spelling of the other. The last name is never followed: a
link to a kept item is its own entry, and moving the link moves nothing kept. A candidate
whose folder is there but cannot be resolved counts as held; a rule whose folder is gone or
cannot be resolved keeps its spelling alone. Renames are not tracked, so a rule for a path
that is missing today applies again if that path returns. Equivalent spellings on a volume
that folds case or Unicode are decided from the real directory entries; anything that cannot
be decided (unreadable parent, several entries for one inode) counts as held, not as free. Tiny's own store, lock and staging paths are
internal rules, so cleanup never moves them or an ancestor that holds them. A tool item that
names no file (Homebrew's cleanup) is held at run time when a rule touches a path its tool
deletes or deletes inside ([`tool_touches`](../../crates/tiny-core/src/clean/providers/homebrew.rs):
the download cache and logs folders, and every old version the dry run lists): the run skips as
`Kept` and `brew` never starts. When the dry run fails, those paths cannot be told and the run
skips as `KeepUncertain`. The preview still lists it.

Swift never writes rules: it names a discovered candidate ID to keep, or a rule ID to
remove, with the revision it last read
([`clean_keep` and `clean_unkeep`](../../crates/tiny-ffi/src/clean/protection.rs)). The one
path Swift sends is a file or folder the user picked to keep outside a scan
(`clean_keep_path`, same file): it can only add a rule, never select or move anything. Rust
saves the rule where the item really is (the folders above it resolved, its own name as the
volume spells it, and the short spelling of the data volume, `/Users/…` for
`/System/Volumes/Data/Users/…`), takes the scope from the item's own metadata and refuses, as
`InvalidInput` with words the app shows after naming the path itself, a path that is not
absolute and normalized, is missing, is a symlink or a special file, is already kept under
any spelling, or is the home folder or a folder holding it under either spelling of the data
volume, since that rule would hold every candidate. Paths outside the home folder are
allowed. The matcher does not map the data volume's long spelling, which no scan produces. The
[CLI executor](../../crates/tiny-core/src/clean/execute.rs) takes the same exclusive lease before
acting, reports every item the rules do not allow as kept, and refuses the whole run when they
cannot be read.

### The store

The [store](../../crates/tiny-core/src/clean/protection_store.rs) is
`~/Library/Application Support/Tiny/clean-protection/`, an owner-only directory holding
`rules.json` (versioned JSON: `version`, a `revision` that rises by one per commit, a
`next_id` so rule ids are never reused, and the rules) and an `initialized` marker. The
advisory lock is `clean-protection.lock` beside it, deliberately outside the directory that a
first save replaces. A held lock never blocks: after eight short attempts it is `Busy`.

- **Absent is first use.** A read of a missing store returns revision 0 and creates nothing.
- **Anything else fails closed.** A store directory without its marker or rules, malformed or
  unsupported JSON, invalid rules, a symlink or a file that is not owner-only is an error, never
  empty rules. Do not recover by writing an empty store.
- **Snapshots compare revision and content**, so an outside edit that keeps the revision is
  still a change.
- **The first save is staged.** Rules and marker are assembled in
  `clean-protection.staging`, synced and renamed into place; a failure before the rename
  commits nothing. Later saves replace `rules.json` through a synced temporary file and an
  atomic rename. After the rename the outcome may be uncertain (`CommitUncertain`): reload,
  never repeat the write.
- **Removing the last rule** writes a valid empty store; it does not delete the directory.

### Where it is enforced

1. [`clean_preview`](../../crates/tiny-ffi/src/clean.rs) reads the rules under the shared lock
   and removes held selections as typed exclusions before the PC-C3 check and before overlaps
   are merged, so a held parent leaves its independently selected children in place. A store
   that cannot be read fails the preview (`ProtectionUnavailable`). The preview remembers the
   snapshot it was authorized against; a rule write drops the stored preview.
2. [`clean_execute`](../../crates/tiny-ffi/src/clean.rs) takes the exclusive lease first, then
   consumes the preview only if the stored snapshot equals the one it was authorized against
   (else `ProtectionChanged` and the preview is dropped). A busy or unreadable store fails
   without spending the preview.
3. [`execute_checked`](../../crates/tiny-core/src/clean/checked_execute.rs) repeats the check
   before every move: cancellation, the snapshot still unchanged, `validate` (rules first, then
   provider eligibility, running-app probe, provider guards and the path checks), the snapshot
   unchanged again, the rules again, cancellation, then the Trash call. A changed or unreadable
   store stops the run and the rest is not attempted; a held path is skipped as `Kept`,
   `HoldsKept` or `KeepUncertain`. Only the planned path is evaluated: a rule inside it makes
   it `HoldsKept`, so what a merged item covers needs no second check.

Every desktop cleanup run holds the lease: `ExecContext.policy` is required, and the lock stays
until the report is built, so a rule write, a reload or another session's run meets `Busy`
meanwhile. Lock order is the session gate, the store lock, then the clean-state lock. A new
desktop path that moves files must go through a checked executor with a lease, or it bypasses
the rules. There are three: `execute_checked`, `execute_checked_leftovers` (above), and
[`execute_checked_uninstall`](../../crates/tiny-core/src/uninstall/checked.rs) for an app and its
leftovers. The last takes a plan frozen at discovery (fingerprint, ownership and expected
container per item) plus a set of item indexes, never a path. Report-only and uncertain items
refuse the whole run; the app must not be running: no process with its `CFBundleExecutable` name and none whose
executable lies inside the bundle, a helper of another name included, as the Installed list's Running pill counts
(`CheckedPlan::app_running`; unknown means refuse); the bundle moves first, so a bundle that does not move leaves every leftover untouched.
Leftovers-only runs are allowed. The bundle too must be on the home volume (Finder may delete
permanently on a volume without a Trash). The plan must be built at discovery, because its
fingerprints are taken there; build it only from a core-built `Plan`, never from client input.
Every plan item keeps its index, so an unreadable leftover is skipped, not dropped. The per-item
order matches Clean's, and it shares the policy, protection and ancestor-walk helpers of
`checked_execute`, so a change to those applies to both.

### Session memory and Swift

The [session](../../crates/tiny-ffi/src/clean/protection.rs) remembers that it has seen a
committed store, across rescans and failed reads or writes. A store that later vanishes blocks
reads, previews, writes and execution until valid settings return. A session that never saw
the store cannot tell first use from the external removal of the whole directory, even when
the lock remains: execution can create the lock before the first rule is saved. This is not
tamper resistance, so never promise that deleting local settings keeps protection.

Native clients must apply the returned protection state only to the discovery it describes;
a failed rule read must never become an empty successful rule list. The
[FFI response](../../crates/tiny-ffi/src/clean/protection.rs) carries the revision and guards.

## Test seams

Tests never depend on what is installed or running on the machine, except the two in
[`open_files.rs`](../../crates/tiny-core/src/clean/open_files.rs) that read the real process list for
a holder they start themselves:

- [`process.rs`](../../crates/tiny-core/src/clean/process.rs) — `AppProbe`,
  implemented by `MockChecker` and `FailingProbe`.
- [`runner.rs`](../../crates/tiny-core/src/runner.rs) — `CommandRunner`, with `MockRunner` for
  providers that shell out to `docker`, `git`, `tmutil`, `mdfind` and similar.
- `cli_discovery_of`, `execute_with_providers`, `discover_checked` and `execute_checked`
  (with a fake `Trash`, `Delete` and `ElevatedDelete`) take those seams; so do `discover_clean`,
  `execute_clean` and `remove_clean` in `tiny-ffi`. `clean_remove` itself panics under
  `cfg!(test)`, so no test can reach the real dialog. Native clients must inject fake cleanup engines in their UI tests.
- [`open_files.rs`](../../crates/tiny-core/src/clean/open_files.rs) — `OpenFiles`, implemented by
  `HeldPaths` (a fixed list) and `NoOpenFiles`. In `tiny-ffi`, `remove_clean`, `execute_clean` and
  `move_large_files` run as if nothing were held; their `*_holding` twins take the list.

[`clean_smoke.rs`](../../crates/tiny/tests/clean_smoke.rs) runs only `--dry-run` and validation
failures, so it passes on any machine without touching data.
