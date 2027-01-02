# Known traps

> For maintainers. Using TinySift? See [docs/user/](../user/).

Things that are not obvious from reading one file.

## Deletion

- **`uninstall --hard -y` asks nothing.** `clean` and `processes quit --force` demand an
  environment variable with `-y`; `uninstall` deletes the app and its cache leftovers permanently on the
  flags alone ([`uninstall.rs`](../../crates/tiny/src/render/uninstall.rs)).
- **An `uninstall` plan stops at its first failing path**, leaving that app partly removed;
  later apps still run ([`execute_prepared_plan`](../../crates/tiny-core/src/uninstall.rs)).
- **Move to Trash is not always recoverable.** With "Empty Trash automatically" on, Finder
  deletes it later; on a volume without a Trash it may delete at once, so the app skips paths
  off the home volume ([`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)).
- **Some categories ignore Trash.** `docker`, `docker-volumes`, `pnpm`, `uv`, `bun-cache`,
  `pip-cache`, `homebrew`, `time-machine-local`, `simulator-devices` and `simulator-runtimes`
  run their tool for both CLI actions (`uv` only when uv is found). `pnpm`
  used to move its store to the Trash and now prunes it, so `--category pnpm` is permanent. The
  CLI's warning lists those ids by hand in
  [`render/clean/mod.rs`](../../crates/tiny/src/render/clean/mod.rs); add new tool-backed
  categories there.
- **`category_family` panics** on an unknown id. Register a new category in every registry
  function and the `SECTIONS` test ([clean.md](clean.md#the-provider-registry)).
- **Finder's Empty Trash empties every volume's Trash**, but the Trash row counts, fingerprints and
  measures only `~/.Trash`, so the bytes it reports can be lower than what disappears, and it also
  takes anything put there while Finder waits for the Automation prompt
  ([clean.md](clean.md#the-desktops-checked-removal)).
- **Clean's deletion is best effort per entry; uninstall's is not.** Clean's `Delete` goes on past
  an entry that fails and ends `PartlyRemoved` with measured freed and left bytes
  ([`measure.rs`](../../crates/tiny-core/src/clean/checked_execute/measure.rs)). `sift clean --hard`
  goes on the same way and names the first entry that failed. Uninstall uses the fail-fast [walker](../../crates/tiny-core/src/clean/fs_safe/remove_tree.rs) form,
  where earlier entries may already be gone when it stops.
- **Slow checks and measuring walks open a window, so identity is checked last.** `prepare`
  repeats the fingerprint (the listing for the Trash row), home-volume and root checks right before
  acting (`same_file` in [`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)),
  and the deletion pins its root to the fingerprinted device and inode. Without both, a folder
  replaced or a disk image mounted at the path meanwhile would be deleted, and anything trashed
  during the walk of `~/.Trash` emptied. Finder's Empty Trash cannot be pinned, so its window is only
  from the check to Finder.
- **A deletion counts what it unlinks; other routes cost a walk before and after.** Counting in the
  deletion's own pass replaced a walk before it: on 200k one-byte files on a freshly attached APFS
  image (cold cache) walk plus deletion took 11.9–12.0 s, the counting deletion 10.2–10.5 s. The
  remaining cost is one `getattrlistat` per file for APFS sharing, two when its private size decides. A
  pruned cache, a tool removal and the emptied Trash are still walked twice (another process
  removes them); a partly deleted item is walked once, after, for what it left.
