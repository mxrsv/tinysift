# Desktop app

TinySift is the native Mac app (a local build is named TinySift Dev). Its [sidebar](../../macos/Sources/Tiny/SidebarSections.swift) has two
[sections](../../macos/Sources/Tiny/NavigationSections.swift): **MONITOR** (Overview, CPU, RAM and Agents) and **CLEAN** (Smart
Clean, Large Files, Browsers and Storage; Duplicates, Projects and Login Items: see [Duplicates](#duplicates), [Projects](#projects) and [Login Items](#login-items)). Every row is alike, the open one highlighted. Once a current reading is in,
a row shows a short [value](../../macos/Sources/Tiny/AppStateSidebar.swift): CPU its load, RAM the memory pressure (**Normal**,
**Warning** or **Critical**), Agents how many sessions run, Storage the free space on the startup disk, Smart Clean what it can free, Large Files, Duplicates, Projects and Browsers the total their last scan found (kept for 7 days, blank until a page has been scanned) and Login Items how many items it lists. A dot on CPU, RAM or Storage means that reading is not normal
(yellow warning, red critical). While Smart Clean, Large Files, Duplicates, Projects, Browsers or Storage scans or cleans, its row shows a
spinner ([marks](../../macos/Sources/Tiny/AppStateJobs.swift)); when that work fails while another page is open, Smart Clean, Large Files,
Duplicates and Storage (with Applications) keep an orange triangle on the row until you open the page. Choosing a row never scans. **Search** (⌘F) above the rows opens one search over apps,
sessions and pages. A **Settings** button (⌘,) at the foot of the sidebar opens [Settings](#settings)
([button](../../macos/Sources/Tiny/SidebarRail.swift)). The sidebar sits on the window's shell (a solid dark grey), and the screen is one rounded panel
inset on it.
The sidebar opens 240 pt wide; drag its right edge to set it between 180 and 320 pt. The app remembers
the width without enlarging the window. The [window](../../macos/Sources/Tiny/ProcessesView.swift)
can shrink to 1024×640 pt: navigation keeps its labels, content stacks when narrow, and longer lists
scroll. What it reads stays on your Mac, apart from one number per Clean (see **Add to the total cleaned on
tinysift.app** under Settings), and removing files requires confirmation. TinySift is free and open source under GPL-3.0-only: every screen, Clean, Large Files, Browsers, Storage and Uninstall work with no trial or license key.

## Build

You need macOS 14 or later, Swift 6.2 or newer, the Xcode Command Line Tools and Rust 1.91 or newer; the
app is built and tested on Apple Silicon. From the repository root:

```bash
scripts/build-native-app.sh
open "macos/.build/TinySift Dev.app"
```

The script builds and signs `TinySift Dev.app` for this Mac without installing it; copy it into
`/Applications` to keep it.

## Updates

In a build configured for updates, choose **Check for Updates…** from the application menu or
[Settings → Updates](../../macos/Sources/Tiny/SettingsView.swift).
[Sparkle](../../macos/Sources/Tiny/AppUpdater.swift) shows the available version and handles
downloading and installation after you confirm. It asks permission for automatic checks;
installing an update still requires your confirmation. Default source builds have no update
feed, so Settings says **Updates unavailable in this build** and disables its update controls.
**Automatically check for updates** uses Sparkle's saved preference. Turning it off still allows
a manual check, and opening Settings never starts a check or changes that preference.

The sidebar's foot shows where updates stand ([rail](../../macos/Sources/Tiny/SidebarRail.swift)): a blue box with an arrow
while an update waits (it opens Sparkle's window; the menu bar's right-click item then reads **Install Update 0.8.0…**), and a
grey box with a green check once a check found nothing newer. Clicking the check checks again in place, with a small spinner and
no window; if that check fails, the box shows an orange triangle and a click retries. Nothing shows before any check, after
**Skip This Version**, or in a build without a feed. A check Sparkle schedules shows its window only while TinySift is frontmost;
in the background only the box appears.

If cleanup or another action is still running, TinySift refuses to quit for installation.
Wait for the operation to finish, then retry. Updating replaces the app bundle; your
[Always keep rules](../../crates/tiny-core/src/clean/protection_store.rs) remain outside it.

## Settings

**TinySift → Settings…** (⌘,) opens one [native Settings window](../../macos/Sources/Tiny/SettingsView.swift) on **General**.
Its [sidebar](../../macos/Sources/Tiny/SettingsSections.swift) lists nine sections in this order: **General**, **Menu Bar**,
**Monitor**, **Alerts**, **Agents**, **Clean**, **Permissions**, **Updates** and **About & Support**. A button elsewhere in the app that needs a section (a permission guide or a
failed login item) opens the window on that section. Opening it does not scan, clean, request macOS authorization or check
for updates. A change applies at once, in the window, the popover and the menu bar, and is kept on this Mac
([settings store](../../macos/Sources/Tiny/AppSettings.swift)); an update never changes a value you set. Each page scrolls at
smaller window sizes.

- [**General**](../../macos/Sources/Tiny/GeneralSettingsView.swift) has **Open at login**, off until you turn it on, showing what
  macOS reports (when macOS waits for your approval, **Open Login Items** goes there). **Open in the menu bar only at login** is on
  by default and works only while **Open at login** is on: when macOS starts TinySift at login, no window opens and no Dock icon
  shows, and the menu bar item is there ([launch rule](../../macos/Sources/Tiny/LaunchPresentation.swift)); started by hand,
  TinySift opens its window. Since 0.9.0 TinySift is dark-only: every window, the popover, sheets and dialogs draw dark
  ([window appearance](../../macos/Sources/Tiny/WindowAppearance.swift)), and the menu bar item keeps following the menu bar.
  **Global shortcut** is none until you set it: **Record Shortcut** takes the next combination that holds Command, Control or
  Option, Escape leaves it as it was and Delete clears it; a **×** beside a recorded shortcut clears it with the pointer. From any app the shortcut shows the popover and, pressed again, hides it
  ([registration](../../macos/Sources/Tiny/CarbonHotKey.swift)). A combination macOS or another app already uses is not saved, and the
  row says so in words.
  On macOS 26 and later a **Window** group adds **Look** (**Default** or **Liquid Glass**) and **Welcome page** with **Show**,
  which opens the welcome page again.
  **Reset all settings** with **Reset…** asks first, then returns **Open in the menu bar only at
  login**, the menu bar item's style and readings, the sidebar pages, the global shortcut, the update
  rate, the network unit, the alerts, the agent switches, Clean's idle days and **Scan automatically** to their defaults. Your
  Kept paths, permissions, **Open at login**, the look (macOS 26 and later), **Use Trash for rebuilt items**, **Add to the total cleaned on
  tinysift.app**, **Claude Code limits**, **Ask Anthropic for Claude Code limits** (development and canary builds) and update checks
  stay as they are.
- [**Menu Bar**](../../macos/Sources/Tiny/MenuBarSettingsView.swift) is one column, with a **Preview** pinned under the title that
  draws the menu bar item as the menu bar will show it, live, and follows every change below at once.
  **Show** picks the item's style from two picture cards: **Logo** (the default) and **Numbers** (the readings, no logo; a Mac
  that had chosen the earlier **Numbers & Graphs** shows **Numbers**). **Readings** has seven rows, all off by default: **CPU**, **RAM**,
  **Network**, **Free disk**, **Agent limit**, **Battery** (on a Mac that has one) and **Thermal**, each showing its value now. At
  most two are on (**n of 2** beside the title): with two on, the other switches dim until you switch one off. While the style is
  **Logo** the rows are dimmed and keep their choices; with **Numbers** the last reading left on cannot be switched off, and
  choosing it with none on turns on the first two rows. The item draws the readings in the rows' order. Drag a row anywhere on
  its card, except the switch and **⋯**, and the others slide aside to show where it lands (without sliding under Reduce Motion);
  a row's **⋯** moves it one place with **Move Up** or **Move Down**, for the keyboard, VoiceOver and anyone who does not drag.
- [**Monitor**](../../macos/Sources/Tiny/MonitorSettingsView.swift) has **Update readings every** (**1 s**, **2 s** or **5 s**,
  **2 s** by default), **Network speed** (**MB/s**, the default, or **Mbps**) and **Sidebar pages**, a switch for each page the
  sidebar lists except Overview and Smart Clean. A page switched off leaves the sidebar and the search at once; whatever else opens
  it, such as a click on the popover's CPU column, still does, and if it is on screen the window shows Overview
  ([sidebar](../../macos/Sources/Tiny/AppStateSidebar.swift)).
- [**Alerts**](../../macos/Sources/Tiny/AlertsSettingsView.swift) has one row per alert, each with a **Notify** switch and, where
  it has a number, **Alert at**: **Startup disk almost full**, **Agent limit running low**, **CPU maxed out for 5 minutes**,
  **Memory pressure critical**, **Mac is hot and slowing down**, **Agent limit runs out before reset** and **Scheduled scan found
  space**, whose level and switch sit on **Scan automatically** under [Smart Clean](#smart-clean) (its row says **Set on Smart Clean**). Each sends one macOS notification per episode; while macOS has notifications
  turned off for TinySift the page says so and opens System Settings. In development and canary builds only, every alert also
  drops a small dark toast under TinySift's menu bar item once per episode, whatever its **Notify** says, and once more if it gets
  worse (a Mac from Serious to Critical, a limit to 0%). It names the alert and its figure, goes after 6 seconds (it waits while the
  pointer is on it), and a click opens that reading: the startup disk, CPU, Memory, Agents' limits or Smart Clean's review. A
  toast that comes while the popover is open is skipped; one that comes while the screen is locked or the menu bar hidden shows
  when you are back. **Show alerts under the menu bar item**, above the rows, turns every toast off
  ([toasts](../../macos/Sources/Tiny/MenuBarToast.swift)). Those builds also drop the item's drive icon: the disk's toast says it.
- [**Agents**](../../macos/Sources/Tiny/AgentsSettingsView.swift) has a switch for **Claude Code**, **Codex**, **Antigravity** (the
  `agy` command line) and **OpenCode**, all on. A tool
  switched off has no sessions, limit tile or logo on any screen or in the popover, and its limit source is no longer read; its
  processes are listed like any other process. With all off, Agents says so in one line with **Agents settings…**. **Claude Code
  limits** is the switch behind the tile's **Show Claude limits** and **Turn off**: on, it adds a step to Claude Code's status line;
  off, it removes the step and restores yours. It shows what is installed, and is disabled where Claude Code is not set up.
  The status line runs only while Claude Code is open in a terminal, so the app also asks Anthropic for the same figures
  Claude Code's `/usage` shows, with Claude Code's own sign-in, at most every 3 minutes
  ([client](../../macos/Sources/Tiny/ClaudeUsage.swift)); the newer of the two is shown, and with the server's figures the tile
  needs no **Show Claude limits**. In development and canary builds, where the widget board is on, **Ask Anthropic for Claude Code
  limits** (on by default) turns that request off: off, the app reads no token and sends nothing, and Claude's limit comes from the
  status-line step alone ([setting](../../macos/Sources/Tiny/AgentsSettingsView.swift)). The board's and the popover's Claude limit
  tile show only in those builds. Codex's limits come from the end of its newest session log, archived ones included.
- [**Clean**](../../macos/Sources/Tiny/CleanSettingsView.swift) has **Build output is idle after** (**7 days**, **14 days** or
  **30 days**, 7 by default), **Use Trash for rebuilt items** and [**Kept paths**](#kept-paths). The number is how many days
  without edits, commits or uncommitted changes make a project's build output idle: a project is in use up to and including that
  many days. Choosing another number discards the results you have and the last-scan figure, because both were sorted by the old
  one: Smart Clean asks for a new scan before it cleans anything. **Use Trash for rebuilt items** is off by default; on, caches and
  project build output go to the Trash instead of being deleted for good, and a scan selects only what goes to the Trash. Off, a
  `~/Library/Caches` folder no installed app or known tool claims still goes to the Trash, as do Hugging Face and LM Studio models:
  nothing makes them again by itself. Emptying the Trash, a tool's prune or removal (Homebrew, rustup), system simulator caches and
  simulator-runtime removal stay permanent. Changing the switch never
  changes what is selected or starts cleanup. The idle-days and Trash rows are off while a scan, a
  clean or another action runs. **Add to the total cleaned on tinysift.app** is on by default: after each Clean, a release
  build sends the space that Clean freed for good, as one number with nothing else, and the home page shows the total
  ([reporter](../../macos/Sources/Tiny/CleanStatsReporter.swift)). What moved to the Trash and a figure that is only an upper
  bound are not sent; development builds never send.
- **Permissions** shows existing observations; **Updates** shows the installed version and updater controls; **About & Support**
  opens the User Guide, Privacy Policy or problem-report form only when requested. **Star** stars TinySift's GitHub
  repository with your account when the GitHub CLI (`gh`) is installed and signed in; the app never reads or keeps the
  sign-in. Without it, or when it fails, the repository page opens in your browser. Nothing runs until you click.
  A Smart Clean that frees space with no warning under the figure also offers it under the figure; once you press **Star** or **✕** it is
  not offered again ([star](../../macos/Sources/Tiny/GitHubStar.swift)). The app's name, version and build sit at the
  foot of the Settings sidebar; a missing one is explicitly unavailable.

**Manage Rules…** opens the existing Kept paths dialog across the Settings window; its **Remove Rule** action changes protection,
not the files.

## Menu bar

The item shows the TinySift logo, with an orange dot on its corner when the startup disk is almost full. In Settings › Menu Bar you
can instead show up to two readings in the bar (CPU, RAM, Network, Free disk, Agent limit, Battery or Thermal), each on one line: the
icon its page has in the sidebar (a chip for CPU, a memory stick for RAM, a drive for Free disk, a battery filled to its charge, a
thermometer), or the agent tool's logo, then the value; Network shows its download over its upload. A value turns orange or red,
with a dot on its icon's corner, only at the level its page marks as warning or critical. When the startup disk is almost full and
Free disk is not shown, a drive icon with an orange dot appears before the readings. A
reading with no measurement shows a dash. Hover the item for a tooltip naming each reading. Everything below, the popover and the right-click menu, works the same in
every style.

Click the item for the [popover](../../macos/Sources/Tiny/MenuBarBoardFrame.swift): a small board, 470 pt wide and as tall as its
content, up to 660 pt, or the screen's visible height less 34 pt where that is shorter. Its figures come from the same readings as
the window's. Top to bottom:

- **TinySift**, a search field and a gear that opens Settings. Typed text replaces the tiles and the list with matches, apps first and then
  lone processes; a result's **Details** opens it on CPU, and its **Quit** asks in the window first.
- One dark strip of tiles in three rows:
  - **Smart Clean**: what the last scan found and how old it is, or "No cleanup scan yet". The tile opens Smart Clean's Review and
    never starts a scan.
  - **CPU** (share of the whole Mac and the busy cores), **Memory** (share used) and **Startup disk** (free space, with a dot for
    every 2% used). CPU and Memory open their pages; the disk opens Storage.
  - The agents: an agent limit with the share left, then the live sessions by CPU; when they do not fit, a **More** tile counts
    the rest. With none, "No agents running".

  A reading at warning or critical shows its figure in orange or red with a small triangle after its name.
- **Top apps**: up to five apps, busiest first, each with its CPU as a share of the whole Mac (15% is 15% of every core together,
  not of one) and its memory. A row opens that app on CPU. A shorter popover shows fewer rows.
- A footer: a green **Normal**, or the worst warning in words, such as "Startup disk getting full", "CPU busy" or "Codex limit
  low", orange or red as it is a warning or critical; then **Open TinySift**. The words are not a button.

Nothing in the popover scans, ends or cleans: tiles, rows and buttons only open the window, and the one thing that acts is a search
result's **Quit**, after the window's confirmation. The popover has no Network or Battery surface.

Right-click or Control-click the logo for a [menu](../../macos/Sources/Tiny/MenuBarMenu.swift): **Open TinySift**,
**Smart Clean…** (opens Smart Clean without scanning), **Settings…**, **Open at Login**, **Check for Updates…**, **Report a
Problem…** and **Quit TinySift**. It works while the window is closed.

## Overview, CPU and RAM

TinySift draws dark whatever your Mac's Light or Dark setting. Switching screens keeps your search and tab. Opening Smart Clean or Storage does not
start a scan. Every table in the window (Top Processes, CPU, RAM, Applications, Smart Clean's results, Login Items, Duplicates) lists all its rows and
scrolls inside its card; none stops at **N more**
([shared scroll](../../macos/Sources/Tiny/LookTable.swift)). The live readings (the Mac's CPU, memory, swap and network) refresh every 2 seconds by default, or every second or 5 seconds as
**Update readings every** in Settings › Monitor says ([rate](../../macos/Sources/Tiny/MonitorSettingsView.swift)); the list of apps
and processes, and the charts and times drawn from it, refresh every 25 seconds
([pace](../../macos/Sources/Tiny/ResourceHistory.swift)), and at once when CPU or RAM opens, a Quit or Force Quit finishes, or you
select a process. Both run while the window is visible or the menu bar popover is open.
While the window is hidden, minimized or fully covered, or the Mac sleeps, those reads stop. A
[background record](../../macos/Sources/Tiny/MachineRecorder.swift) of the whole Mac is read about every 10 seconds whether a window is
open or not, and stops only while the Mac sleeps; Overview's charts and totals come from it. When the window
comes back after more than a few seconds, the charts start again from that moment instead of showing the
pause as a gap.

Every reading draws its data in one blue, so orange and red stand out: they always mean a state. CPU turns orange at
**High load** (70% or more of the Mac) and red at **Maxed out** (90% or more); RAM at macOS's **Pressure warning** and
**Pressure critical**; Disk at **Getting full** (85% used) and **Almost full** (95%). A label beside the figure says so; Overview's
Storage block shows the disk's state as an icon and the colour of its used figure. The battery turns red only when macOS reports it
low. CPU's last-hour band stays blue. A section's name (**Suspects**, **Others**, **Using the most**) sits in a grey label. Agent tools are told apart by
their logos, each in its own colours (the ChatGPT logo for Codex); their limit bars are blue too, and red when 10% or less is left. A limit's figure reads **62%**: it is the
share left, as the bar shows and VoiceOver says.

### Overview

[Overview](../../macos/Sources/Tiny/LookOverviewPage.swift) is one page under a toolbar, in
[three columns](../../macos/Sources/Tiny/LookOverviewContent.swift). Top row: **CPU**, **Memory** and **Disk** as three
[tiles](../../macos/Sources/Tiny/LookOverviewTiles.swift); the Disk tile carries the warning when the startup disk is getting full and opens Storage. Below: **Top Processes** on the left, **Cleanup** and **Active Agents** on the right. There is no Network or Battery lane. When the window is too short the page scrolls.

- The toolbar holds the page's [status](../../macos/Sources/Tiny/LookOverviewStatus.swift) after **Overview**, the range
  control (**15m**, **1h**, **6h**, **24h**, with **Since HH:MM** beside it while the record is shorter than the range) and a
  **⋯** menu with **Open in Activity Monitor** and **Monitor Settings…**. With nothing to report the status reads **Nothing needs
  you**; before the first sample, **Collecting data…**; when the Mac cannot be read, **Readings unavailable**. Otherwise it shows
  the worst of what [needs attention](../../macos/Sources/Tiny/AttentionRules.swift), and clicking it runs that line's action;
  further lines are only counted as **· +N more**, never listed. The lines are: **Your Mac is hot** when macOS reports it hot (opens
  CPU), then CPU, Memory or Startup disk at critical, an agent limit with 10% or less left (opens Agents on its limits), the same
  readings at warning, and any app or agent session that has used one core or more for 5 minutes without a break while the window
  was visible (opens it). CPU's line opens CPU, Memory's RAM, and the disk's opens Smart Clean and starts its scan.
- **CPU** and **Memory** each draw a line over the picked range with the figure now beside the name; a reading that is not
  normal keeps the line's colour and shows its state on the figure and the icon. Click a lane to open CPU or RAM. The time labels
  under them name the span the lines really cover, ending at **Now**.
- **Top Processes** ranks apps, agent sessions and processes by **CPU**, with **Memory** beside it, and the process count in its
  head. Tabs filter it by **All**, **Apps**, **Agents** and **macOS** (plus **Tools** and **Other** when there are such rows).
  It lists every row and scrolls inside its card, as CPU and Memory do. A figure ending in `+` (`34%+`) is a floor,
  because some of that app's processes could not be read. Clicking a row opens its detail panel (an agent session opens its
  session panel); the table's **⋯** has **View Details** and **Reveal in Finder**. There is no Quit in the list: drag a row to
  **Drop to quit**, or quit from its panel.
- **Disk** ([tile](../../macos/Sources/Tiny/LookOverviewTiles.swift)) shows the startup disk's total, the used figure with
  its share, and a bar of **Apps**, **System**, **Files** and **Free** with a legend; until Apps and System are read the bar is
  only used and free. The disk's state shows as an icon beside the name and the colour of the used figure.
- **Cleanup** ([card](../../macos/Sources/Tiny/LookOverviewCards.swift)) only shows: the total Smart Clean found, its ticked
  categories biggest first (more than four become the three biggest and one **+N more** row), or the scan's state (**Not scanned
  yet**, **Scanning…**, **Nothing to clean**, **Nothing selected**). **Review in Smart Clean** opens Smart Clean; the card has no
  Clean or Scan.
- **Active Agents** has a row per agent tool with running sessions: its logo, name, **2 sessions · 1 working**, and, where the
  app reads the tool's limits, a bar with **N% left** for the window with the least left (Claude Code before its limits are set
  up shows **Set up**). The title counts the sessions at work. With no session it reads **No agents**; when Claude Code
  keeps writing a session transcript (`~/.claude/projects/`, two reads a minute apart) while no `claude` process is recognised,
  it reads **Claude Code is running, but TinySift can't see its sessions.** with **Report a Problem**. A `claude` installed by
  Claude Code's native installer (`~/.local/share/claude/versions/<release>`) is recognised like any other.

A lane figure that is still warming up reads `—`, and one that could not be read **Unavailable**, never zero. A reading
that is not normal turns its figure orange (warning) or red (critical) and carries its label (**High load**, **Maxed out**,
**Pressure warning**, **Pressure critical**, **Getting full**, **Almost full**); the sidebar marks CPU, RAM or Storage with
a dot ([severity](../../macos/Sources/Tiny/Severity.swift)). CPU is a warning from 70% and critical from 90%; the startup disk from
85% and 95% used; RAM follows the memory pressure macOS reports. These cut-offs are provisional.

### CPU and RAM

Both screens open with a verdict: the figure that matters, what is free, and one sentence about who is using the
most. Under it, every app and background process sits in a grid of tiles, at most four to a row
([grid](../../macos/Sources/Tiny/DenseRows.swift)). A tile shows the app's icon and name with its figure now at the right in large
type, and a tag under the name. A tile carries a flag only when it means something: **⚠ 8 min** on CPU, a red **↑ 200 MB** on
RAM. The grid's header holds the chip and the sort, **CPU** or **Memory** and **Name**. The
grid lists every app and scrolls inside its card, so the page keeps its frame: the card shows as many full rows as the window has room
for, and while there is more below, the grid fades at its bottom edge. It has no footer or remainder row: it lists apps, not the rest of the Mac.
Changing the sort or the category takes the grid back to its top, and an app opened from Search or an Overview row scrolls into view. A figure ending in `+` is a floor,
because some of that app's processes could not be read. Overview, CPU and RAM list every row, scroll inside the card and show no `N more`.
A [filter field](../../macos/Sources/Tiny/LookFilterField.swift) narrows the rows by name as you type; its **×** or Escape clears it, and
Escape closes an open detail panel while the field is empty. **Refresh** (⌘R) at the top right reads the process list again at once; its
tooltip says how old the list is.

A process with no icon of its own joins the app it works for when macOS names one: a video decoder Chrome uses
adds to Chrome's tile, Safari's web pages to Safari's ([grouping](../../macos/Sources/Tiny/AppGroups.swift)).
Processes with the same name share one tile with a count, such as **com.apple.WebKit.WebContent ×3**. A system
app is marked **macOS**, a command-line tool in your home folder is marked by its folder (**actions-runner**), and
a process with no icon of its own wears a grey mark: a gear for one of macOS's own services, a command line for anything else. Your agent sessions share one **Agents · N** tile with their
tools' logos; choosing it opens Agents.

Click a row to pick it; double-click it, press Return, or choose **View Details** from its right-click menu to open its
[detail panel](../../macos/Sources/Tiny/StatsDetailPanel.swift) ([rows](../../macos/Sources/Tiny/LookTable.swift)): about
400 pt wide, laid over the right of the page with a shadow, so the page underneath keeps its columns, and the grid holds its order
while the panel is open. Clicking another row while it is open switches the panel; **×**, Escape or a click anywhere else closes it
([rule](../../macos/Sources/Tiny/DetailPanelOutsideClick.swift)), as it closes every panel on the right of a page. A click on the notice at the
foot of the page (its **×**, its text) keeps the panel: the notice is about the action just done, not about the page. Agents' sessions and Search results
open the same panel (that work lands in the same release). The panel leads with the screen's measure, on CPU as `% of one core` with the same app's share of the whole Mac beside it (`12,5% of this Mac`),
so it reads with the table, and, on CPU, its last 5
minutes, then the other measure, the path and the listening ports. Under that, every process of the tile is a line
with its PID and figure ([model](../../macos/Sources/Tiny/StatsDetailPanelModel.swift)); one macOS runs for the app (a video
decoder Chrome uses) is tagged **helper**, and the app's own line reads **the app**. A line's **⋯** opens **Quit**, **Force Quit** and
**Copy PID** for that process alone (the app's own line has no **⋯**); a process TinySift may not touch offers **Copy PID** only, and a process that ended offers
nothing. The foot holds **Reveal in Finder**, then **Force Quit** (red) and **Quit** (blue); on a `×N` tile they
read **Quit all N** and **Force Quit all N** and reach the members as they stand. **Quit** asks an app to quit as if you chose Quit
from its menu. The panel stays on the process it opened on: if that process ends or its PID is reused, it says so and offers no
action. While it is open, its processes are read at the readings' pace, so its figures move faster than the grid beside it; until
a process has been measured it shows the list's figure.

Drag a tile, or a process line in the panel, to **Drop to quit**, which appears at the panel's foot (the page's foot with no panel
open) while you drag. It names what a drop would quit and greys out for a process TinySift may not touch. A drop only asks. Every
action in this section asks first, naming what it reaches ([drop](../../macos/Sources/Tiny/DropToQuitZone.swift)).

#### CPU

- The [verdict](../../macos/Sources/Tiny/LookCPUPage.swift) shows the Mac's CPU (0–100% of all
  cores), how many cores are free, one mark per core, and the load trend. Its sentence names who carries
  the load, or says the Mac is mostly idle.
- The grid is called **Suspects** while something has been above one core, and **Using the most**
  otherwise. Those above one core lead, ranked by how much they use times how long; their tile has an
  orange outline and **⚠ 8 min** under the figure. App CPU is per core: 100% is one full
  core, so an app can exceed 100%. A process reading 0.0% has no tile.
- Above the tiles, a [category legend](../../macos/Sources/Tiny/LookBreakdownBarCard.swift) splits the Mac's CPU into **Apps**,
  **Agents**, **macOS**, **Tools** and **Other**, each with its percent of the whole Mac; macOS also holds what no tile reads, so the parts add
  up to the verdict. Choosing a legend item shows only that category's tiles (**All** clears it), and it closes an open panel.
  The categories come from [`StatsCategories.swift`](../../macos/Sources/Tiny/StatsCategories.swift).
- **Last hour** is the page's one chart: the Mac's CPU over the hour, taking the room the grid leaves.
  Its peaks name who caused them, and hovering shows the top three apps at that moment, only for
  moments the window was open.

#### RAM

- The verdict shows used memory out of the Mac's RAM, what is free or cached, swap and its change over
  the hour, and macOS's memory pressure: **Normal**, **Warning** or **Critical**. macOS keeps memory busy
  on purpose, so a high figure alone is not a problem.
- **Where it went** ([blocks](../../macos/Sources/Tiny/LookMemoryPage.swift)) splits the used memory into one block per category
  (**Apps**, which names its largest apps, **Agents**, **macOS**, **Tools**, **Compressed**, **Other**); the blocks add up to the used
  memory. Choosing a block shows only that category's tiles in **Others**; choosing it again clears the filter.
- **Free up** ([card](../../macos/Sources/Tiny/RAMCardsModel.swift)) lists the three biggest moves, one line each, with about how much
  each gives back and **Review…** or **Quit** beside it. **Growing** ([card](../../macos/Sources/Tiny/RAMCardsModel.swift)) names the
  app growing fastest over 5 minutes in MB a minute, with **Quit** beside its name and the two runners-up in one line.
- **Others** holds the apps the page shows as tiles, as many rows as fit under the cards. A tile's flag is a red **↑ 200 MB** once
  the app grew 150 MB or more in 5 minutes ([rule](../../macos/Sources/Tiny/RAMCardsModel.swift)); it shows nothing otherwise,
  and nothing until there are 5 minutes of readings.
- **Last hour** says how used memory moved and its peak, as text.

### Network rates

TinySift has no Network or Battery page. The menu bar's **Network** reading (Settings › Menu Bar) shows the whole Mac's download
and upload ([item](../../macos/Sources/Tiny/MenuBarItemState.swift)), in decimal units like every network tool (1 MB/s is 1,000,000
bytes per second; **Network speed** in Settings › Monitor shows bits per second as Mbps instead,
[formatted once](../../macos/Sources/Tiny/ResourceFormat.swift)). TinySift adds up the Mac's ports and AirDrop links (`en*`,
`awdl*`, `llw*`) and leaves out loopback, VPN tunnels and bridges, so bytes that cross a tunnel and a port are counted once. The
first reading after launch sets the baseline and shows a dash; a Mac whose ports cannot be read shows a dash too, never zero.

### Reading the numbers

- An app's history, the chart in its panel or popover, covers about the last five minutes. TinySift keeps it only while it is open, so a
  freshly opened TinySift has less, and every chart states the span it
  actually shows, rounded down to a whole second or minute, except that a span within one
  sample (2 seconds by default) of a minute counts as that minute, so a full window reads "5 min" and a
  four-and-a-half-minute one "4 min". A gap means no reading, never zero, and shows as empty
  space; so does an app that started after the window began. An app sample that only covers
  some processes also leaves a gap; [chart lines, Peak and Avg](../../macos/Sources/Tiny/ResourceHistory.swift)
  use complete totals. A chart's time labels describe the shared time axis, while an app's chart
  caption states how much history that app has.
- A value still warming up or unavailable says so instead of showing a number, and
  the CPU, RAM and Overview figures read "Connecting…" or a dash until the first sample
  arrives, so "Unavailable" only appears once a sample came back without that value.
- Numbers follow your Mac's language and region, so a percentage and a size always use the
  same decimal mark.
An app's **Quit** may ask you to save, and TinySift never force quits it. A
single process offers **Quit** (SIGTERM), **Force Quit…** (SIGKILL), Reveal Executable in
Finder and Copy PID. Every Quit and Force Quit asks first, with Cancel as the default.
TinySift itself, its parent, PID 0 and 1, other users' processes and protected system processes
such as Finder and the Dock cannot be quit; the menu says why.

## Duplicates

**Duplicates** sits in CLEAN after Large Files (on in every build; a [switch](../../macos/Sources/Tiny/DuplicatesModel.swift),
`DuplicatesSwitch`, still exists). The [page](../../macos/Sources/Tiny/LookDuplicatesPage.swift) finds files with identical contents in your home
folder; **Scan Folder…**, or **Duplicates** among a Storage folder's options, scans one folder of it, kept apart from the home's
list (✕ on the folder chip goes back). What it finds, what it never reads, which copy stays and how Undo works:
[Duplicates guide](duplicates.md).

- **Find Duplicates** scans; while it runs the hub shows the stage and **Checked**, **Candidates** and **Read**, and **Stop** keeps
  the list shown before. Nothing is ticked after a scan.
- The hero reads **Found in extra copies**, then **Selected to move** once a group is ticked, beside **Move … to Trash…**; the strip
  splits **Selected** from **Not selected**, with **Free now** at its end. Past the hero one line stays at the top.
- Kind chips filter the groups; a chip the filter hides says `· N ticked` when ticked groups sit behind it, and the hero and the
  button always count every ticked group. **Select all** ticks the groups the chip shows.
- Each row shows the copy that stays (`Keeps <folder> · <reason>`), how many files, a bar and what moving its extra copies frees.
  A click on a row, **›** or Return opens its copies (only the checkbox and Space tick the group), where **Keep** picks another copy to stay and each copy has a tick.
- While the move runs, a notice counts the copies with **Stop**; afterwards it says what went to the Trash, with **Undo**, and a
  group whose copy that stays changed is listed first with a warning and why.

## Projects

**Projects** sits in CLEAN after Duplicates, in every build (a switch, `ProjectsPageSwitch`, still exists). It lists every project's build
output (`node_modules`, `target`, `.next`, `Pods`, build folders, virtualenvs, Xcode DerivedData) one row per project, largest first,
with when it was last touched and a dot: green **Sleeping** (no commit and nothing uncommitted for 90 days, proven by git), blue
**Active**, orange **Not checked** (outside git, or uncommitted changes) and red **Kept** (git tracks files inside the folder).
Agent worktrees (the copies Claude Code, Codex and similar tools make of a project) are rows under their project, not projects of
their own. A worktree that is locked (uncommitted changes, unpushed commits, an active session, managed by its agent, on another
disk than the Trash, or not checked by git) shows why on hover and can never be ticked.
A scan ticks only proven sleeping projects' build output and never a worktree; everything else you tick by hand. A row's checkbox (or Space) ticks
all of its folders and every unlocked worktree under it; a click anywhere else on the row, **›** or Return opens them one by one. The hero figure, the bar, the sidebar mark and the
one **Clean** button in the summary banner all add up the same ticked folders and worktrees. One confirmation, `Move <size> to Trash?`,
names both kinds; build output moves to the Trash only while the Settings switch for rebuilt items is on, otherwise it is deleted for
good and the dialog reads `Clean <size>?`. A worktree always goes to the Trash, and git forgets it, so Put Back restores the files only.
While the Clean runs, a notice at the foot counts the folders with **Stop**, which ends the build output's run where it is; the worktrees
confirmed with it then stay. What the run could not remove stands under the summary banner, one sentence per cause.
After the Clean the page does not scan again: the folders and worktrees the run removed leave their rows and every figure, and the
rest stay as they were. **Scan Again** (⌘R) reads the disk anew; only a Clean whose outcome is unknown scans again by itself.
The Agents page still shows its own worktrees card. While the page is on, Smart Clean no longer offers Project Output, Recent Projects
or DerivedData.

## Docker

The Docker page is in development and canary builds only
([`DockerPageSwitch`](../../macos/Sources/Tiny/DockerPageSwitch.swift)). Start Scan lists every
image, container, volume and the build cache of the Docker engine on this Mac, with the size of the
runtime's disk. Nothing is removed until you ask.

- Untagged images and build cache unused for 7 days start ticked. Nothing else does.
- A running container, and what it uses, cannot be ticked. An image or volume held by a stopped
  container opens when you tick that container.
- Volumes have no tick-all: you pick each one, and the confirmation names it with its size.
- Removal cannot be undone; Docker has no Trash. Stop ends the run before the next object.
- Afterwards the page shows what was freed inside Docker, what was not removed and why, and the
  runtime's disk before and after, which can shrink late.

## Smart Clean

CLEAN in the sidebar lists **Smart Clean**, **Large Files**, **Browsers** and **Storage**.

**Browsers** is one table of every browser profile, with the **Clean** button above it. Tick a profile to take its caches and its
privacy data; open its row for the parts, extensions and open tabs, or to clean that profile alone. For a running browser, Clean asks
to quit it first. While Clean runs, a notice at the foot counts the items with **Stop**
([notice](../../macos/Sources/Tiny/PageCleanRun.swift)); **Stop** ends the cache run where it is, and the cookies and history ticked with
it stay as they are.
Nothing is scanned until you press a button, and every Clean asks first.
Some cleanups stay in the CLI ([`sift clean`](clean.md)), such as deleting Docker (images, containers, volumes and build cache) and
Time Machine snapshots until the [Docker page](#docker) is on in releases. Smart Clean no longer lists Docker.

**Scanning.** Smart Clean shows a sphere, **Scan this Mac** (⌘R), and a line such as `37 places · read-only`. Pressing it
checks every place in one read-only run: the sphere's ring fills, a line names the place being checked, and the sphere (or
Escape) stops the scan. **Scan Again** (⌘R) is at the top afterwards. Scans add up: a scan replaces only the places it covers, a
stopped or failed scan changes nothing, and a scan pressed while something runs waits for it. A rescan keeps each tick on an item
still there, unless the item now needs more care than when it was ticked: a project in use again, a folder that newly looks private,
or an item a running process now holds. A rescan never adds a selection of its own: once the process that held an item has ended,
the next scan counts the item in its card's size again, and a click on the card takes it.

**One folder.** **Scan Folder…** in the toolbar, or **Clean Inside…** in a [Storage folder](#storage), scans one folder of your home for build output only: `node_modules`, Rust `target`, build
folders and Python environments, found by walking that folder with every rule above, even when it is outside the usual project
folders ([flow](../../macos/Sources/Tiny/AppStateFolderScope.swift)). A chip beside the title shows the folder as `~/…`; its ✕
goes back to the whole home's page as you left it, clears the folder's result and scans nothing. The whole home's results, ticks
and last-scan figure stay as they were while a folder shows, and the confirmation names the folder. A folder with nothing to clean
offers **Find Large Files Here**; Done offers **Back to Storage** (which reads that folder's size again) or **Whole Home**.
Smart Clean does not scan `~/Library`, hidden folders or apps (`Smart Clean looks in project folders, not in Library, hidden folders
or apps.`), and an app inside a scanned folder is stepped over
([rule](../../crates/tiny-core/src/clean/providers/mod.rs)).

**Scan automatically.** The last card in the right column, on every state of the page, is **Off** (the default), **Every week** or
**Every month** ([card](../../macos/Sources/Tiny/ScanAutomaticallyCard.swift)): a scan is due that long after the last finished
one, by hand or scheduled, and starts only while no scan, clean or uninstall runs and no Clean, Smart Clean or Large Files page is in
front of you; after a failed try it waits a day. With a step picked, the card shows:

- **Time**: **Any time** or an hour. With an hour the scan falls due at that hour of its day; if the Mac was asleep or TinySift
  closed then, it runs at the first chance after. TinySift never wakes the Mac.
- **Only on power** (a Mac with a battery, on by default): the scan waits for mains power; off, it may run on battery.
- **Notify at** (where TinySift has alerts): the level and switch of the **Scheduled scan found space** alert; Settings › Alerts
  points here.

Under them, **Last scan** says when the last scan finished and what it found (or `stopped`), and the next line says when the next
one falls due (`Next scan Wed, Dec 2 · after 07:00 · on power`), `Due now · waits for power`, `Missed 12:00`, `Scanning now` or
`Last try failed`. A due scan never starts while this page is in front of you: the line says `after you leave this page`. It only
reads: it selects nothing and removes nothing, and its result becomes the last scan Smart Clean shows
([schedule](../../macos/Sources/Tiny/ScheduledScan.swift)). Changing it takes effect at once, also during a scan or a clean;
switching it **Off** stops a scheduled scan that is running, and a scan you pressed meanwhile still runs.

**Cards.** The result is one reading, **Free now**, a bar of the startup disk, then one small card per
group of things found ([cards](../../macos/Sources/Tiny/SmartCleanCards.swift)), largest first. Each is a row of the table
([row](../../macos/Sources/Tiny/LookSmartCleanResults.swift)): its tile, its name over the two largest things found in it with their
sizes and how many more there are (`pnpm up to 6.2 GB · Cargo 4.1 GB · 7 more`; a cache its tool prunes reads `up to`, because the row's size leaves it out; the Trash says how many items it holds), what cleaning it
costs under **If cleaned** (**Rebuilds itself**, **Downloads again**, **Large downloads**, **Review first**, **Your files**, or
**Can't undo** with a warning triangle for the Trash), a bar, its size and **›**. Only what a tick on the row takes is named, so a
model TinySift only reports is not. In a narrow table the **If cleaned** word sits under the name instead. A scanned group with
nothing to clean stays in the table, under the groups found and in the catalogue's order: dimmed, with why in place of what was found
(**Nothing found**, **Cleaned**, **Nothing to clean**, **Needs an administrator**, **Quit Slack to scan**, **Could not be read** or
**Scan failed**; [reasons](../../macos/Sources/Tiny/SmartCleanCards.swift)). It has no tick, no size and no **›**, and no count or
figure includes it; a group the scan did not look at (any but build output when Smart Clean scans one folder) is not listed. A
card is a checkbox: click it (or press Space or Return) to add it to Clean; clicking a card with anything selected takes all of it
out. A check means selected, an empty box not selected, a dash partly selected; a partly selected card reads
`3.10 GB of 9.30 GB`. A card's size is exactly what clicking it selects. Kinds that rebuild themselves or download again start selected,
Homebrew's cleanup, Xcode Previews, the Bun, pip and conda caches, simulators Xcode reports unavailable, Electron apps' and
Chromium browsers' GPU and code caches and coding agent logs included. Old coding agent releases start selected only where TinySift
marks them safe; one it marks for review, such as a Claude Code backup, waits for your tick and goes to the Trash in either mode. Project build
folders (`node_modules`, Rust `target`, `.next`, `Pods`, `build` or `dist`, Python environments and Xcode's DerivedData) are not
here: they live on the [Projects](#projects) page, except when Smart Clean scans [one folder](#smart-clean), which still shows
them. A folder that holds files git tracks is never offered, and nor is a Rust
`target/deploy` that holds a program keypair (the program's on-chain id): the rest of that `target` is offered. Your files (agent
transcripts among them), the Trash, Xcode archives and device support, AI models, Codex, test browsers, old toolchains, device
updates and macOS installers, Android, Gatekeeper history start unselected. Xcode's simulator systems (runtimes) are
offered only when no simulator on this Mac uses them; those neither installed nor used in the last 90 days start selected, the
others wait for your tick, and Xcode offers to download one again (**Get**) when you need it. Selecting a card never takes private-looking items or Kept paths, nor an item a running process holds when the scan
ends (a shell working in that folder, a background helper with a file open): a Clean would skip it, so no figure counts it, and
**Scan again** does not offer it a second time while the process still runs. When an app that owns a group is open, the scan
skips that group and one line after the cards says so, such as `Quit Google Chrome to scan Browser Caches.`, with **Quit** and **Scan
again**. **Quit** asks each app on the line to quit, one confirmation each, and scans again once every one has gone; it appears only
when everything on the line is an app, so a line naming a command-line tool such as `cargo` has **Scan again** alone
([rule](../../macos/Sources/Tiny/SmartCleanHeldQuit.swift)). After the cards, **TinySift can't remove these for you** lists what TinySift found but cannot remove, each with one
sentence and one action (**Get Xcode…**, **Copy command**); none of it is in any figure.

**AI Models.** One card lists local models one per row ([names](../../macos/Sources/Tiny/CleanModelNames.swift)): each
Hugging Face download (`org/name`), each LM Studio model folder, and each Ollama model (`llama3:latest`). Nothing on it starts
selected, and a scan never selects a model. A ticked Hugging Face or LM Studio model goes to the Trash in either delete mode, and
the confirmation names up to three of the models it removes and counts the rest: a downloaded model downloads again when you ask for it, one you imported does
not. Ollama models are listed with the space only that model uses (layers several models share count in none; one model
under several tags is one row naming them all) and cannot be
ticked: Ollama removes its own models with `ollama rm`. When no other model is found the card is not drawn, and
Ollama's models are told under the cards instead, with a command that lists them. Only the default folders are read (`~/.cache/huggingface/hub`,
`~/.lmstudio/models`, `~/.ollama/models`); tokens, settings and chat history beside them are never listed, and a model folder
you moved elsewhere is not found.

**Agents, toolchains and installers** ([catalogue](../../macos/Sources/Tiny/CleanCatalog.swift)):

- **Old Agent Versions** lists old releases of Claude Code, Cursor Agent, GitHub Copilot's CLI and Codex, and Codex's unfinished
  installs. The release the launcher points to, the one before it and any release a process runs from are kept; when TinySift cannot
  tell, it keeps them all.
- **Test Browsers** lists the browsers Puppeteer and Playwright downloaded and the Cypress app versions, never ticked for you: they
  come back only when you run `npx puppeteer browsers install`, `npx playwright install` or `npx cypress install` (Puppeteer also
  downloads its browser when you install it and its install script is allowed), and a build whose browser is running is left out.
- **Agent Transcripts** (Files & Trash) lists Claude Code sessions and Codex session folders not modified for 14 days, never one
  from the last 24 hours, never `memory/`, settings, `CLAUDE.md`, skills, plugins or hooks, and none of a project Claude Code runs in.
  A conversation is the only copy, so they always go to the Trash and are only taken when you tick them. A Claude Code session's
  row is named by the project it ran in, with its session ID beside it (`session 0b4e1f2c`); a Codex day folder by its date.
- **Logs & Crash Reports** adds coding agent logs (`~/.claude/debug`, old shell snapshots).
- **Old Toolchains** lists nvm's Node versions that are not the default and that no `.nvmrc` or `.node-version` in your projects
  names, and rustup toolchains no `rust-toolchain` file or `Cargo.toml` `rust-version` names; `stable` is never offered.
  rustup removes its own toolchains, so that removal is permanent. A version a process runs from is kept.
- **Updates & Installers** (Files & Trash) lists iPhone and iPad updates (`.ipsw`) and `Install macOS` apps; Finder and the App
  Store download them again. An installer takes hours to download, so it goes to the Trash in either delete mode.
- **App Caches** adds Electron apps' caches in Application Support, and **Browser Caches** adds Chrome, Brave, Edge, Arc and
  Vivaldi's GPU and shader caches, which the Browsers page shows in each profile's Space: only the cache folders, never cookies,
  logins, history or storage, and none while its app runs. **Package Caches** adds conda's package cache
  (`conda clean`, an `up to` figure) and the Bundler, Composer, Dart and Flutter and NuGet caches. **Xcode & Simulators** adds
  Xcode's documentation cache and test devices, and lists device support per OS version, keeping each OS's newest.

**The round button** at the bottom is the only Clean. It reads **Clean** and the sizes of the selected cards
added up, what moves to the Trash included; the menu bar popover's "to clean" says the same figure. When a selected card is a
cache only its tool empties (uv, pnpm, Bun and pip on their own), the
figure reads `up to` before it. With nothing selected the button reads **Pick a
card**, and **Scan** when the scan found nothing. Its ring has one arc per family with a selection. The confirmation says what is
deleted for good, what moves to the Trash and, with the Trash card selected, that the Trash is emptied. While Clean runs, the ring fills
with `Cleaning… N of M` under its figure and **Stop** in the toolbar, which ends the run before the next item. Root-owned items go
first, behind one macOS password dialog: until you answer it the line reads `Waiting for authentication…` and **Stop** stays off,
because only that dialog's Cancel ends the run there.

### Review

A row's **›** in Smart Clean's category table (or Return on a focused row) opens **Review** as a modal: a card centred over the page on a
dim scrim ([modal](../../macos/Sources/Tiny/LookReviewModal.swift), [content](../../macos/Sources/Tiny/CleanReviewPanel.swift)), 400 pt wide,
at most 440 pt tall, its list scrolling under a fixed header and foot. A click anywhere else on a row of the table opens it too; only the
checkbox and Space tick. **Browser Caches** opens the Browsers page. Inside Review, only a row's checkbox ticks it. The page keeps its width while the modal is open. The
modal only ticks: its ticks are the row's selection, so the table, the figure and the toolbar's Clean change as you tick; its foot has the
tick-all and a quiet **Done**. **×**, Escape and a click on the scrim close it, and focus goes back to the row. **Review Selected…** opens the
same modal with one head per ticked category.

At the top are the card's name and size, what a click on the card takes, and how many items that is (Kept, private-looking,
report-only items and those an open app or a running process holds are not counted). A box says in two or three lines what removing them does, such
as `Moves to the Trash. It stays there until the Trash is emptied; drag it out to keep it.` or, for something that cannot be
made again, a bold line with an orange warning icon. When Clean deletes the card's items for good, with no Trash in between, the box says so
first: `Clean deletes these for good. There is no Undo.` A cache no app claims goes to the Trash all the same, and the box then
adds `Caches no app claims go to the Trash.`

A card with several kinds of items lists their items as one flat list, with no row per kind: each item's second line starts with its tool
(`Go · Modified yesterday · ~/Library/Caches`).
Items run largest first; a kind an open app holds and a report-only kind come last.
Each item has a checkbox, its name, one fact then its folder (`Not opened for 41 days`, `Idle for 12 days · ~/…/my-app`, `Modified today`), its size, and on hover or keyboard
focus a folder button that shows it in Finder and **Always keep…** (a lock), which opens the **Always keep this path?** dialog; the row's
right-click menu has it too. A Kept item reads **Kept** and has no checkbox; a private-looking item reads **Looks
private** and is only taken when you tick it. An app cache's line names the app or tool that makes it (or `No app claims it`),
where Clean sends it, and when its newest file changed (`Bun · Deleted for good · Modified 94 days ago`,
`No app claims it · To Trash · Modified today`), so a card that mixes both routes tells which row has no Undo
([fact](../../macos/Sources/Tiny/CleanReviewPanesModel.swift)). An item a running process holds reads `In use by <process>` and is likewise only
taken when you tick it; the run asks again and skips it if the process still holds it. A kind an open app holds, or one TinySift only reports, lists its items without
checkboxes under one sentence saying why, and a held kind's size ends in `+`. Under a kind with paths TinySift found but never
offers, one line says how many and why, such as `1 path never offered: deploy/ holds a program keypair, which is the program's id;
a rebuild makes a new one.` The footer's checkbox does what a click on the card
does; it reads **Tick all**, or `3 of 9 · 1.2 GB` once something is ticked.

The **Trash** card lists the five largest items in the Trash, each with when it was added (`Added 12 days ago`, `Added today`),
then `10 more items` with their size and **Open in Finder**. They have no checkboxes: the Trash empties as a whole. The footer is
**Include in Clean**, the Trash card's selection.

Keys: ↑ and ↓ move between items, Space opens Quick Look, Return ticks, Escape closes. While a scan or a clean runs the checkboxes
wait, and pointing at one says why. Pressing the round button opens its confirmation over the panel: confirming closes the panel
and starts the run, **Cancel** keeps the panel and your ticks. The **Always keep this path?** dialog keeps the panel too, whichever
button or the dimmed page you click, and the panel has the keyboard again when it closes. While Clean runs the panel stays closed, and a card the run empties
leaves the grid with its panel.

### After a run

The button checks and grows into the done view ([`SmartCleanRefreshDoneView`](../../macos/Sources/Tiny/SmartCleanRefreshDoneView.swift)):
the space freed as measured on disk after each removal, never the scan's sizes; the free space on the Mac; what went to the Trash,
apart, with **Empty Trash** (it asks first, in red, because it cannot be undone); the removal macOS was asked to do later; and
one line per reason something was left, with its size and one action; the toolbar then says **Some items couldn’t be cleaned** with a
warning instead of **Cleanup complete**, and with another page open the sidebar row keeps an orange triangle until you open Smart Clean.
If the disk's free space rose by less than half of what
was freed, one sentence says macOS still holds part of it (snapshots or purgeable space); TinySift reads the free space again
about 30 seconds later and keeps the larger rise. What was not cleaned stays listed under **Left to clean** with its ticks; **Clean N selected…** at the foot of that list cleans what is ticked (dimmed while nothing is), and **Scan again** sits under the figure. **Done** returns to the cards. A card whose items a run
took leaves the grid; one partly cleaned shows what is left.

| Reason | Action |
| --- | --- |
| Needs Full Disk Access | **Allow access…** |
| The Trash wasn't emptied because macOS hasn't let TinySift ask Finder | **Automation settings…** |
| In use by an open app, or by a running process such as a shell working in that folder | **Scan again** after quitting the app or once the process has ended |
| Needs an administrator, and the run was deleting it for good | **Copy command** for Terminal, then **Scan again**; the command deletes it for good |
| Only an administrator can move it (the item was going to the Trash) | **Reveal in Finder**; TinySift offers no command, because one would delete it for good |
| Protected by macOS | **Reveal in Finder** |
| Changed since the scan | **Scan again** |
| Already gone | none: it is counted as gone |
| Anything else | **Reveal in Finder** |

TinySift re-checks every item just before it acts, including the Kept paths, and skips anything that changed. Deletions come
first, then each tool's prune and each simulator runtime's removal request, then emptying the Trash, then the moves to the Trash,
and last a tool's own removal such as Homebrew's cleanup. Nothing is retried another way: a failed move is never deleted, and when
the Trash does not empty cleanly nothing is moved into it. A deletion that meets a file it cannot remove keeps going with the rest
of the item and ends partly removed. A run stops, leaving the rest not attempted, when you stop it or when the saved rules change
or cannot be read mid-run.

Freed space is measured on disk: what each deleted item, the emptied Trash and each tool's prune gave back, a block shared between
them once. Deleted items are not in the Trash and cannot be put back; a tool or app builds a new copy when it needs one. Clean
moves items to the Trash from TinySift itself, not through Finder, so macOS asks nothing for a move and Finder's **Put Back** does
not apply to them: drag an item out of the Trash to keep it. Items in the Trash still use their space until you empty it.
Requested runtimes are removed by macOS in the background, so their space is not counted as freed.

Only emptying the Trash asks whether TinySift (TinySift Dev for a local build) may control Finder. If you deny it, the done view
says the Trash wasn't emptied, with **Automation settings…**; deletions already made stay made, and nothing is moved to the Trash
in that run. To allow it: System Settings → Privacy & Security → Automation, turn on Finder under TinySift, then scan again.
Turning it on does not replay the run: scan and confirm again.

**Run reports.** Every Clean run writes one file to `~/Library/Application Support/<bundle id>/clean-runs/`
([`CleanRunReport`](../../macos/Sources/Tiny/CleanRunReport.swift)), named by when it started: the figure you confirmed, each
item's path, planned and measured size, outcome and reason (with the system's own error text), and the free-space readings. The
last 20 are kept. They never leave your Mac; attach one to a problem report if you choose to.

> Move to Trash is still deletion if Finder empties the Trash automatically. Turn that off
> before cleaning if you want to keep the option to take items back out of the Trash.

### Kept paths

A Kept path is a saved [rule](../../crates/tiny-core/src/clean/protection_store.rs) that keeps a path out of
every Clean. A file rule covers that exact path, and a folder rule covers it and everything inside it. A rule never covers an app
or a category, and a folder that holds a Kept path stays in place too, because moving it would carry the Kept path along. Rules
survive scans and app restarts, including while a path is missing, and apply again if that same path returns. They do not follow
a file that was renamed or moved. [`sift clean`](../../crates/tiny-core/src/clean/execute.rs) honours them
too: it leaves a Kept path in place, and cleans nothing if it cannot read them.

**Manage Rules…** in Settings › Clean opens the [rule manager](../../macos/Sources/Tiny/CleanProtectionView.swift): each
rule, a note when nothing is at its path now, and **Remove Rule**, which
[never selects](../../macos/Sources/Tiny/CleanProtectionState.swift) or cleans that path. It opens before a scan and is off
while a scan or a clean runs.

If TinySift cannot read the saved rules, the rule manager shows the reason and the settings folder,
`~/Library/Application Support/Tiny/clean-protection/`. Scanning and Review still work, nothing starts selected, and no Clean
runs. **Retry** only reads the rules again, and **Show Folder in Finder** opens the folder when it exists. Restore readable,
valid settings, then retry; TinySift never resets the list for you. If the whole folder is deleted, a launch that never read
your rules cannot tell that from a first use, so deleting it removes your protection
([how the store decides](../internals/clean.md#desktop-persistent-protection)).

## Storage

[Storage](../../macos/Sources/Tiny/LookStorageMerged.swift) shows what is using the startup disk. Choose **Measure Disk**
to read it. Once the walk starts, **Applications** opens the [installed-app table](#apps). Measured groups open their
largest items, and folders can open into another level.

Storage keeps the last finished measurement across launches. Its available space, total capacity and breakdown come
from that measurement. **Measure Again** replaces it when the walk finishes. A stop or failure keeps the previous result.

Click **Back**, choose a step in the path, or press ⌘[ to return to a parent level. A trackpad swipe right or a mouse
Back button returns one level. The parent keeps its result and scroll position.

Use **⋯** to scan Home or choose a folder. A folder scan that takes time shows progress on its row. Inside a folder,
the toolbar offers **Clean Inside…** and **Find Large Files** when available. Click **Name** or **Size** to sort the
folder's contents. Click the same heading again to reverse the order. Hover a file for **Quick Look** and **Reveal in
Finder**, or right-click a row for its other actions. **Search Folders** includes entries folded under **N smaller
items**. Permission limits are explained under **Not measured** or by the shield next to an unreadable item.

Disk measurements and folder scans are read-only. While a scan holds the write gate, controls such as **Uninstall…**
and **Update** explain what they are waiting for. [Scan and write coordination](../../macos/Sources/Tiny/RunningScans.swift)

## Large Files

[Large Files](../../macos/Sources/Tiny/LargeFilesScreen.swift), in the sidebar after Smart Clean, lists your own large
files. **Scan** is read-only and costs nothing. **Scan Folder…** in the toolbar, or **Find Large Files** in a [Storage folder](#storage),
lists one folder of your home instead: a chip beside the title shows it as `~/…`, and its ✕ goes back to the whole home's list,
picks and Undo as you left them, without scanning
([flow](../../macos/Sources/Tiny/AppStateFolderScope.swift)). It reads your home folder, skipping `~/Library`, hidden folders (it looks inside them only for AI models), app
bundles, git work trees and build-output folders, and lists only files that free 100 MB or more
([walk](../../crates/tiny-core/src/clean/large_files/discovery.rs)). A file that Smart Clean's Old
Downloads already lists is left to Smart Clean. Each file sits in one of five
[groups](../../macos/Sources/Tiny/LargeFilesModel.swift), drawn in this order; a group with nothing in it is not drawn.
Every row says why it is there. Once files are listed, **Scan Again** (⌘R) at the top right reads again.

- **Copies** is a recording saved twice, or an archive you have already unpacked. Two videos with the same name, in one
  folder or in sibling folders, are a pair when their lengths differ by less than half a second and their picture size and
  audio-track count match; the `.mp4` stays (else the `.mov`, else the larger one) and the other is listed
  ([pairs](../../crates/tiny-core/src/clean/large_files/copies.rs)). A `.zip` is listed when every file it
  holds sits unpacked beside it with the same size
  ([archives](../../crates/tiny-core/src/clean/large_files/archive_beside.rs)). You can pick these, and
  the circle on the group's row takes the whole group.
- **Installers** is a `.dmg`, `.pkg`, `.iso` or `.xip` of 100 MB or more, directly in Downloads, Desktop or Documents, whose
  app is in `/Applications` or `~/Applications`. The match is the app's name against the file name, ignoring version and
  architecture (`Cap-1.4.2-darwin-arm64.dmg`). The row shows that app's icon, a name such as "Cap installer", and one
  reason ("Cap is installed in Applications", or "A newer Cap is installed in Applications" when both versions can be read
  and the installed one is higher)
  ([installers](../../crates/tiny-core/src/clean/large_files/installers.rs)). An installer whose app is not
  installed is not here; it falls to the groups below when it is big enough. You can pick these, and the circle on the group's row takes the
  whole group.
- **Only copy on this Mac** is a video, audio file, disk image, archive, database dump or AI model of 100 MB or more (the
  size filter's default) that no group above claimed, whatever its age. An AI model is a `.gguf`, `.safetensors`, `.onnx`,
  `.pt`, `.pth` or `.ckpt` file, or a `.bin` under a `models` folder inside a hidden folder, and it is the one kind listed from hidden
  folders too (such as whisper.cpp's `~/.local/share/whisper-cpp/models`); the models Smart Clean lists (Hugging Face,
  LM Studio, Ollama) stay there. The scan reads names, sizes and dates and compares no file contents, so it has not
  proved there is no other copy: look before you move one. The row names the kind, the site it was
  downloaded from when macOS recorded one, and when it last changed
  ([rule](../../crates/tiny-core/src/clean/large_files/discovery.rs)). You can pick these one by one;
  the group's row has no circle because each needs a look first, and the confirmation says how many picked files are the only
  copy on this Mac ([page](../../macos/Sources/Tiny/LargeFilesModel.swift)).
- **Other large files** is any other file of 100 MB or more (the size filter's default) that has not changed for 90 days. When Spotlight knows a
  later date the file was last opened, that date counts and the row says "not used" instead of "not changed"
  ([rule](../../crates/tiny-core/src/clean/large_files/row_words.rs)). You can pick these one by one;
  the group's row has no circle.
- **Remove these elsewhere** is listed only: it has no checkbox and no total, and **Move to Trash…** never takes these
  rows, because moving them from here frees nothing or leaves an app's list pointing at files that are gone
  ([group](../../crates/tiny-core/src/clean/large_files/mod.rs)). It holds data an app manages (UTM virtual
  machines and Cap recordings, and other virtual machines, Docker's disk image, Finder's device backups and cloud-synced
  copies) ([apps](../../crates/tiny-core/src/clean/large_files/owned.rs)), and a large file whose blocks
  are all shared with another file, which reads "Frees nothing: …" with the file it shares them with
  ([shared](../../crates/tiny-core/src/clean/large_files/elsewhere.rs)). A row offers to open the app
  that owns it, or shows the file in Finder when that app cannot be opened
  ([page](../../macos/Sources/Tiny/LargeFilesView.swift)).

- **Kind chips and the size menu** sit above the list ([chips](../../macos/Sources/Tiny/LookKindChips.swift)): `All`
  and one chip per kind found filter every group, and the menu at the end (`100 MB or larger` by default, or 500 MB, or
  1 GB) hides smaller files of Only copy on this Mac and Other large files; Copies and Installers list from 100 MB
  whatever it says. Changing either keeps your picks.
- **While it scans** an arc turns round the ring and its centre counts the entries checked so far; **Stop** ends the
  scan. With Reduce Motion on the ring stays still and only the count moves.
- **A scan that finds nothing but could not read a folder** names that folder and offers **Review Permissions**; it
  never reports that there is nothing to move.
- **What a row frees** is the file's own space on disk: blocks shared with an APFS clone do not count.
  When macOS cannot say, the figure reads **up to** (at most), never rounded up silently.
- The groups sit in one table, as on Smart Clean: each group is a bold row with its total under **Size**, and its files
  follow ([table](../../macos/Sources/Tiny/LookLargeFilesList.swift)). Only a row's checkbox picks it; use the checkbox on the
  group's row (it clears the group when all of it is picked). A click on a row, its **›** or Return opens a small window
  over the page ([details](../../macos/Sources/Tiny/LookLargeFilesModal.swift)) with the file's size, date, place, what it is and what
  removing it does, **Quick Look**, **Reveal in Finder** and **Move to Trash…** for that file alone; **×**, Escape or a click
  outside closes it. Space previews the focused row in Quick Look. Rows in **Remove these elsewhere** cannot be picked: they open
  the same window with **Open in <app>**. Under the pointer or the keyboard focus, such a row
  shows **Reveal in Finder** and **Open in <app>** in place of its bar and size. The bar under **Found** shows what is picked, group by group,
  against what is not, with **Elsewhere** for the size the last group holds; the table's last line reads
  `N of M picked · size`, and **Move to Trash…** at the top right takes the picks.
- **Move to Trash…** opens a confirmation that lists
  the largest five files, then "and N more", says how many of them are the only copy on this Mac, and
  what emptying the Trash will free. Files go to
  the Trash through macOS, never deleted for good; a file that changed after the scan, a file a path
  you always keep covers, or one macOS refuses stays where it is and the screen says why.
- While files move, a notice at the foot of the page says so with **Stop**, until the move's own result replaces it. **Stop** ends the move
  before the next file: what already moved stays in the Trash, and **Undo** covers exactly those files.
- After a move the screen says what went to the Trash, with **Undo** (puts the files back where they
  were; nothing is replaced, and each file says if it cannot go back) and **Empty Trash**, which empties the
  whole Trash and asks in red through the same confirmation as Smart Clean's Trash row. Undo works until the Trash
  is emptied.
- Each move writes a run report in the same folder and shape as a Smart Clean run's.

## Login Items

**Login Items** sits last in CLEAN, in every build (a [switch](../../macos/Sources/Tiny/LoginItemsModel.swift), `LoginItemsSwitch`, still exists). The [page](../../macos/Sources/Tiny/LookLoginItemsPage.swift) lists
what starts on its own, as [`sift login-items`](login-items.md) reads it: apps that open at login, launch agents, launch daemons
and other apps' background helpers. Apple's own items are never listed. The page reads once when you open it; **Refresh** (⌘R)
reads again, and the toolbar says how long ago it read. The sidebar row counts the items running now.

- The hero counts the items turned on, of all that start on their own; three cards count **Running now**, **Waiting** (on, not
  running) and **Off**. Past the hero, one line stays at the top with the same counts. **System Settings** opens System Settings
  › General › Login Items.
- One table holds **Open at login** and **In the background**. Background items are grouped by the app that owns them; an app
  that is no longer installed says **App is gone**, and an item no app owns sits under **Unknown owner**. Each row shows how it
  starts, whether it runs now, and a switch.
- A switch turns the item off: it won't start next time and, when it runs now, it is also stopped, unless it is a running app's
  own program, which keeps running until you quit it. Turning off an app that opens at login does not quit it. A notice says
  what macOS reports after the change, with **Undo**; the row's switch turns it back on at any later time, also after a
  relaunch. TinySift never asks for an administrator password.
- A dimmed switch belongs to an item only System Settings can change (a launch daemon, or another app's own login item); its
  tooltip says why, and pressing it offers **Open Login Items**.
- TinySift's own row is the same setting as **Open at login** in Settings › General.

## Permissions

The first time you open TinySift it offers a short introduction to the two macOS permissions
it can use ([state](../../macos/Sources/Tiny/PermissionState.swift),
[guides](../../macos/Sources/Tiny/PermissionSheets.swift)). **Set Up Permissions** opens a guide; **Not Now** (or Escape) closes it and it does
not return. Nothing is requested at that point, and Storage, Clean and Apps keep working.

**TinySift → Settings… → Permissions** (⌘,) lists both permissions with what macOS currently reports:

- **Full Disk Access** lets scans read protected folders. TinySift can only test a read of
  one protected folder, so a pass reads "Access observed" and never promises a complete scan. While it does not read as granted, **Quit &
  Reopen TinySift** starts a new copy and quits this one, for the restart macOS asks for after the switch changes
  ([rule](../../macos/Sources/Tiny/AppRelaunch.swift)). It waits while Clean, a scan or another action runs and says why; if work begins
  while the new copy starts, both stay open and the row says this copy stays until that work ends.
- **Finder Automation** lets TinySift ask Finder to empty the Trash and to move an uninstalled
  app's items to the Trash; Clean moves items to the Trash itself. macOS asks the first time a
  confirmed operation needs Finder; TinySift never asks at launch or while scanning.

Each guide names the running app (TinySift Dev for a local build), spells out the System
Settings route in case the button does not open the right pane, and has **Check Again**.
Guides opened from Settings stay in that window and work when the main window is closed.
Opening System Settings or returning to TinySift never counts as granted, starts a scan or
repeats a move. TinySift does not poll: it looks again when Settings or a guide opens, when
you return to the app, and after a Finder denial. A development build and the released app
are separate entries in System Settings. To see the introduction again, run
`defaults delete com.mxrsv.tiny.dev permissionIntroHandled` for a local build.

## Apps

Open **Storage › Applications**, or use Search or the menu bar to go straight to the
[installed-app table](../../macos/Sources/Tiny/LookApplicationsLevel.swift). Names and architecture appear first.
Each size shows **Calculating…** while it is read, then the table sorts by size. Filter by name to narrow the list.
If the selected app is filtered out, its selection clears.

A Homebrew app with an available update shows an **Update** button in its row. **Update All** opens the review for all
available updates. Review the changes before confirming. A running update shows its progress and offers **Stop**.

Select an app and press **Uninstall…** in the toolbar. macOS apps and apps managed by Homebrew are blocked when they
cannot be removed here. For a running app, the first press asks macOS to quit it. Press again to open the
[review](../../macos/Sources/Tiny/UninstallReviewSheet.swift), even if the app refused to quit. The review lists the
app and its Library files in five groups:

- **App** — the app itself. It is always part of an uninstall.
- **Rebuilt automatically** — caches the app creates again. Selected by default.
- **Your data** — settings, sign-ins and saved state. Never selected for you; tick each one
  you want gone.
- **Shown, never moved** — files that may be shared with other apps, such as group
  containers. They cannot be selected.
- **Could not be checked** — files that look unsafe, such as a symbolic link. They cannot be
  selected.

A file you always keep in Clean is shown with **Kept** and cannot be selected; if it holds the
app itself, nothing can be uninstalled until you remove that rule. When the app's bundle
identifier cannot be read, the review says that leftovers were not searched and lists only the
app, so it is not a complete picture.

- If the app is still running, the review holds the move. Quit the app and choose **Check Again**. TinySift checks
  again before moving anything.
- In the review, Escape cancels. **Move N items to Trash…** asks once more, and that
  confirmation defaults to Cancel. A review expires after 15 minutes.
- Items go to the Trash only, where **Put Back** restores them. Emptying the Trash usually
  frees the space; local snapshots can keep some of it in use for a while. Uninstalling does
  not cancel a subscription or remove anything the app stored outside your Library.
- **Stop** finishes the current item and leaves the rest. If TinySift refuses the run (the app
  started, or another copy appeared), nothing moves and the review is rebuilt for you to check
  again.
- When the run finishes, the sheet closes and a notice says what moved. **Show Details** opens the per-item result
  when available.

## If TinySift stops mid-action

If TinySift quits or crashes while a Quit, Force Quit, Clean or uninstall is running, the next
launch shows a notice that the result is unknown. Check the target or the Trash yourself;
TinySift never repeats an action on its own.

## Reporting a problem

**Help → Report a Problem…**, the menu bar item's right-click menu and the **Send Feedback** icon
at the bottom of the sidebar open a new issue
on [GitHub](https://github.com/mxrsv/tinysift/issues) in your browser
([report](../../macos/Sources/Tiny/ProblemReport.swift)). Its **Mac info** field is already filled
in: the app's version, the Mac's model, chip, macOS version, memory, startup disk free space and
size, and whether Full Disk Access and Finder Automation are observed. It holds no
paths, file names or app names. Describe what happened in **What happened?** and submit. The app
sends nothing itself; GitHub receives the Mac info when the page opens, and you need a GitHub
account to submit.

The [support actions](../../macos/Sources/Tiny/SettingsSupport.swift) also provide **User Guide** in
Help and Settings, and **Privacy Policy** in Settings. If a destination cannot open, a visible
message keeps its URL available to select or copy; no report is submitted automatically.
