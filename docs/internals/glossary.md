# Glossary

> For maintainers. Using the CLI? See [user guides](../user/).

Canonical engine, CLI and FFI vocabulary. Native presentation rules live in [DESIGN.md](../../DESIGN.md) and [desktop.md](../user/desktop.md).

## Product

- **TinySift** — The product and desktop app name in UI copy, docs and the landing page; the
  local build is `TinySift Dev.app`. Not: tiny, Tiny, Tinysift, Tiny Sift.
- **`sift`** — The command-line tool as users type it, always in code formatting. The executable is
  `tinysift`; `sift` is the same file under a second name, and `tinysift` is the name to use where
  another `sift` is installed. Docs teach `sift`. Not: `tiny`, the name before 2026-11-21. The
  `tiny-core` and `tiny-ffi` crates, the `crates/tiny` folder, the bundle ID
  `com.mxrsv.tiny.dev`, `TINY_*` variables and the saved-data folders `~/.tiny-cli` and
  `~/Library/Application Support/Tiny` keep the old name; renaming them would orphan saved
  data. Not: TinySift as a command.

## Clean

- **Category** — One kind of removable data with a stable kebab-case id (`node-modules`,
  `trash`) accepted by `--category`. The user-facing unit of choice. Not: provider, type.
- **Project** (`Project`, `FfiProject`) — The build output a scan found, grouped by the git work tree
  (or manifest folder) that made it, with its last activity and whether it sleeps. A view over
  `node-modules`, `rust-targets`, `build-folders` and `python-caches` candidates, not a category.
  A linked git worktree is never a project: the Projects page lists it as a row under its project.
- **Worktree** (Projects page) — An agent's linked git worktree, a whole folder with code, shown under its project and ticked only by its
  own box unless locked (uncommitted, unpushed, used in the last 7 days, an app running from inside it, managed, ...). Moved to the Trash by
  `Move Worktrees`, never by `Clean` ([`ProjectsState`](../../macos/Sources/Tiny/ProjectsState.swift)). Not: a project, a category.
- **Clean History** — The Projects sheet's last 20 runs, each moved worktree with its branch and commit
  ([`history.rs`](../../crates/tiny-core/src/worktrees/history.rs)). Not: Last scan, a run report.
- **Sleeping** — A project with no manifest edit, commit or uncommitted change for 90 days
  (`PROJECT_SLEEP_DAYS`), with git's answer in hand. Not: idle (the `idle_days` setting).
- **Provider** — The `CleanProvider` behind one category: id, label, risk, discovery, execution
  and desktop eligibility. One file may define several (`xcode.rs` has three). Not: category,
  plugin.
- **Family** — The CLI picker's top level: "Dev caches", "User storage", "System leftovers"
  (`Family::label`), assigned only by `category_family()`. Reaches Swift as
  `FfiCleanCategory.family`, unused by the Clean screen so far. Not: group, trust section.
- **Risk level** — `Safe`, `Review` or `Destructive`. Decides which categories run without
  `--include-*`; only `Safe` is preselected, in the CLI picker and in the app. Not: severity.
- **Item** (`CleanItem`) — One path a provider proposes to remove, with size, risk and evidence.
  Crosses to Swift as a candidate (`FfiCleanCandidate`) with an opaque ID. Its size is the bytes
  cleanup would free (see **Freed size**), not `du`. Not: entry, file (an item is often a
  directory).
- **Freed size** — What deleting an item returns to the volume: allocated blocks, a hard link or
  APFS clone family counted once and only when wholly inside the item, with `size_is_upper_bound`
  set when the volume cannot say
  ([`freed_size.rs`](../../crates/tiny-core/src/clean/freed_size.rs)). Not: `du`, Storage's
  Space Lens total, or the logical file length.
