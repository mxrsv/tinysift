# Desktop app architecture

> For maintainers. Using TinySift? See [Desktop](../user/desktop.md).

The SwiftUI app in [`macos/`](../../macos/Package.swift) draws and integrates with macOS; the
[Rust workspace](overview.md) in this repository owns engine, CLI and UniFFI consent/session
behavior. They link in-process; there is no engine service.

The [bridge wrapper](../../scripts/build-tiny-ffi.sh) builds the static archive from this
checkout's `crates/` and regenerates the Swift bindings beside it. Generated Swift and the
static archive must always come from the same build; a distribution build runs from a clean
detached worktree at the release commit ([release guide](../operations/release.md)).

Swift owns presentation and native integration; the [Engine actor](../../macos/Sources/TinyEngine/Engine.swift)
serializes work off the main actor. Preserve process PID/start-time identity through lists,
detail and actions. App-row Quit is Swift-owned, while per-PID actions and cleanup go through Rust.

## Desktop app

The SwiftUI app's [screens](../../macos/Sources/Tiny/AppState.swift) sit in two sidebar sections
([`NavigationSections`](../../macos/Sources/Tiny/NavigationSections.swift)): MONITOR (Overview, CPU, Memory, Agents) and CLEAN
(Smart Clean, Large Files, Browsers, Applications, Storage Explorer). Since the 0.9.0 cut-over (2026-11-18) Overview, CPU, Memory,
Applications, Storage Explorer, Large Files and Browsers each draw their new-look page
([`NewLookPageView`](../../macos/Sources/Tiny/NewLookPageView.swift)); Smart Clean draws its own page through `CleanFlowScreen`,
and Agents its board. The 0.5.1 pages are deleted; the three per-screen Clean screens (Caches & Logs, Developer, Files & Trash)
are deleted too. Opening an app's row on Overview, CPU or Memory lays its
[panel](../../macos/Sources/Tiny/StatsDetailPanel.swift) over the page's right with facts, Quit, Force Quit and the member
processes. Development builds also list a [Docker page](../user/desktop.md#docker)
([`LookDockerPage`](../../macos/Sources/Tiny/LookDockerPage.swift), switch `DockerPageSwitch`). Severity (warning and critical) is computed in [`Severity.swift`](../../macos/Sources/Tiny/Severity.swift).

Every build opens the main window landscape: 1024 × 640 minimum, 1440 × 850 default, no width cap. The portrait size policy
(spec 2026-12-08-overview-dashboard D10: 880 × 920, never under 740 × 600, a dragged or zoomed width stopping at 1120 pt) is built
but off in every build (`WindowPolicySwitch`, D16) until every page passes at 740 and 880 pt wide.
[`WindowPolicy`](../../macos/Sources/Tiny/WindowPolicy.swift) holds its arithmetic and
[`MainWindowSizing`](../../macos/Sources/Tiny/MainWindowSizing.swift) applies it when on: a frame saved before the current
`WindowPolicy.version` is dropped once (`windowPolicyVersion` in UserDefaults), and the window re-fits when it moves to another
display. The numbers live in `WindowLayout` ([`Theme.swift`](../../macos/Sources/Tiny/Theme.swift)); scene renders that read
`ProcessesView.default*` draw 1440 × 850, and the `-1024` suffix means the minimum, 1024 × 640.

Overview draws the card dashboard ([`LookOverviewDashboard`](../../macos/Sources/Tiny/LookOverviewDashboard.swift),
logic in [`OverviewDashboardModel`](../../macos/Sources/Tiny/OverviewDashboardModel.swift)): Monitor, Smart Clean, Disk map, Caches and
tools, Your files, Startup disk and Agent sessions. Every figure comes from Smart Clean's own results and the Storage scan, never
recomputed on the page; Smart Clean's lead figure is the one its round button shows. Before this session scans, the Disk map and the
two Clean lists draw the last scan's kept cards with its age while it is under seven days old (`CleanLastScan.cards`,
[`OverviewDiskMapModel.source`](../../macos/Sources/Tiny/OverviewDiskMapModel.swift)), so the map's blue still adds up to the kept figure;
never scanned, older, or kept without cards, the map is a muted preview of fixed category blocks (no figure, no blue) under one Scan, the
Smart Clean card's own. A map block answers a click
and ticks nothing: a block of this session's card opens Smart Clean with that card's Review open, or the card's own page as its Smart
Clean row does (`Browser Caches` opens Browsers); `N more`, the hatched block, the empty state and a kept map open Smart Clean
([`OverviewDiskMapModel.click`](../../macos/Sources/Tiny/OverviewDiskMapModel.swift), `AppState.openCleanReview(card:)`). The page is one column under 600 pt of content width, and its content is capped at the width of a 1120 pt window.

The app links `tiny-core` in-process through
`tiny-ffi` and is built locally as the ad-hoc signed `TinySift Dev.app` by
[`build-native-app.sh`](../../scripts/build-native-app.sh); releases follow the
[release guide](../operations/release.md).

