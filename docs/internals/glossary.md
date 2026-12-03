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
- **Exec action** (`ExecAction`) — What a provider's `execute` is asked to do: Trash, HardDelete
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
- **Section** (`Section`, `FfiCleanSection`) — Where the app groups a category's movable items by
  what to expect afterwards: **Rebuilt automatically**, **Project build output** (`node-modules`,
  `rust-targets`, `build-folders`, which a build or install recreates but which hold a project's
  work) or **Your
  files**. Derived by `category_section` from `comes_back`; report-only categories are grouped by
  their desktop action instead. Not: family, risk.
- **Dev search roots** — `~/Documents`, `~/Projects`, `~/Code`, `~/Developer`, `~/Workspace`,
  plus the agent roots `~/scratch`, `~/conductor/workspaces`, `~/orca/workspaces`,
  `~/.codex/worktrees`, `~/.superset/worktrees`: the folders the project-cache providers walk.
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
  Trash. Fixed when the preview is built.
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

## Large Files

- **Large Files group** (`Group`) — One of the five lists of the app's Large Files page, by how
  sure a removal is: `copies`, `installers`, `only_copy`, `other_large`, `elsewhere` (group 5,
  listed and never movable). Not: Clean's `CategoryGroup` or section. Rules:
  [Large Files](clean.md#large-files).
- **Scan floor** (`SCAN_FLOOR_BYTES`) — 100 MB: nothing smaller is listed by any group.
- **Size filter** (`SIZE_FILTER_BYTES`, `groups_3_4_min_bytes`) — The minimum, 100 MB, 500 MB
  (the default) or 1 GB, that groups 3 and 4 list from; no other group follows it.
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
  refused the call, rather than queueing it. A write (a move, a delete, an install, a rule, a
  gated preview) holds the gate alone. A scan holds one **scan slot** (`ScanSlot`: Clean,
  Storage, Large Files, Apps, Casks): scans in different slots run together, a second scan in
  the same slot is `Busy`, and any scan refuses a write. A process signal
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

## Uninstall

- **Leftover** — A `~/Library` path keyed by the app's bundle identifier. Not: cache (a leftover
  may be preferences or containers).
- **Blocked** — A plan that must not run: a system app, or a Homebrew cask without `--force`.
  One blocked plan stops the whole invocation.
- **Uninstall preview** — The app's reviewed uninstall of one installed app: core's plan frozen by
  `build_checked_plan`, with opaque item IDs; single-use, expires after 15 minutes, replaced by the
  next preview or listing ([`uninstall.rs`](../../crates/tiny-ffi/src/uninstall.rs)). Not: plan.