- **Evidence** (`Evidence`) — A checkable fact shown beside an item: modified or last-opened
  time, manifest and last commit, owning app, `Sensitive`, a browser folder's browser and profile
  (`BrowserProfile`), the project an agent transcript's session ran in (`AgentProject`, the
  folder's last component). Empty means the category rule alone
  selected it. Not: reason (the category's `inclusion_reason`).
- **Group** (`CategoryGroup`) — All items one provider discovered, with their total size, as the
  CLI picker lists them. Not: family, trust section.
- **Plan** — The CLI's selected groups, printed path by path before the action menu. Nothing is
  removed before it is shown. Not: preview.
- **Clean action** (`CleanAction`) — The CLI menu choice: Trash, HardDelete, DryRun, Cancel.
  Not: exec action.
- **Exec action** (`ExecAction`) — What the CLI does to one category: Trash, HardDelete
  or EmptyTrash, derived per provider by `map_action`. Not: clean action.
- **Excluded paths** — Paths unticked in the CLI's review-paths drill-down, filtered out just
  before execution.
- **Idle** — Unused for longer than `--idle-days`. For `node-modules`, `rust-targets` and
  `python-caches`: the manifest is older and, inside a git work tree, so is the last commit
  touching the project, with no uncommitted changes
  ([`project_activity.rs`](../../crates/tiny-core/src/clean/providers/project_activity.rs)).
  Elsewhere: the item's own modification time (Downloads also checks last opened). An
  unreadable time, or git that cannot answer, counts as not idle. The app lists build output for
  every project and uses the days it passes as `build_output_safe_days` (7 by default, never fewer:
  `BUILD_OUTPUT_SAFE_DAYS`): Safe only inside git with every fact checked, Review otherwise,
  including outside git (`NotGitRepo`).
- **Quiet** (`quiet_worktrees`) — Nobody has worked in a project for the time its kind asks: 4 hours for a merged worktree, a day for
  any other linked worktree, `build_output_safe_days` for a main checkout
  ([`project_quiet.rs`](../../crates/tiny-core/src/clean/providers/project_quiet.rs)). Unlike idle, an old uncommitted change does not
  count against it. Not: sleeping (90 days, the Projects page's word).
- **Section** (`Section`, `FfiCleanSection`) — Where the app groups a category's movable items by
  what to expect afterwards: **Rebuilt automatically**, **Project build output** (`node-modules`,
  `rust-targets`, `build-folders`, which a build or install recreates but which hold a project's
  work) or **Your
  files**. Derived by `category_section` from `comes_back`; report-only categories are grouped by
  their desktop action instead. Not: family, risk.
- **Dev search roots** — `~/Documents`, `~/Projects`, `~/Code`, `~/Developer`, `~/Workspace`, `~/go/src`,
  plus the agent roots `~/scratch`, `~/conductor/workspaces`, `~/orca/workspaces`,
  `~/.codex/worktrees`, `~/.superset/worktrees`, `~/.t3/worktrees`, `~/.claude/worktrees`, `~/.cursor/worktrees`, and any other
  visible home folder with a project at most three folders deep
  ([`project_roots.rs`](../../crates/tiny-core/src/clean/providers/project_roots.rs)): the folders the project-cache providers walk.
  A root that is a symlink, or lies below a symlinked folder inside the home folder, is dropped
  (`dev_search_roots_in`).
- **App gating** — Not acting while the owning app runs: per category (`quit_apps()`), per path
  in `discover()`, and per path again before each desktop move (`item_apps()`). See
  [clean.md](clean.md#selection-and-discovery).

## Desktop clean

- **Always keep** — A saved desktop rule: an exact path and a scope, `File` (that path) or
  `Directory` (also everything inside it). It also keeps a containing folder from moving. Not:
  a protected path (`protected_reason`: the root, the home folder and its ancestors, which no
  cleanup moves). Only the app edits rules; `sift clean` and `sift uninstall` obey them too
  ([rules](../../crates/tiny-core/src/clean/protection.rs),
  [clean](../../crates/tiny-core/src/clean/execute.rs),
  [uninstall](../../crates/tiny-core/src/uninstall.rs)).
- **Kept path** — The path a rule names; the UI says "kept" (`Kept`, `HoldsKept`). Missing
  paths stay kept and apply again if they return; renames are not followed. Not: excluded
  paths (the CLI's per-run review choice).
- **Held** — A candidate a rule keeps in place: it is a kept path, lies inside a kept folder or
  holds one, or could not be compared with a rule. A held row cannot be selected, and Rust
  leaves it out of the preview and skips it at execution
  ([`FfiProtectionGuard`](../../crates/tiny-ffi/src/clean/protection.rs)). Not: Review risk,
  which selecting more can override.
- **In use at scan** — A candidate a running process held when the scan ended
  ([`in_use_by`](../../crates/tiny-ffi/src/clean/records.rs)): the process's executable, working
  folder or an open file is the path or inside it. It is not *held*: no rule keeps it and it can
  be selected, but a client does not tick it for the user, because the removal would skip it as
  `HeldByProcess`.
- **Protection store** — The folder `~/Library/Application Support/Tiny/clean-protection/` with
  `rules.json`, plus the lock beside it. Unreadable or incomplete means cleanup is blocked, not
  that no rules exist ([contract](clean.md#the-store)).
- **Comes back** (`ComesBack`) — How a category's items return after cleanup: `Rebuild` (with the
  command), `Redownload`, `AppRecreates`, `TrashOnly` or `NotRecoverable`, per id in
  `comes_back()`. It also decides the **Section**.
- **Report only** (`ReportOnly`) — A category the app shows but does not act on per path, with one
  of five reasons: `Destructive` (permanent or Empty Trash), `NotPerPathTrash` (cleanup is a tool
  command), `UnreliableMatch`, `NeedsAdministrator` (root owns the items and macOS denies their
  deletion even as administrator) or `XcodeNotInstalled` (only System Settings removes the
  simulator runtimes). It names why a path-by-path move is not offered; the **Trash row** and tool
  commands are separate routes that a provider flag opens. Not: skipped, disabled.
- **`needs_admin`** — The provider flag for a category whose items root owns (the system simulator
  caches). The desktop reports them as `ReportOnly { NeedsAdministrator }`
  ([`desktop_report_only`](../../crates/tiny-core/src/clean/providers/mod.rs)); the CLI leaves them
  out of its default selection and refuses them.
- **Preview** — The app's reviewed selection, built in Rust from candidate IDs; single-use,
  expires after 15 minutes (`PREVIEW_TTL` in [`clean.rs`](../../crates/tiny-ffi/src/clean.rs)).
  It freezes each item's **Removal** and the **Delete mode**. Not: plan. The uninstall flow has
  its own, built from an app ID (see **Uninstall preview**).
- **Delete mode** (`DeleteMode`, `FfiDeleteMode`) — The client's choice for Rebuilt automatically
  and Project build output: `Trash` (move them) or `Permanent` (delete them, or prune a tool's
  cache). Your files, models and cache folders no app claims (`OwningAppUnknown`) always go to the
  Trash, and a scan never ticks them. Fixed when the preview is built.
- **Removal** (`Removal`) — How the app removes one planned path: `MoveToTrash`, `Delete`,
  `EmptyTrash`, `RunTool` (a prune, a request or a removal) or `DeleteAsAdministrator`, chosen by
  `removal_for` ([routing](clean.md#the-desktops-checked-removal)). Not: clean action, exec action.
- **Trash row** — The `trash` category as the app offers it (`include_trash`): one `Destructive`
  item for `~/.Trash`, never preselected, emptied through Finder when explicitly selected.
- **Freed, moved, requested** — The three results the app reports apart: freed (`bytes_freed`:
  measured before minus after each deletion, emptying or prune, partly removed items included),
  moved to the Trash (`bytes_moved_to_trash`: still on disk) and
  requested (`bytes_requested`: a tool finishes it in the background). Not: one total.
- **Failure cause** — The one reason an item, or part of it, stayed: no permission, in use, needs
  an administrator, protected by macOS, changed since the scan, Automation denied, already gone,
  other
  ([`failure_cause.rs`](../../crates/tiny-core/src/clean/failure_cause.rs)). Not: the raw error,
  which is kept beside it for the run report.
- **Deletion as administrator** — Root deleting `needs_admin` items through one `osascript`
  authentication dialog per Clean, with nothing installed
  ([contract](clean.md#deletion-as-administrator)). No category is routed there: macOS denies the
  deletion even as root. `FfiPreview.bytes_needing_admin`, the part of `bytes_to_free` that would
  need it, is therefore 0.
- **Authentication cancelled** (`FfiRemovalReport.authentication_cancelled`) — The user dismissed
  the administrator dialog: nothing changed and every item is `NotAttempted`.
- **Checked execute** — The app's removal, revalidating each path right before it changes
  ([`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)). Not: execute
  (the CLI's provider path).

## Storage

- **Storage level** — A screen inside Storage, opened from its breakdown or a parent level. The levels include Applications,
  a measured group, Not measured and a folder. [Level stack](../../macos/Sources/Tiny/StorageLevels.swift)
- **Saved disk measurement** — The last finished startup disk report. Storage loads it across launches and uses its capacity
  and measured figures together. Opening Storage does not start a walk. [Store](../../macos/Sources/Tiny/DiskBreakdownStore.swift)

## Duplicates

- **Duplicate group** (`DuplicateGroup`, `FfiDuplicateGroup`) — Files of 1 MB and up (100 KB for photos and documents) with identical bytes, one of them
  the **keeper** (the copy that stays; the scan suggests one by rule K1, the user may pick another). Rules:
  [Duplicates](clean.md#duplicates).
- **Keeper** (`keeper_id`, `DuplicatesGroup.keeper`) — The one copy of a duplicate group that stays: core suggests it by rule K1
  (on the home's drive; outside Downloads, Desktop and copy-named folders; the original name; oldest; in iCloud Drive; shortest path; path order), or a copy whose blocks are held outside the
  scan when only that frees something, with its reason; the user may pick another
  ([`keeper.rs`](../../crates/tiny-core/src/clean/duplicates/keeper.rs)). Never ticked.
- **Clone family** (`DuplicatesFigures.together`) — Copies of a group that are APFS clones of each other and share their blocks. With
  the keeper inside the family, the others free nothing (locked); with the keeper outside, they free one copy's size only when all
  of them go, so the page ticks them together.
- **Member** (`Member`) — One file of a group: an inode with every hard link the scan met. A move takes every link.
- **Folder group** (`FolderGroup`, `kind` `folder`) — Folders with the same names and bytes at every depth, one of them the keeper. It takes the
  place of the groups of the files inside. Rules: [Identical folders](clean.md#identical-folders).
- **Lock** (`Lock`, `FfiDuplicateLock`) — Why a copy cannot be picked with the chosen keeper: it is an APFS clone of the
  keeper, or a link or clone of it lies outside the group, and moving it frees nothing; or it lies in a folder group and goes only
  with its folder.
- **Share Space** (`duplicates_share`, `ShareSpaceSwitch`) — The other thing to do with picked copies: each stays where it is and becomes
  an APFS clone of the keeper, so they use the space of one. Files only, never a **folder group**. Not a **shared group**, which already does.
  Rules: [Share Space](clean.md#share-space).
- **Shared group** (`shared_group_count`) — A group of identical files that frees nothing with its suggested keeper:
  counted, never listed.

## Large Files

- **Large Files group** (`Group`) — One of the five lists of the app's Large Files page, by how
  sure a removal is: `copies`, `installers`, `only_copy`, `other_large`, `elsewhere` (group 5,
  listed and never movable). Not: Clean's `CategoryGroup` or section. Rules:
  [Large Files](clean.md#large-files).
- **Wider rules** (`FfiLargeFilesScanOptions::wider`, `LargeFilesWiderSwitch`) — The scan that also searches git
  projects, lists files of any age and document packages. Off in a release
  ([rules](clean.md#large-files)).
- **Document package** (`PackageStamp`) — A document macOS keeps as a folder and shows as one item, such as a Logic
  project: one row, moved whole. Not: an app or a media library.
- **Scan floor** (`SCAN_FLOOR_BYTES`) — 100 MB: nothing smaller is listed by any group.
- **Size filter** (`SIZE_FILTER_BYTES`, `groups_3_4_min_bytes`) — The minimum, 100 MB (the
  default), 500 MB or 1 GB, that groups 3 and 4 list from; no other group follows it.
- **Lens** (`Lens`, `FfiLargeFile.lens`) — What a row is for the page's chips: `video`,
  `installer` (an installer or a disk image), `archive`, `virtual_machine`, `audio`, `other`.
  It comes from the file or its owner, never from the group. Not: kind (group 5's own words).
- **Known location** (`KNOWN_LOCATIONS`) — A place the walk skips (`~/Library`, a dot-folder)
  that group 5 still reads to measure an item and name the app that owns it: Docker's disk,
  Colima, device backups, `CloudStorage`, Claude Desktop's VM bundles.
- **Unpacked copy** (`Extracted`) — The folder or file beside a `.zip` that holds every file it
  lists at the same size; it makes the archive a Copies row.

## Browsers

- **Browsers scan generation** (`FfiBrowsersReport.generation`) — The number of the last
  `browsers_scan`, under which the session keeps each profile's privacy removal lists.
  `browsers_clean_privacy` passes it back as consent; a newer scan makes it stale. Rules:
  [Browsers](clean.md#browsers). Not: a Clean scan or preview ID, nor the Undo store's per-profile
  generation, which every scan raises to end an earlier clean's Undo.
- **Privacy clean** (`remove_privacy`, `browsers_clean_privacy`) — Removing a profile's old and
  tracker cookies and its history older than 90 days, after a backup of every touched file goes
  to the Trash. Undo (`undo_id`) lasts until the profile's next scan. Not: Clean's
  `browser-caches` items, which are folders moved to the Trash.

## Processes

- **Identity** — PID plus start time, also name and executable when known; a mismatch returns
  `IdentityChanged` ([`terminate.rs`](../../crates/tiny-core/src/processes/terminate.rs)). Not:
  PID alone, nor `ProcessKey` (PID plus start time only, naming a process in a sample, as the
  **Responsible process** does).
- **Refusal** (`Refusal`) — Why TinySift will not signal a process: itself or its parent, PID 0 or
  1, another user, a protected name, or a port owner that started after `lsof` ran. Also gates
  the app's Swift-side Quit.
- **Busy** (`FfiError::Busy`) — The [session](../../crates/tiny-ffi/src/session.rs) gate
  refused the call, rather than queueing it. A write (a move, a delete, a rule, a gated
  preview) holds the gate alone. A Homebrew preview, install or update does too, except that
  the scans it cannot disturb (`ScanSlot::runs_beside_homebrew`) run beside it. A scan holds one **scan slot** (`ScanSlot`: Clean,
  Clean Projects, Clean Browsers, Storage, Large Files, Apps, Casks, Browsers, Login Items, Duplicates,
  Docker, Gone Apps): scans in different slots run together, a second scan in
  the same slot is `Busy`, and any scan refuses a write other than Homebrew's. A process signal
  ([`process_terminate`](../../crates/tiny-ffi/src/processes.rs)) does not take it. Not: locked.
- **Network throughput** (`NetworkThroughput`, `FfiNetworkThroughput`) — Whole-machine bytes
  per second received and sent since the previous sample, summed over the ports and AirDrop
  links in [`network.rs`](../../crates/tiny-core/src/processes/network.rs) (`en*`, `awdl*`,
  `llw*`); loopback, tunnels and bridges stay out so bytes are not counted twice. The first
  sample only sets the baseline (`network_warming_up`); no readable interface means `None`,
  never zero. Not: per-process bytes, which macOS has no public API for.
- **CPU time** (`cpu_time_ns` on `ProcessInfo` and `FfiProcessInfo`) — User plus system time a
  process has used since it started, including the children it has reaped, in nanoseconds, read
  with the footprint in one `proc_pid_rusage` call
  ([`footprint.rs`](../../crates/tiny-core/src/processes/footprint.rs)). Native app only;
  `None` exactly when the footprint is. Not: `cpu_percent`, a rate over the last sample interval.
- **Three reads** — The app reads at three paces through one [session](../../crates/tiny-ffi/src/processes.rs):
  `machine_usage` (whole-machine figures, walks no process, [`MachineSampler`](../../crates/tiny-core/src/processes/machine.rs)),
  `process_list` (every process) and `process_list_for` (a given set of PIDs, for a panel that
  follows one app). Each keeps its own `sysinfo` `System` in
  [`snapshot.rs`](../../crates/tiny-core/src/processes/snapshot.rs), because a process's
  `cpu_percent` is its CPU time over the interval since that read's previous one: a shared one
  would divide a full list's 25 s of CPU time by the 2 s since the last PID read. A PID-set read
  names a responsible process only within its PIDs. Not: `sample_measured`, the CLI's warm-up.
- **Responsible process** (`responsible: Option<ProcessKey>` on `ProcessInfo`; `responsible_pid`
  plus `responsible_start_time` on `FfiProcessInfo`, both set from that one key) — The process macOS holds responsible for another: the app an XPC service,
  helper or video decoder works for (`VTDecoderXPCService` → Google Chrome, `WebContent` →
  Safari), read once per process through the private `responsibility_get_pid_responsible_for_pid`
  ([`responsible.rs`](../../crates/tiny-core/src/processes/responsible.rs)). Native app only;
  `None` when macOS gives no answer, the responsible process is not in the same sample, or the
  process is responsible for itself. Not: `parent_pid`, which for an XPC service is `launchd`.

## Login Items

- **Login item** (`LoginItem`, `FfiLoginItem`) — Anything that starts on its own: an Open at Login
  app, a launch agent or daemon, an app's bundled helper, or a launchd override with no plist
  ([`login_items`](../../crates/tiny-core/src/login_items/mod.rs)). Keyed by domain plus plist (or app)
  path, never by label. Not: System Settings' own switch state, which needs `sfltool` and an
  administrator, so TinySift never reads it.
- **Control** (`Control`) — What a row's switch can do: `switchable` (TinySift turns it off and on in
  `gui/<uid>` or the Open at Login list), `admin` (a daemon or non-`Aqua` agent), `systemSettings`
  (another app's SMAppService item), `unreadable` (its plist could not be read). Writes refuse
  anything not `switchable` before running `launchctl`.
- **Apple's own** — An item whose program (or, for an interpreter, its script) lies under `/System`,
  `/usr/libexec` or `/usr/sbin` or is signed by Apple
  ([`deny.rs`](../../crates/tiny-core/src/login_items/deny.rs)); never listed or touched. Not: a
  `com.apple.*` label, which alone hides nothing and, unsigned, is flagged `notAppleSigned`.
- **Deferred item** (`deferred`) — A login item whose files lie in a folder macOS asks about, listed by the app
  without opening them ([`guarded.rs`](../../crates/tiny-core/src/login_items/guarded.rs)). Unchecked, so neither cleared nor suspicious: its row says `Not checked`; opening
  the Login Items sheet checks it.
- **Turned-off record** (`TurnedOff`) — Core's own note of what TinySift turned off
  ([`records.rs`](../../crates/tiny-core/src/login_items/records.rs)), so an Open at Login app that
  macOS no longer lists is still drawn Off with a working switch after a relaunch.

## Uninstall

- **Leftover** — A `~/Library` path keyed by the app's bundle identifier, or a named folder. Not: cache
  (a leftover may be preferences or containers).
- **Named folder** (`Ownership::Named`) — A leftover known only by a name the app declares or its files name
  ([`named.rs`](../../crates/tiny-core/src/uninstall/named.rs)), or by an identifier that extends the app's and that nothing in the
  bundle has ([`family.rs`](../../crates/tiny-core/src/uninstall/family.rs)). Never removed unless it was picked by itself.
- **Gone app** (`GoneApp`) — An app no longer on this Mac that still has leftovers, found by bundle identifier and titled
  with its name where something it left says it ([`gone.rs`](../../crates/tiny-core/src/uninstall/gone.rs)); the app's **Leftovers** list shows them and moves ticked ones to the Trash. Not: orphan,
  the CLI's `app-orphans` category, which guesses from folder names.
- **Unsure leftovers** (`UnsureLeftovers`) — What may be left over but may still be in use: an app whose vendor is still on this Mac, or
  a folder nothing explains. The Leftovers list shows them under **Check these yourself**; nothing moves them. Not: gone app.
- **Blocked** — A plan that must not run: an app that is part of macOS, or a Homebrew cask without `--force` (the app uninstalls a
  cask instead).
  One blocked plan stops the whole invocation.
- **Uninstall preview** — The app's reviewed uninstall of one installed app: core's plan frozen by
  `build_checked_plan`, with opaque item IDs; single-use, expires after 15 minutes, replaced by the
  next preview or listing ([`uninstall.rs`](../../crates/tiny-ffi/src/uninstall.rs)). Not: plan.

## Desktop app

Native UI terms. The engine terms above are canonical for categories, consent, protection, identity and session state.

### Desktop presentation

- **Size mark** (`CleanSizeMark`) — How a figure says it cannot be vouched for, written in one place for every surface that shows
  a size, a percentage or a time. A floor ("at least": part could not be read) is the figure with a `+` after it, no space
  (`3,42 GB+`, `34%+`, `Idle 5 min+`); a ceiling ("up to": a tool's own estimate or blocks shared between files) has the words
  before it (`up to 3,2 GB`); both is `about 3,2 GB`. A figure drawn in parts puts the `+` after its unit and the words before its
  value, in the quiet ink. VoiceOver says "at least" and "up to", not the written form
  ([`CleanSizeMark`](../../macos/Sources/Tiny/CleanCardModel.swift), [views](../../macos/Sources/Tiny/SizeMarkViews.swift)).
  Not: glyph, the maths signs `≥ ≤ ≈` that earlier builds wrote.
- **Kept paths** — The desktop list for inspecting or removing rules, available even with no
  cleanup selection. Removing a rule never selects its item
  ([controls](../../macos/Sources/Tiny/CleanProtectionView.swift)).
- **Trust section** — Clean's section headings "Rebuilt automatically", "Project build output",
  "Your files" and "Report only": a report-only category goes last, every other one where Rust's
  `section` puts it, and one without a section under "Your files"
  ([`CleanState.group(of:)`](../../macos/Sources/Tiny/CleanState.swift)). Called `Group` in
  Swift. Not: group, family.
- **Hero** — The tile that leads a screen with one large number. The 0.5.1 CPU and RAM pages use `ResourceHero` (a
  live line chart); Smart Clean's results used `LookSmartCleanHero`
  until the board cut-over (2026-12-17); the board's Smart Clean tile shows its figure. A list-screen hero's figures come from
  [`HeroFigures`](../../macos/Sources/Tiny/HeroFigures.swift), never from summing rows: Clean's
  selected total is Rust's preview of the selection once there is one (blocks shared inside it
  counted once), and its section parts drop repeated and nested paths. Not: banner, summary.
- **Payoff** — The Apps hero after an uninstall run, read from `UninstallPayoff`: a value copied
  when the run finishes, before `clearRun()` drops the report, holding names, sizes and outcomes but
  no preview ID ([`UninstallState`](../../macos/Sources/Tiny/UninstallState.swift)). Show Details
  reads only that copy; Done (`dismissPayoff`) or the next review drops it. Clean's result has no
  copy: it reads `CleanState.report` until the next scan. User docs say "result". Not: report
  (Rust's per-item result the payoff copies).
- **Last scan** (`CleanLastScan`) — What the last full Clean scan found, kept across launches in
  `UserDefaults` (`cleanLastScan`): Smart Clean's round-button figure for the start selection, its "at least" or "up to"
  mark, its finish time and each found Smart Clean card's id with its found and ticked bytes from the figure's own pass (`cards`; nil in
  results kept before 2026-12-08, which decode as the figure alone), never a path or an item
  ([`CleanLastScan`](../../macos/Sources/Tiny/CleanLastScan.swift)).
  Only a scan of every offered category writes it; a scan of some categories, a cancelled or a failed scan leaves it. While the
  discovery covers every offered category it follows the round button for the current ticks and keeps the scan's finish time
  ([`CleanState`](../../macos/Sources/Tiny/CleanState.swift)). The menu bar popover and the Dock read it, and so does the sidebar's
  Smart Clean row in its short form until this session has results, for 7 days (`CleanLastScan.sidebarWords`). Not:
  Clean's result (`CleanState.report`, this session only), Kept paths.

### Smart Clean and the Clean screens

In every build since the 2026-11-08 cut-over): the sidebar lists Smart Clean; the three per-screen Clean screens
(Caches & Logs, Developer, Files & Trash) are deleted (2026-12-05). The retired card terms (card,
group view, category page, out-of-date result) are gone from the code's vocabulary: a scan replaces its own categories and
never makes another screen's results stale.

- **Smart Clean** (`AppState.Screen.smartClean`,
  the [Review sheet](../../macos/Sources/Tiny/BoardReviewSheet.swift) on the board since 2026-12-17) — The Clean screen that scans every category of
  Caches & Logs, Developer and Files & Trash in one run (`SmartCleanPlaces.scanIDs`) and shows the found groups of all three in
  one table, each with its tick. It adds no category of its own. Not: a scan of one screen.
- **Round button** ([model](../../macos/Sources/Tiny/CleanRowModel.swift)'s `CleanRoundModel`) — What the Clean button says and
  does: Scan, Stop, `Clean · <size>` or Review. Its view was deleted with the per-screen Clean screens (2026-12-05); Smart Clean
  draws its own hub and Clean button. On Smart Clean its Clean takes the selected cards, their figures added up
  (`SmartCleanButton.sum`). While a run goes it shows the run's level, count and Stop from a `CleanRunMeter`. Not: a tile's Clean.
- **Headroom** (`HeadroomReading`, [`CleanHeadroom`](../../macos/Sources/Tiny/CleanHeadroom.swift)) — The pair free now →
  **Free after Clean** and the disk bar that explains the difference. Free after Clean is free now plus what the round button
  deletes for good; what it moves to the Trash stays counted as used and gets its own mark, After emptying the Trash. The bar is
  drawn on the startup disk's real scale. Not: the selected total, free space after a run (the done screen reads the disk again).
- **Own clean** (`CleanState.ownClean(in:)`) — What a row's, group's or tile's Clean removes: every item of its categories
  except those the app never chooses for the user (active or unknown-activity build output, private-looking items, items a
  running process holds at the scan ([`CleanState.isHeldByProcess`](../../macos/Sources/Tiny/CleanCategoryRules.swift)), Kept
  paths, report-only categories). Review risk alone does not exclude an item. Every figure on that control is `CleanRemoval.totals` of
  the same query. Not: the round button's scope (`roundButton(screens:)`), the Review sheet's ticked items.
- **Review sheet** ([model](../../macos/Sources/Tiny/CleanReviewPanesModel.swift)) — The three-pane
  model (groups, categories, items) the per-screen Clean screens' Review sheet used; the screens are deleted (2026-12-05). It starts from the own-clean items ticked; its Clean takes the ticked items of the chosen category through
  `ConfirmDialog`. Not: Smart Clean's Review modal.
- **Review modal** (`CleanReviewPanel` in the `modal` style inside [`LookReviewModal`](../../macos/Sources/Tiny/LookReviewModal.swift),
  [model](../../macos/Sources/Tiny/CleanReviewPanelModel.swift)) — The card over Smart Clean's category table opened by a row's `›`
  (or Return): one category's items as a flat list, what removing them does, and checkboxes that are that category's selection; `Review
  Selected…` opens it on every ticked category. It has no Clean of its own; the toolbar's Clean cleans. Not: the Review sheet. Large Files has its own **details modal** (`LookLargeFilesModal`, in the same shell, 360 pt): a file's icon, name, size, facts, what it is and what removing it does, and Quick Look, Reveal in Finder and `Move to Trash…` for that one file; a click on the row, its `›` or Return opens it; only the checkbox picks the file.

### CPU and RAM screens

- **Memory** — A process's physical footprint, as macOS reports it through `proc_pid_rusage`:
  its dirty private memory plus its compressed and swapped pages at full size, without clean
  file-backed or shared library pages. An app's figure is the sum over its processes.
  Not: resident memory (what the CLI's memory column still reports), used memory.
- **Share of RAM** — An app's memory divided by total RAM. Shares are not normalised and can
  sum past 100%, because compressed and swapped pages count at full size. Not: percentage of
  used memory.
- **Memory pressure** (`MemoryPressure`) — macOS's own Normal, Warning or Critical level,
  read from `kern.memorystatus_vm_pressure_level` (1, 2, 4); anything else is unavailable.
  Not: memory used.
- **History** (`ResourceHistory`) — The app's last five minutes of whole-machine and per-app
  CPU and memory, from real samples only. A missing reading is a gap, never zero.
  Not: log, trend (the row popover's chart draws an app's slice of it), `MachineRecord` (six hours of whole-machine
  readings for the 1-hour and 6-hour charts).
- **Load average** (`FfiLoadAverage`) — Tasks running or waiting to run, averaged over 1, 5 and
  15 minutes. Shown against the logical core count and never as a percentage. Not: CPU usage.
- **Apps / Background** (`AppState.ListTab`) — The 0.5.1 CPU and RAM app list's two tabs: an app is a group with a
  bundle path (`isApplication`); everything else is Background. Search filters inside the selected
  tab, and each tab's count shows its matches. Not: System & Background, a single list.
- **Detail popover** — Retired. It opened per-item facts and actions from a list row or tile on the 0.5.1 pages and replaced the
  slide-over Inspector on 2026-10-20; the 0.5.1 pages and its view are deleted, and the detail panel below shows that detail now.
  `AppState.inspectorOpen`, `inspectGroup` and `closeInspector` keep the row's open state. Not: Inspector, detail pane, sheet
  (sheets hold confirmations and the review).
- **Detail panel** (`StatsDetailPanel`, `StatsDetailPanelFrame`) — The 400 pt panel a CPU or RAM tile opens over the right of
  the page: lead, facts, every process with a `helper` tag and a `⋯` menu, and the action bar. It is bound to one process (PID plus
  start time), not to a tile, so it survives a fold forming or breaking and says when the process ended. It replaced the detail
  popover on the stats pages; Agents and Search open it too. On Agents it pushes the page aside instead of covering it, and a repo's
  Review opens a 360 pt repo panel (`AgentsRepoPanelView`) in the same frame. Not: popover, inspector.
- **Drop to quit** (`DropToQuit`, `DropToQuitZone`) — The zone that appears while a tile or a process line is dragged and asks to
  quit what is dropped on it; it never quits by itself. Not: a Quit button.
- **Stats category** (`StatsCategory`, `StatsSplit`) — Apps, Agents, macOS, Tools, Other (and Compressed on RAM): how CPU's bar and
  RAM's `Where it went` split a measure, and the filter on the tiles. Not: a Clean category (core's), group (`AppGroup`).
- **Network** (`MachineSample.networkReceived` / `networkSent`, `MenuBarReadingInputs.networkReceived`) — The whole
  Mac's bytes per second each way, from core's network throughput (above)
  through `FfiSystemUsage.network`, printed in decimal units by `ResourceFormat.rate`, the one place a rate is formatted: bytes (MB/s) or, as `Network speed` chooses, bits (Mbps). Core's baseline sample
  (`networkWarmingUp`) and an unreadable port both read `nil`, never zero. The menu bar reading adds the two directions. Not: a per-process or per-session figure, which macOS has no public API for;
  not the listening ports (`PortsDisplay`).
- **Reading hue** (`ReadingHue`, `View.readingHue`) — The colour a stats page gives its reading's data marks (BL11 of the
  stats pages roles): one blue for every reading, a muted orange or red while the
  reading is in a state (`ReadingHue.cpu(_:)`, `.ram(_:)`, `.disk(_:)`, `.battery(low:)`). Set once per page through the environment; a block without one draws in `Theme.data`. Not: a
  state colour, a tool colour (`AgentTone`), or a Clean screen's tone (`cleanHue`).
- **Label chip** (`StatsLabelChip`, `StatsReadingChip`) — A tile's or card's name in a 22 pt capsule: neutral for a section
  (`Suspects`, `Others`), with the page's symbol on an Overview tile; every chip is neutral, labelled in Ink. It holds a name. Not: a pill, which
  holds a state or a warning sentence (`StatusPill` draws both, at its `chip` and `standard` sizes).
- **Severity** (`Severity`) — How loud a whole-machine reading is: normal, warning or critical. CPU
  and disk use provisional cut-offs; RAM is the memory pressure level. Not: status (a pill's tone).
- **Alert** (`AlertKind`) — A rule in Settings › Alerts: its name, a level where it has one, and `Notify`. It sends a macOS
  notification once per episode through the [`Notifier`](../../macos/Sources/Tiny/Notifier.swift) seam
  ([rules](../../macos/Sources/Tiny/AlertEpisodes.swift)). Not: a warning on screen.
- **Warning** — An active condition the app shows: a pill, an attention line, a rail or sidebar mark. Not: a Settings rule (an
  alert).
- **Menu bar reading** (`MenuBarReading`) — One of seven values the menu bar item can draw: CPU, RAM, Network, Free disk, Agent
  limit, Battery (only on a Mac that has one) and Thermal. At most two are on, and they draw only while the style (`MenuBarStyle`)
  is `Numbers`
  ([model](../../macos/Sources/Tiny/MenuBarReadingsModel.swift)). Not: a popover tile, which opens a window page.
- **Popover** (`MenuBarBoardFrame`, `MenuBarBoard`) — The menu bar item's one page, a small board: search, one strip of tiles
  (Smart Clean; CPU, Memory, Disk; the agents), Top apps and a footer with the state words. A tile opens what its board
  tile opens. `PopoverPage` names the window page an active warning belongs to (CPU, Memory, Agents, Disk → Storage). Not: tabs or
  a rail (gone), the board's own CPU and Memory popovers, or a Settings choice (the popover has none).
- **Free disk** — The menu bar reading of the startup disk's free space, in decimal units (`61 GB`). Not: the popover's Disk tile,
  nor Storage, the window's page.
- **Agent limit** (menu bar sense) — The menu bar reading of the percent left of the agent limit window closest to running out,
  labelled with the tool's logo and its window's name; absent while no limit is known. Not: a limit tile on Agents or the
  popover's limit tile, which shows one tool's shortest window.
- **Global shortcut** (`KeyShortcut`) — The key combination, with Command, Control or Option, that shows and hides the popover from
  any app; none until recorded. Not: a menu item's key equivalent
  ([registration](../../macos/Sources/Tiny/CarbonHotKey.swift)).
- **Scan automatically** (`ScanSchedule`) — The choice Off, Every week or Every month in Settings › Clean and on Smart Clean's `Auto:` button for a
  scheduled scan: the
  read-only Clean scan, run when due, from its hour (`scanHour`) and on mains unless **Only while plugged in** is off (`scanNeedsPower`).
  Not: a Clean; it selects and removes nothing ([rule](../../macos/Sources/Tiny/ScheduledScan.swift)).
- **Run-out** (`LimitRunOut`) — A limit window projected to be spent before it resets, by one of two rules: the window's
  forecast on Agents (`LimitHistory.runOut`, two readings a minute apart, `Out ~… · resets …`) or the alert's stricter
  [rule](../../macos/Sources/Tiny/RunOutRule.swift) (20 minutes of readings, at least 15 minutes before the reset, the pace over
  the last day). A run-out episode is the alert's; the Agents dot is amber while one has fired. Not: a low limit (10% left or less).
- **Change** — An app's memory now minus its oldest measured sample in the window,
  shown only once that sample is 60 s old. It compares totals, so it includes processes that
  started or exited, and it is partial when either end summed only some of the app's
  processes. Not: delta since launch, leak.
- **Sleeping** — A project with no commit and no uncommitted change for 90 days, with git answering. Core sets `FfiProject.sleeping`; the
  Projects page ticks only these (`ProjectsModel.initialTicks`). Not: a project outside git or one whose git check timed out.