Two reads at two paces ([`AppState.tick`](../../macos/Sources/Tiny/AppState.swift), SP96): every tick of **Update readings
every** reads the machine's totals alone (core's `machine_usage`, no process walk) into `systemUsage`; once 25 s have passed since
the last process read (`ResourceSeries.sampleInterval`), the tick reads the full list instead. The groups, the history, the
culprits and the streaks move only with the list, so every pace-derived rule (the gap, the capacity, the culprit tolerance) is
relative to 25 s. A process's CPU is its average since the previous list read; a fresh session reads the list twice more 0.25 s
apart until core has measured CPU. The totals share core's `MachineSampler` with the background record, so a record sample taken
while the window is open averages the seconds since the window's last tick rather than the full 10 s. A hidden window restarts the
over-one-core streaks outright, since 25 s reads would otherwise bridge a short hide.

The open detail panel reads its own PIDs ([`AppStateDetailPanel`](../../macos/Sources/Tiny/AppStateDetailPanel.swift)): on each
totals-only tick, `process_list_for` (`ProcessEngine.listFor`) reads the members of the group that holds the bound process, so the
panel's figures move at the readings' pace while the grid beside it moves every 25 s. Membership changes only on a list read. Core
measures a PID from its third consecutive read, so until then (about 4 s at the 2 s pace) the panel keeps the full read's figure;
`applyDetailReads` takes only `cpuMeasured` rows.

CPU's category legend and RAM's `Where it went` share one split ([`StatsSplit`](../../macos/Sources/Tiny/StatsCategories.swift)): the
parts read from the list are scaled to the list's own total, then every share is scaled by the live verdict over that total.
Because the list and the verdict are read at different moments, this is what makes the shares add up to the verdict and keeps any
of them from going negative; what no tile reads lands in macOS.

The CPU and RAM screens split work along the usual line. `tiny-core`'s sampler reads the
whole-machine values (per-core CPU, load, swap, memory pressure); the CLI's
JSON output does not carry them. History is Swift-only. The 1-hour and 6-hour charts read
[`MachineRecord`](../../macos/Sources/Tiny/MachineRecord.swift): six hours of whole-machine readings, one about every 10 s,
which `MachineRecorder` keeps in memory whether a window is open or not, until Quit. `AppState` also records each real sample
into [`ResourceHistory`](../../macos/Sources/Tiny/ResourceHistory.swift) for five minutes,
skips failed refreshes, and stores a missing reading as a gap, so nothing is
interpolated or backfilled. Sampling stops while no window is visible or the Mac sleeps; the first
sample after it is discarded because its CPU would average the pause, and when the pause broke
the line (over three process reads, 75 s) the next sample restarts every series, so no chart shows an old run, a gap
and a lone dot from a moment the window flashed up.
Smoothing is display-only: the 0.5.1 CPU and RAM hero draws 6-second means
(`bucketedRuns`), except that a run too short to fill two buckets is drawn raw so it never
vanishes. Peak, Avg, Change and every shown value read the raw samples, so Peak can sit above a smoothed line. A chart states
its real span, rounded down with one sample interval of tolerance (`ResourceFormat.span`, so a pruned full
window of 298 to 300 s reads "5 min" and 270 s reads "4 min"), never the nominal five minutes. Memory
pressure comes from a macOS sysctl and is `None` on every other platform and for any level the
mapping does not know.

Processes become app groups in [`AppGroups.make`](../../macos/Sources/Tiny/AppGroups.swift), the one grouping every
page, history series, streak and popover reads. A process with no bundle of its own first joins the app its responsible
process seeds, matched by PID, start time and owner (core's `responsible_pid`, private macOS API, `None` when macOS gives
no answer); otherwise the parent chain decides, as it always did, and nested helper bundles keep their outer app. Groups
without a bundle that share a name and an owner then fold into one group with a count, keyed `folded:<name>` so it keeps
its id while workers come and go; a selected group that folds or unfolds follows its own processes by PID and start time.
App Quit still targets only the outer bundle's running app, so a joined helper is never signalled. Each group carries one
mark (`AppGroup.mark`) and kind: an app, a system app under `/System/Library/CoreServices` or `/System/Applications`
(tagged `macOS`), a command-line tool tagged by its first folder under home, or unknown. A group with no bundle has no icon,
so its mark is a symbol chosen by the category its row is filed under (`StatsCategory.of`): a gear for a macOS service, a
command line for a tool and for anything else.

Every number the screens print goes through
[`ResourceFormat`](../../macos/Sources/Tiny/ResourceFormat.swift), so it follows the user's locale
from one place. A percentage is the locale's decimal plus a plain "%", not the `.percent` style,
which spaces it in some locales; a view must not format a number itself, or a percentage and a
size can end up with different decimal marks. `bytes` uses `ByteCountFormatter`, which cannot be
pinned to a locale, so tests pin the percent side and compare both against the machine's mark.

The app follows the system's light or dark appearance. Every colour is an adaptive token in
[`Palette.swift`](../../macos/Sources/Tiny/Palette.swift) (`Theme.adaptive`), built on the
[design language](../../DESIGN.md#colour); a view never carries its own hex value, so one
view reads correctly in both appearances.