- **Permanent deletion rejects symlinked ancestors.** The
  [walker](../../crates/tiny-core/src/clean/fs_safe/remove_tree.rs) opens one component at a time;
  a path through `/var` on a Mac where it aliases `/private/var` is refused. Tests must canonicalize
  their own temporary fixture roots, never production cleanup targets. Pinned descriptors prevent
  symlink redirection, not concurrent renames or an atomic compare-and-unlink
  ([limits](clean.md#the-desktops-checked-removal)).
- **A folder the walk after a removal cannot read makes its freed bytes an upper bound**
  (`ItemResult::freed_is_upper_bound`, `Pruned.upper_bound`), since the size after is then too
  low; one the walk before could not read only understates them.
- **The app and the shell can run different pnpm.** An older Homebrew pnpm and a newer nvm or
  Corepack pnpm use different stores (`store/v10` against `store/v11` on the maintainer's Mac). The app's lookup puts nvm's pnpm before Homebrew's
  (`ToolLookup::app`); when a prune frees less than the sized store, check which pnpm resolved.
  With `every_pnpm_store` (the app's Smart Clean sets it) each store is pruned by a pnpm that names it.
- **Never delete or move a pnpm store.** From `v11` on its `links` folder holds the packages that global installs and some projects link into.
  A hard-link count does not tell either: on APFS pnpm clones, so every file counts one. A prune also forgets a project it cannot see, so a
  store that a project on a disconnected drive uses is locked. The list in `projects` holds absolute or relative links by release, so resolve
  them before reading the drive ([`pnpm_stores.rs`](../../crates/tiny-core/src/clean/providers/pnpm_stores.rs)).
- **pnpm up to 11.28.3 picks its store by writing in the folder it runs in.** An app opened from Finder runs in `/`, which
  is read-only, so `pnpm store path` failed with `EROFS` and the scan read that as no store. The app runs pnpm in the
  account's home, and tells pnpm and Corepack to ignore a version pinned in `~/package.json`, which pnpm 10 would
  download during the scan (`PNPM_IN_HOME_ENV` in [`runner.rs`](../../crates/tiny-core/src/runner.rs)). The CLI keeps the
  shell's folder.
- **uv in Trash mode moves the whole cache folder** to the Trash, since a prune has no Trash
  route; only Permanent mode runs `uv cache prune`.
- **A tool that is not found is not proof that it is gone.** An app opened from Finder sees no npm of nvm, and no uv of mise
  or conda. npm's `_cacache` is offered anyway: npm checks what it reads there and downloads the rest. uv's default cache goes only
  when nothing in it changed for a day and no folder in `environments-v*` holds a `pyvenv.cfg`: a project's `.venv` can be a
  link to one, and without uv nothing makes it again. A cache that is only read does not change, and nothing in it shows a virtualenv
  installed with `link-mode = "symlink"`, whose files are links into it. So it carries `Evidence::OwningAppUnknown`: never ticked ahead, and only
  to the Trash. `sift` searches `PATH` alone, so in a shell without uv's folder it reads an installed uv as missing. A `uvx` tool's environment is a link one folder deeper and does not count
  ([`dev_caches.rs`](../../crates/tiny-core/src/clean/providers/dev_caches.rs)).
- **Homebrew's list outlives the provider.** `brew cleanup --prune=30 --dry-run` (about 5 s) runs
  at the scan; a Clean within a preview's lifetime (15 minutes) sizes that same list right before
  and right after the cleanup, so it spawns `brew` once, for the cleanup. The list lives in a
  static (`LAST_LISTING`), because the app builds new providers for a run. Paths the cleanup would
  remove that were not in the scan's list are not measured, so freed can only read low. The paths are sized by
  our own walk, so figure and freed follow one rule
  ([`homebrew.rs`](../../crates/tiny-core/src/clean/providers/homebrew.rs)). Paths inside
  `~/Library/Caches` count in neither: `user-caches` lists Homebrew's download cache whole, so a
  cleanup without App Caches selected frees old downloads that no figure shows. `brew cleanup`
  would also autoremove formulae its dry run never sizes; `TOOL_ENV` in
  [`runner.rs`](../../crates/tiny-core/src/runner.rs) sets `HOMEBREW_NO_AUTOREMOVE` for every
  non-isolated `brew`.
- **A scan's own tool can look like the person's app.** Homebrew's dry run and the search for pinned
  Node and Rust versions start beside the first category (`CleanProvider::head_start`), and
  `user-caches` leaves Homebrew's cache out while `brew` runs. So `homebrew` asks for `brew` before its
  own starts, and the scan remembers that answer. A new head start that runs a tool a category waits
  for must do the same. The scan waits for the work, so it must stop on the cancel flag: `brew` runs through
  `CommandRunner::stream`, not `output`
  ([`homebrew.rs`](../../crates/tiny-core/src/clean/providers/homebrew.rs)).
- **Docker's freed bytes are Docker's, not the Mac's.** The prune is measured as its kind's
  Reclaimable before minus after (`docker system df`), and Reclaimable also counts data newer
  than the `until=168h` filter keeps, so the figure is only a ceiling. The images live in Docker
  Desktop's disk image, which macOS sees shrink only when Docker compacts it, so the free-space
  reading may not rise ([`docker.rs`](../../crates/tiny-core/src/clean/providers/docker.rs)).
- **A tool path with a `/` must exist.** `ToolLookup::resolve` returns such a path only when an
  executable file is there; before, any absolute path "resolved", so probing fixed locations
  always took the first ([`runner.rs`](../../crates/tiny-core/src/runner.rs)). `MockRunner::which`
  checks a set, not the disk, so only a real `ToolRunner` test catches this.
- **A project provider scanned alone pays the whole shared walk.** The walk of the dev roots
  serves every project walker at once, so scanning only `build-folders` also walks hidden folders
  and Rust `target/` that only the others need; a full scan walks each root once instead of five
  times ([`project_walk.rs`](../../crates/tiny-core/src/clean/providers/project_walk.rs)).
- **`/usr/bin/pip3` is a shim.** Without the Command Line Tools it asks to install them, so
  `pip-cache` runs only Homebrew's or the Command Line Tools' `pip3` by absolute path and spawns
  nothing unless `~/Library/Caches/pip` exists. Only with such a `pip3` does `pip-cache` list that
  folder and `user-caches` leave it out; without one (pyenv, conda, python.org) it stays a
  `user-caches` folder, so it is never counted twice or left uncleanable
  ([`purged_caches.rs`](../../crates/tiny-core/src/clean/providers/purged_caches.rs)).
- **A `pip3` empties only the parts of the cache its version knows.** pip before 23.3 purges `http`
  and `wheels`, never the `http-v2` a later pip fills, and before pip 22 a purge that finds nothing exits
  1 with `No matching packages`. The Command Line Tools ship pip 21.2.4, so the same bytes were
  offered and failed on every Clean (2026-12-22). `pip-cache` lists the folder only while that
  `pip3 cache info` counts an HTTP file or a wheel, and an unclear answer keeps it listed. What the
  `pip3` cannot empty is then offered nowhere, in Trash mode too, and while it can empty part, the
  "up to" size is still the whole folder's.

## Cleanup sizes

- **Cleanup sizes are freed bytes, not `du` and not Space Lens.** On 2026-10-22 `du` showed about
  18 GiB for four cargo `target/` folders and deleting them freed 14 GiB, because of hard links and
  APFS clones ([`freed_size.rs`](../../crates/tiny-core/src/clean/freed_size.rs)). An inode split
  between two items counts in neither, so a selection total must be measured as a union.
- **On a dev-heavy Mac a Clean scan runs on a cold cache, so its cost is the inodes and extents it
  reads.** On 2026-11-28 one scan of the maintainer's Mac touched about 1.3–1.4M entries against a
  `kern.maxvnodes` of 263k. Asking APFS for `ATTR_CMNEXT_PRIVATESIZE` reads a file's extents (69 µs
  a file cold, against 1.5 µs for its flags), so [`freed_size.rs`](../../crates/tiny-core/src/clean/freed_size.rs)
  asks for it only when it decides the answer. A walk that only needs folders keeps the kind the
  directory entry records for files ([`read_kinds`](../../crates/tiny-core/src/clean/fs_safe.rs)),
  which halved the project walk; folders still get an `lstat`, because a folder that can be listed
  but not entered still lists its subfolders as folders. Merging `lstat` into the `getattrlist`
  call of one file saved nothing, but one call for many files does: on 2026-12-25
  `getattrlistbulk` read a `node_modules` of 153,400 files in 0.80 s against 2.46 s on one thread, and
  227,000 files of `~/Library/Caches` in 3.3 s against 4.7 s. The size walks list a folder with it
  ([`list_folder.rs`](../../crates/tiny-core/src/clean/list_folder.rs)) and read the whole folder
  the old way when any entry of it fails. Only APFS is asked: elsewhere the kernel may emulate the call
  and leave out entries it cannot read without a word. At a mount point the listing shows the folder
  underneath, so that entry takes an `lstat`.

## Administrator deletion

- **The paths must follow `--`.** [`OsascriptDelete`](../../crates/tiny-core/src/clean/elevated_delete.rs)
  passes entry names after `--`, so a name that starts with `-` is never an `osascript` option, and
  each reaches the root shell through `quoted form of`. Never splice a name into the script.
- **A root cache has no Trash and no unprivileged retry.** The folders were `root:admin` 755 when checked on
  2026-10-23, so the user cannot delete them; a cancelled or failed administrator deletion is final for that run.
- **EDR products may flag `osascript … with administrator privileges`**, and Apple may
  deprecate the route for apps. A run that fails at once with no dialog points at `env_clear` in
  `run_script`.

## Desktop protection

- **A rule write needs a prior read in the same session.** `clean_keep`, `clean_keep_path` and
  `clean_unkeep` fail with `ProtectionChanged` unless the stored rules equal what the last `clean_protection`
  or successful write returned, in revision and content; a write that fails after taking the
  lock clears that memory, so Swift reads again before the next one
  ([`change_rules`](../../crates/tiny-ffi/src/clean/protection.rs)). A new caller cannot pass a
  revision it got elsewhere.
- **A same-revision outside edit still counts.** Snapshots compare content as well as the
  revision, so a hand-edited `rules.json` invalidates previews and writes, and stops a running
  cleanup ([`ensure_unchanged`](../../crates/tiny-core/src/clean/protection_store.rs)).
- **Spelling depends on the volume.** Revalidate native case and Unicode matching on both
  case-sensitive and case-insensitive volumes; in-memory checks alone do not verify the
  host filesystem's behavior ([tests](../../crates/tiny-core/src/clean/protection.rs)).
- **The CLI obeys the rules and holds the store's lock.** `sift clean`
  ([`execute.rs`](../../crates/tiny-core/src/clean/execute.rs)) and `sift uninstall`
  ([`uninstall.rs`](../../crates/tiny-core/src/uninstall.rs)) take the exclusive lease before
  acting, so an unreadable store stops them and a running app Clean makes them fail as busy.
- **An unreadable store is not an empty one.** Do not "repair" it by writing empty rules: moving,
  saving and removing stay blocked until the original settings read again
  ([clean](clean.md#desktop-persistent-protection)).
- **Deleting the whole store looks like first use** to a session that never read it, and the
  lock can exist before the first rule is saved.

## Running locally

- **Real runs touch real data.** Only `--dry-run` and validation errors are side-effect free, so
  [`clean_smoke.rs`](../../crates/tiny/tests/clean_smoke.rs) is limited to those.
- **The dry-run smoke test is slow on a populated home folder**: it walks every
  category on the real disk ([smoke test](../../crates/tiny/tests/clean_smoke.rs)).
- **The first Finder action prompts for Automation access**: a CLI move, an uninstall or Leftovers
  move or the app's Empty Trash. After a denial the CLI fails every path and carries on; uninstall recognises
  error -1743 and stops with `AutomationDenied`; Clean only fails its Trash row
  ([`finder_trash.rs`](../../crates/tiny-core/src/clean/finder_trash.rs)), since its moves never
  ask Finder ([`native_trash.rs`](../../crates/tiny-core/src/clean/native_trash.rs)). Grant access
  in System Settings → Privacy & Security → Automation.
- **Clean's moves have no Put Back.** `NSFileManager trashItemAtURL` moves without telling Finder
  where an item came from. In a development or canary build TinySift puts it back itself
  ([Put Back](clean.md#put-back)); otherwise drag it out of the Trash. The native-move test that touches
  the real Trash is `#[ignore]`d; run it by hand with `--ignored`.
- **The port smoke test is macOS-only and needs `/usr/sbin/lsof`.** It skips without
  `python3` ([`processes_smoke.rs`](../../crates/tiny/tests/processes_smoke.rs)); the
  platform-independent port fixture tests run everywhere.

## Code layout

- **The CLI's clean and scan modules are mostly shims**: files such as
  [`render/clean/types.rs`](../../crates/tiny/src/render/clean/types.rs) and
  [`render/scan/walker.rs`](../../crates/tiny/src/render/scan/walker.rs) only re-export
  `tiny-core`, where the logic belongs.

## Storage scan

- **Totals are deliberately not "everything under the path".** A multi-link file counts once per
  scan, and another volume is never entered, so a size can be smaller than `du`. On macOS `/`
  and `/System/Volumes/Data` share one `st_dev`; the device check alone would count the data
  volume twice, so [`space_lens.rs`](../../crates/tiny-core/src/space_lens.rs) skips that path
  from every root above it (`/`, `/System`, `/System/Volumes`), not only from `/`. Foreign
  mounts are counted in `other_volume_count`, never marked unreadable.
- **A folder's files can share their blocks.** Chrome keeps APFS clones of its own app under
  `/private/var/folders`: summing allocated blocks read 28.4 GB there, and `/private/var` 50.4 GB
  against the disk breakdown's 13.9 GB. The walk counts a clone family once per scan and a partly
  shared file by its private size, as [the breakdown](#disk-breakdown) does. The two can still
  differ: a family with a member outside the folder counts in the folder's own scan, while the
  breakdown files it under the first group that holds a member. Blocks two edited clones still
  share count in neither, so such a total can be low.
- **Three different "not fully measured" signals.** `unreadable` (a read failed) and
  `depth_limited` (a folder past the depth limit was not walked) both make `bytes` a lower
  bound and set `incomplete`; `omitted_*` only hides entries that are still in the totals.
  An entry that vanishes mid-scan is ignored, not reported.

## Disk breakdown

- **Use one measurement throughout Storage's summary.** The report carries its own capacity. A fresh capacity sample
  is useful before a measurement and during a walk. Mixing it with saved group sizes can make the summary contradict
  the bar. [Startup disk sheet](../../macos/Sources/Tiny/BoardDiskSheetModel.swift)
- **Lists use the shared table scroll.** [The scroll check](../../scripts/check-scroll-views.py) caps direct uses of
  `ScrollView` per file. Put a new list through the shared table so it gets keyboard scrolling and lazy rows.

- **`statfs` does not give an APFS volume's own used space.** Every volume of a container reports the
  container's size in `f_blocks` and its free space in both `f_bavail` and `f_bfree`, so
  `f_blocks - f_bfree` is the container's use, the same for each volume.
  [`volumes.rs`](../../crates/tiny-core/src/disk_breakdown/volumes.rs) reads each volume's
  `ATTR_VOL_SPACEUSED` instead, the figure `df` and `diskutil apfs list` show.
- **One volume can be mounted twice.** While a macOS update waits, the system volume is at `/` (its snapshot, `disk3s1s1`)
  and at `/System/Volumes/Update/mnt1` (`disk3s1`), and both report the whole volume's use.
  [`other_volumes`](../../crates/tiny-core/src/disk_breakdown/volumes.rs) counts a volume once, by its device's slice.
- **`EPERM` means Full Disk Access only inside the home.** Outside it (`/.Spotlight-V100`,
  `/Library/Application Support/com.apple.TCC`) the refusal is System Integrity Protection, which
  Full Disk Access does not lift; [`walk.rs`](../../crates/tiny-core/src/disk_breakdown/walk.rs) files
  those under `Refusal::System` so the app never promises that granting access will measure them.
- **Private bytes summed over a volume lose clone families.** A full clone's private size is 0 in
  every member, so summing `private_size` over the whole volume would drop the family's blocks. The
  walk counts a full clone family, and a hard-linked inode, once at the end, in the first group of
  `DiskGroup::ALL` that holds a member.

## Process readings

- **`proc_pid_rusage` times are Mach ticks, not nanoseconds.** `ri_user_time`,
  `ri_system_time` and their `ri_child_*` sums count Mach absolute-time units: 1 ns on Intel,
  125/3 ns on Apple silicon, so a raw read is 41 times too small there.
  [`footprint.rs`](../../crates/tiny-core/src/processes/footprint.rs) converts through
  `mach_timebase_info`; its macOS tests compare a busy child against `ps -o time=` and the
  child's own `getrusage`.
- **The responsible process comes from private API.** `responsibility_get_pid_responsible_for_pid`
  is not in any public header; [`responsible.rs`](../../crates/tiny-core/src/processes/responsible.rs)
  looks it up with `dlsym` once and answers `None` when a future macOS drops it, as it does for
  `-1` (some processes answer it, for example one of two `VTDecoderXPCService`s on 2026-11-11).
  Every caller keeps a fallback: the app groups by the parent chain when the field is `None`.

## Login items

- **`launchctl` exit codes are ambiguous.** `bootstrap` of a disabled and of an already-loaded label
  both exit 5, `bootout` of a label that is not loaded exits 3, `print` of an unknown one 113. Every
  change reads `print` and `print-disabled` before and after and reports that state
  ([`actions.rs`](../../crates/tiny-core/src/login_items/actions.rs)).
- **`launchctl enable` leaves a permanent `=> enabled` override** that only root can clear, so
  overrides are read with both values. A removed app's stays for good, so one with no plist, no loaded job and no installed or running app is not
  listed ([`discover.rs`](../../crates/tiny-core/src/login_items/discover.rs)). The real-launchd test is `#[ignore]`d for that reason
  ([`tests.rs`](../../crates/tiny-core/src/login_items/tests.rs)).
- **`sfltool dumpbtm` can raise an administrator prompt**; nothing in core runs it.
- **`codesign` takes up to 0.6 s per program** and passes `/bin/sh` or `python3` whatever script they
  run: the check runs after the first paint, cached by path and modification time, and judges an
  interpreter's script ([`deny.rs`](../../crates/tiny-core/src/login_items/deny.rs)).
- **Checking an item's signature opens its program**, so an item in Documents, Desktop, Downloads, a cloud folder or `/Volumes` made
  macOS ask for that folder right after launch, in TinySift's name. The app's read lists such an item as
  `deferred` and does not open it; it gets no verdict until the person opens the Login Items sheet
  ([`guarded.rs`](../../crates/tiny-core/src/login_items/guarded.rs)).
- **`LSSharedFileList` is deprecated.** Its loss only locks the Open at Login switches. Insert after the
  last real item: the "last" constant crashes some callers
  ([`cf.rs`](../../crates/tiny-core/src/login_items/cf.rs)).

## Native integration

Bindings and the linked archive must come from the same core revision.
Use [build-ffi.sh](../../scripts/build-ffi.sh); its archive excludes bindgen and test hooks.
