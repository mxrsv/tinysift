# Desktop app

TinySift Dev is the native Mac app. Its [sidebar](../../macos/Sources/Tiny/SidebarSections.swift) has two
[sections](../../macos/Sources/Tiny/NavigationSections.swift): **MONITOR** (Overview, CPU, RAM and Agents) and **CLEAN** (Smart
Clean, Large Files, Applications and Storage Explorer). Every row is alike, the open one highlighted. Once a current reading is in,
a row shows a short [value](../../macos/Sources/Tiny/AppStateSidebar.swift): CPU its load, RAM the memory pressure (**Normal**,
**Warning** or **Critical**) and Agents how many sessions run. A dot on CPU, RAM or Storage Explorer means that reading is not normal
(yellow warning, red critical). Choosing a row never scans. **Search** (⌘F) above the rows opens one search over apps,
sessions and pages. A **Settings** button (⌘,) at the foot of the sidebar opens [Settings](#settings)
([button](../../macos/Sources/Tiny/SidebarRail.swift)). The sidebar sits on the window's shell (a solid dark grey), and the screen is one rounded panel
inset on it.
The sidebar opens 240 pt wide; drag its right edge to set it between 180 and 320 pt. The app remembers
the width without enlarging the window. The [window](../../macos/Sources/Tiny/ProcessesView.swift)
can shrink to 1024×640 pt: navigation keeps its labels, content stacks when narrow, and longer lists
scroll. What it reads stays on your Mac, apart from one number per Clean (see **Add to the total cleaned on
tinysift.app** under Settings), and every action asks first. TinySift is free and open source under GPL-3.0-only: every screen, Clean, Large Files, Browsers, Storage Explorer and Uninstall work with no trial or license key.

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
  **Reset all settings** with **Reset…** asks first, then returns **Open in the menu bar only at
  login**, the menu bar item's style and readings, the popover and sidebar pages, **Opens on**, the global shortcut, the update
  rate, the network unit, the alerts, the agent switches, Clean's idle days and **Scan automatically** to their defaults. Your
  Kept paths, permissions, **Open at login**, **Use Trash for rebuilt items**, **Add to the total cleaned on
  tinysift.app**, **Claude Code limits** and update checks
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
  a row's **⋯** moves it one place with **Move Up** or **Move Down**, for the keyboard, VoiceOver and anyone who does not drag. **Opens on** is **Last page** (the default) or one of the
  popover's tabs ([choices](../../macos/Sources/Tiny/MenuBarPopoverFrameModel.swift)); a page saved there that the popover has no
  tab for, such as Network or Battery, reads as **Last page**.
- [**Monitor**](../../macos/Sources/Tiny/MonitorSettingsView.swift) has **Update readings every** (**1 s**, **2 s** or **5 s**,
  **2 s** by default), **Network speed** (**MB/s**, the default, or **Mbps**) and **Sidebar pages**, a switch for each page the
  sidebar lists except Overview and Smart Clean. A page switched off leaves the sidebar and the search at once; whatever else opens
  it, such as the popover's **Open**, still does, and if it is on screen the window shows Overview
  ([sidebar](../../macos/Sources/Tiny/AppStateSidebar.swift)).
- [**Alerts**](../../macos/Sources/Tiny/AlertsSettingsView.swift) has one row per alert, each with a **Notify** switch and, where
  it has a number, **Alert at**: **Startup disk almost full**, **Agent limit running low**, **CPU maxed out for 5 minutes**,
  **Memory pressure critical**, **Mac is hot and slowing down**, **Agent limit runs out before reset** and **Scheduled scan found
  space**, whose level and switch sit on **Scan automatically** under [Smart Clean](#smart-clean) (its row says **Set on Smart Clean**). Each sends one macOS notification per episode; while macOS has notifications
  turned off for TinySift the page says so and opens System Settings.
- [**Agents**](../../macos/Sources/Tiny/AgentsSettingsView.swift) has a switch for **Claude Code**, **Codex**, **Antigravity** (the
  `agy` command line) and **OpenCode**, all on. A tool
  switched off has no sessions, limit tile or logo on any screen or in the popover, and its limit source is no longer read; its
  processes are listed like any other process. With all off, Agents says so in one line with **Agents settings…**. **Claude Code
  limits** is the switch behind the tile's **Show Claude limits** and **Turn off**: on, it adds a step to Claude Code's status line;
  off, it removes the step and restores yours. It shows what is installed, and is disabled where Claude Code is not set up.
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
  opens the User Guide, Privacy Policy or problem-report form only when requested. The app's name, version and build sit at the
  foot of the Settings sidebar; a missing one is explicitly unavailable.

**Manage Rules…** opens the existing Kept paths dialog across the Settings window; its **Remove Rule** action changes protection,
not the files.

## Menu bar

The item shows the TinySift logo, with a warning triangle after it when the startup disk is almost full. In Settings › Menu Bar you
can instead show up to two readings in the bar (CPU, RAM, Network, Free disk, Agent limit, Battery or Thermal), each a small label
over its value; a value turns orange or red only at the level its page marks as warning or
critical. A reading with no measurement shows a dash. Everything below, the popover and the right-click menu, works the same in
every style.

Click the item for the [popover](../../macos/Sources/Tiny/MenuBarPopover.swift), 480 × 660 pt, or shorter on a screen with less
room. Its tabs are **CPU**, **RAM**, **Agents** and **Disk**, in that order on every Mac
([tabs](../../macos/Sources/Tiny/MenuBarPopoverFrameModel.swift)); no setting reorders or hides them. A green dot on an item
means its reading is in and normal; a warning triangle or a red mark means
CPU, memory pressure or the startup disk is at the level the sidebar marks as warning or critical, or that an agent limit
window has 10% or less left; an item still waiting for its first reading has no mark. Rows and **Open** only open the
window; nothing in the popover quits, ends or cleans.

The [Agents page](../../macos/Sources/Tiny/MenuBarPopoverPages.swift) starts with each limit window the agent tools report,
one line each: what is left, when it resets and a thin bar. A tool whose limits are not turned on gets one quiet line; turn
them on from the window's Agents page. Below come the sessions counted and one row per repo, working repos first with their
CPU now, idle ones dimmed with how long they have been idle. The order holds while the popover stays open, and the list
stops at the rows that fit; a row opens that repo on Agents.

Right-click or Control-click the logo for a [menu](../../macos/Sources/Tiny/MenuBarMenu.swift): **Open TinySift**,
**Smart Clean…** (opens Smart Clean without scanning), **Settings…**, **Open at Login**, **Check for Updates…**, **Report a
Problem…** and **Quit TinySift**. It works while the window is closed.

## Overview, CPU and RAM

TinySift draws dark whatever your Mac's Light or Dark setting. Switching screens keeps your search and tab. Opening Smart Clean or Storage Explorer does not
start a scan. The live readings (the Mac's CPU, memory, swap and network) refresh every 2 seconds by default, or every second or 5 seconds as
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
Disk tile draws no data, so the label is all it shows. The battery turns red only when macOS reports it low. CPU's last-hour band
stays blue. On Overview each core is a level that fills with its load. Each Overview tile's label carries the sidebar symbol of
its page, and a section's name (**Suspects**, **Others**, **Using the most**) sits in a grey label. Agent tools are told apart by
their logos, each in its own colours (the ChatGPT logo for Codex); their limit bars are blue too, and red when 10% or less is left. A limit's figure reads **62%**: it is the
share left, as the bar shows and VoiceOver says.

### Overview

[Overview](../../macos/Sources/Tiny/LookOverviewPage.swift) is one board whose tiles keep their place in every state: a hero at the
top left, **CPU** and **RAM** under it, then **Disk**, **Battery** (only on a Mac with a battery) and **Network** in one row, with
**Using the most** and **Agents** down the right. It has no chart. With less than 600 pt of height the board keeps its size and scrolls.

- The [hero](../../macos/Sources/Tiny/LookOverviewStatus.swift) is a strip at the top left. It shows what needs attention when
  something does, otherwise one sentence built from the readings: **Mac is fine.**, then how many cores the agents use and how
  much of an agent limit is left. What [needs attention](../../macos/Sources/Tiny/AttentionRules.swift) is at most three lines,
  worst first, each with one button; the strip shows the worst, and **+2 more** opens the others under it until **Show less**
  folds them. The lines are: **Your Mac is hot** when macOS reports it hot (**Open CPU**), then CPU, Memory or Startup disk at critical, an agent
  limit with 10% or less left (**Limits**), the same readings at warning, and any app or agent session that has used one core or
  more for 5 minutes without a break while the window was visible (**Open**). CPU's line opens CPU, Memory's RAM, and the disk's
  **Find space** opens Smart Clean and starts its scan.
- Click a reading tile, or press Return or Space on it, to open its
  [popover](../../macos/Sources/Tiny/OverviewReadingPopover.swift); Escape or a click outside closes it.
- **CPU** shows the whole Mac's usage, how many cores are free (**7 of 12 cores free**), **Load rising**, **Load easing** or
  **Load steady**, and one cell per core, Performance before Efficiency. Its popover has **Busy**, **Load 1 / 5 / 15 min**,
  **Peak in the last hour** and **Open CPU**.
- **RAM** shows used memory of the Mac's RAM with macOS's pressure beside it, and a bar of Apps, Wired and Compressed with the
  rest hatched as **Free or cached**. Its popover has **In use**, **Swap**, **Peak in the last hour** and **Open RAM**.
- **Disk** ([readings](../../macos/Sources/Tiny/OverviewReadings.swift)) shows the startup disk's free space, its pace over the
  last day as **↓ 3.2 GB/day** (or the change over the shorter span on record, kept across Quit), and **full in ~N days** while it is falling fast enough to fill
  within a month. Its popover has **Free**, the change, **Full in** and **Find space**, which opens Smart Clean and starts its scan.
  Capacity is read again about once a minute while Overview or Storage Explorer is open.
- **Battery** shows a battery filled to its level, the percent, the time left or to full (or **Plugged in**), and health with
  cycles; when macOS reports it low the time line starts with **Low battery**, in red. Its popover lists **State**, **Draining**
  (on battery), **Health** and **Cycles**, and **Open Battery**.
- **Network** ([readings](../../macos/Sources/Tiny/OverviewNetworkBattery.swift)) shows download and upload now, and how much moved
  each way over the background record's real span, up to 6 hours. Its popover has **Down now**, **Up now**, **Peak down in 1 h**
  and **Open Network**.
- **Using the most** ([list](../../macos/Sources/Tiny/LookOverviewContent.swift)) ranks the five applications using the most
  **CPU** or **Memory**, each with its app's logo; background processes are not listed, and a process an agent session owns counts for the session. A figure
  ending in `+` (`34%+`) is a floor, because some of that app's processes could not be read. Rows only trade places when one clearly passes the
  other ([ranking](../../macos/Sources/Tiny/OverviewRanking.swift)), so the list does not reshuffle on every small change. Clicking
  a row opens that app's panel on CPU or RAM, whichever the list is ranked by; **Open CPU** or **Open RAM** under the list opens
  the page. The list has no Quit; that stays on the CPU and RAM screens.
- **Agents** lists each limit window the agent tools report (the tool's logo and window, what is left, when it resets and a bar),
  or the tool's limit tile while its limits are off or not read yet, then how many sessions run, the cores they use and the
  heaviest. **Open Agents** opens the Agents page.

Before the first sample the tiles read **Connecting…**, and after a sample without a value **Unavailable**, never zero. A reading
that is not normal turns its data orange (warning) or red (critical) and carries its label (**High load**, **Maxed out**,
**Pressure warning**, **Pressure critical**, **Getting full**, **Almost full**); the sidebar marks CPU, RAM or Storage Explorer with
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
because some of that app's processes could not be read. Overview keeps its eleven rows; CPU and RAM list every row and show no `N more`.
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

## Smart Clean

CLEAN in the sidebar lists **Smart Clean**, **Large Files**, **Applications** and **Storage Explorer**: Smart Clean is the one place to clean.
Nothing is scanned until you press a button, and every Clean asks first.
Some cleanups stay in the CLI ([`sift clean`](clean.md)), such as deleting Docker volumes and
Time Machine snapshots.

**Scanning.** Smart Clean shows a sphere, **Scan this Mac** (⌘R), and a line such as `37 places · read-only`. Pressing it
checks every place in one read-only run: the sphere's ring fills, a line names the place being checked, and the sphere (or
Escape) stops the scan. **Scan again** (⌘R) is at the top afterwards. Scans add up: a scan replaces only the places it covers, a
stopped or failed scan changes nothing, and a scan pressed while something runs waits for it. A rescan keeps each tick on an item
still there, unless the item now needs more care than when it was ticked: a project in use again, a folder that newly looks private,
or an item a running process now holds. A rescan never adds a selection of its own: once the process that held an item has ended,
the next scan counts the item in its card's size again, and a click on the card takes it.

**One folder.** **Scan Folder…** in the toolbar, or the **Smart Clean** row of Storage Explorer's
[Clean inside this folder](#storage), scans one folder of your home for build output only: `node_modules`, Rust `target`, build
folders and Python environments, found by walking that folder with every rule above, even when it is outside the usual project
folders ([flow](../../macos/Sources/Tiny/AppStateFolderScope.swift)). A chip beside the title shows the folder as `~/…`; its ✕
goes back to the whole home's page as you left it, clears the folder's result and scans nothing. The whole home's results, ticks
and last-scan figure stay as they were while a folder shows, and the confirmation names the folder. A folder with nothing to clean
offers **Find Large Files Here**; Done offers **Back to Storage Explorer** (which reads that folder's size again) or **Whole Home**.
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
group of things found ([cards](../../macos/Sources/Tiny/SmartCleanCards.swift)), largest first, each with a dot in its
family's colour (Caches, Developer, Files), its name, its size, a bar and **Review**. A group with nothing found has no card. A
card is a checkbox: click it (or press Space or Return) to add it to Clean; clicking a card with anything selected takes all of it
out. A check means selected, an empty circle not selected, a dash partly selected; a partly selected card reads
`3.10 GB of 9.30 GB`. A card's size is exactly what clicking it selects. Kinds that rebuild themselves or download again start selected,
Homebrew's cleanup, Xcode Previews, the Bun, pip and conda caches, simulators Xcode reports unavailable, Electron apps' and
Chromium browsers' GPU and code caches and coding agent logs included. Old coding agent releases start selected only where TinySift
marks them safe; one it marks for review, such as a Claude Code backup, waits for your tick and goes to the Trash in either mode. Project build
folders (`node_modules`, Rust `target`, and `.next`, `Pods`, `build` or `dist` when the project's manifest names them as output)
are split in two cards: **Project Output** holds those of projects idle for more than 7 days (the default of **Build output is
idle after**), with idle Python environments, and starts selected; **Recent Projects** holds those of projects edited, committed
or changed within that time (or whose activity git cannot tell) and starts selected too, and clicking it leaves all of them: they
come back on the project's next install or build. A folder that holds files git tracks is never offered, and nor is a Rust
`target/deploy` that holds a program keypair (the program's on-chain id): the rest of that `target` is offered. Your files (agent
transcripts among them), the Trash, Xcode archives and device support, AI models, Codex, old toolchains, device
updates and macOS installers, Android, Gatekeeper history and Docker start unselected. Xcode's simulator systems (runtimes) are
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

- **AI & Automation** adds old releases of Claude Code, Cursor Agent and GitHub Copilot's CLI. The release the launcher points to,
  the one before it and any release a process runs from are kept; when TinySift cannot tell, it keeps them all.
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
cache only its tool empties (Docker's images and build cache unused for a week, or uv, pnpm, Bun and pip on their own), the
figure reads `up to` before it. With nothing selected the button reads **Pick a
card**, and **Scan** when the scan found nothing. Its ring has one arc per family with a selection. The confirmation says what is
deleted for good, what moves to the Trash and, with the Trash card selected, that the Trash is emptied; with Recent Projects
selected it names the projects that rebuild on their next install or build. While Clean runs, a grey level rises in the button;
under the pointer it turns into **Stop**, which ends the run before the next item.

### Review

**Review** on a card opens a panel on the right of the page ([panel](../../macos/Sources/Tiny/CleanReviewPanel.swift)); the cards
make room for it, falling to one column in the smallest window. The panel only ticks: it has no Clean or Done, and its ticks
are the card's selection, so the card and the round button change as you tick. **Review** on another card
shows that card; **×**, Escape or a click outside the cards and the round button closes the panel, and clicking a card still selects it or
takes it out.

At the top are the card's name and size, what a click on the card takes, and how many items that is (Kept, private-looking,
report-only items and those an open app or a running process holds are not counted). A box says in two or three lines what removing them does, such
as `Moves to the Trash. It stays there until the Trash is emptied; drag it out to keep it.` or, for something that cannot be
made again, a bold line with an orange warning icon. When Clean deletes the card's items for good, with no Trash in between, the box says so
first: `Clean deletes these for good. There is no Undo.` A cache no app claims goes to the Trash all the same, and the box then
adds `Caches no app claims go to the Trash.`

A card with several kinds of items lists one section per kind, each with a checkbox that ticks or clears all of it and its size.
Sections and the items in them run largest first; a kind an open app holds and a report-only kind come last.
Each item has a checkbox, an icon (a frame and the length of a video, a photo's thumbnail, otherwise the Finder icon), its name,
one fact then its folder (`Not opened for 41 days`, `Idle for 12 days · ~/…/my-app`, `Modified today`), its size, and on hover or keyboard
focus a folder button that shows it in Finder and **Always keep…** (a lock), which opens the **Always keep this path?** dialog; the row's
right-click menu has it too. A Kept item reads **Kept** and has no checkbox; a private-looking item reads **Looks
private** and is only taken when you tick it. An item a running process holds reads `In use by <process>` and is likewise only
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
one line per reason something was left, with its size and one action. If the disk's free space rose by less than half of what
was freed, one sentence says macOS still holds part of it (snapshots or purgeable space); TinySift reads the free space again
about 30 seconds later and keeps the larger rise. **Done** returns to the cards. A card whose items a run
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

[Storage Explorer](../../macos/Sources/Tiny/StorageView.swift) shows what takes space, one folder at a time.
[Large Files](#large-files) is a page of its own. Opening either never starts a scan.

Scans do not wait for each other: a folder scan, a Large Files scan and a Smart Clean scan can run at the same time, and the
app list loads beside them. Each CLEAN row in the sidebar shows its own work
([marks](../../macos/Sources/Tiny/SidebarJobs.swift)): a loading spinner while it scans or changes files, with a `2`
beside it when two of its jobs run; how far a job has got is on its own screen. A job that ends while
another screen is open leaves its result on the row (`34 GB+`) or an orange triangle if it failed, until you open that
screen; an idle row shows nothing. There is no banner. While a scan runs, everything that changes files waits: Clean, Keep,
Move to Trash, Uninstall, Install and Update are dimmed, and the tooltip names the scan that holds them
([rule](../../macos/Sources/Tiny/RunningScans.swift)); a Scan held by a run elsewhere says `Wait for Clean to finish.` They
come back when the last scan ends; nothing is queued. In the menu bar popover, the Disk item carries the same spinner while
Storage Explorer or Large Files scans.

Storage Explorer only reads: there is no move or delete action on it, and the one file action is
**Reveal in Finder**. Choose **Scan Home Folder** or **Choose Folder…**.

For a folder in your home, the card on the right has **Open in Finder**, **Quick Look** and **Clean inside this folder**: a
**Smart Clean** row and a **Large Files** row that open their page on that folder and scan it
([block](../../macos/Sources/Tiny/LookFolderOptions.swift)). Outside the home both rows are dimmed under `Only folders in your home
folder can be scanned.`; a folder macOS did not let TinySift open, or a scan already running, dims a row and its tooltip says why.
In `~/Library`, a hidden folder or an app only the Smart Clean row is dimmed, with one line saying why.

- The top [tile](../../macos/Sources/Tiny/StorageReportView.swift) reads the startup disk's available
  space, with one strip of the whole disk under it: a segment per folder listed below, the used space
  outside them in grey (**Outside Home**, or **Rest of the disk** once you are inside a folder), then
  free space. When the disk is getting or almost full, the number and the free segment turn yellow
  or red, as on Overview, and **Find large files** beside them opens [Large Files](#large-files)
  ([when](../../macos/Sources/Tiny/LargeFilesModel.swift)); it starts no scan. The reading refreshes about once a minute while Storage is open. Without a
  disk reading the tile shows the folder's total instead.
- Below it, the folder's [largest entries](../../macos/Sources/Tiny/StorageRows.swift), largest
  first, each with the colour of its segment. Smaller entries share one **N smaller items** row; they
  still count in the total, and a click on the row lists them. Search looks through every entry of the
  folder, the smaller ones too. Hover a row or a segment to light the other.
- Click a folder's row (or focus it and press Return) to open it. A scan keeps one level below the
  folders it lists, so those open at once (a chevron); going further is a new scan (a magnifying
  glass); while it runs the list stays on screen, the row shows its progress and **Stop** (or Escape)
  goes back. The path above the tile goes back up without scanning again, and it stays while **Search Folders** is open, with the search field at the end of the same line. Hovering a row shows Finder's
  icon for **Reveal in Finder**; right-click repeats it. **Scan again** (⌘R) at the top right reads again; the **⋯**
  menu beside it has **Review Permissions…** when something could not be read, and **Choose Folder…**.
- Sizes are a snapshot and do not update by themselves; **Scan again** at the top right
  (⌘R) says when they were read. Cancelling a scan keeps no partial result. A size is the space taken on
  disk, as Finder's "on disk" figure: a virtual machine's disk image or a file not downloaded from iCloud
  yet counts what it holds, not its length.
- A folder macOS keeps private (a lock) or one nested too deep to walk completely (an arrow) reads
  **at least**, and its segment ends in stripes. Hovering such a row shows a shield for **Review Permissions**:
  permissions are one possible cause, and the [guide](#permissions) explains Full Disk Access. A
  folder macOS refuses outright shows **Folder unavailable** instead of an empty result.

## Large Files

[Large Files](../../macos/Sources/Tiny/LargeFilesScreen.swift), in the sidebar after Smart Clean, lists your own large
files. **Scan** is read-only and costs nothing. **Scan Folder…** in the toolbar, or the **Large Files** row of Storage Explorer,
lists one folder of your home instead: a chip beside the title shows it as `~/…`, and its ✕ goes back to the whole home's list,
picks and Undo as you left them, without scanning
([flow](../../macos/Sources/Tiny/AppStateFolderScope.swift)). It reads your home folder, skipping `~/Library`, hidden folders, app
bundles, git work trees and build-output folders, and lists only files that free 100 MB or more
([walk](../../crates/tiny-core/src/clean/large_files/discovery.rs)). A file that Smart Clean's Old
Downloads already lists is left to Smart Clean. Each file sits in one of five
[groups](../../macos/Sources/Tiny/LargeFilesModel.swift), drawn in this order; a group with nothing in it is not drawn.
Every row says why it is there. Once files are listed, **Scan again** (⌘R) at the top right reads again.

- **Copies** is a recording saved twice, or an archive you have already unpacked. Two videos with the same name, in one
  folder or in sibling folders, are a pair when their lengths differ by less than half a second and their picture size and
  audio-track count match; the `.mp4` stays (else the `.mov`, else the larger one) and the other is listed
  ([pairs](../../crates/tiny-core/src/clean/large_files/copies.rs)). A `.zip` is listed when every file it
  holds sits unpacked beside it with the same size
  ([archives](../../crates/tiny-core/src/clean/large_files/archive_beside.rs)). You can pick these, and
  **Pick all** takes the whole group.
- **Installers** is a `.dmg`, `.pkg`, `.iso` or `.xip` of 100 MB or more, directly in Downloads, Desktop or Documents, whose
  app is in `/Applications` or `~/Applications`. The match is the app's name against the file name, ignoring version and
  architecture (`Cap-1.4.2-darwin-arm64.dmg`). The row shows that app's icon, a name such as "Cap installer", and one
  reason ("Cap is installed in Applications", or "A newer Cap is installed in Applications" when both versions can be read
  and the installed one is higher)
  ([installers](../../crates/tiny-core/src/clean/large_files/installers.rs)). An installer whose app is not
  installed is not here; it falls to the groups below when it is big enough. You can pick these, and **Pick all** takes the
  whole group.
- **Only copy on this Mac** is a video, audio file, disk image, archive or database dump of 500 MB or more that no group
  above claimed, whatever its age. The scan reads names, sizes and dates and compares no file contents, so it has not
  proved there is no other copy: look before you move one. The row names the kind, the site it was
  downloaded from when macOS recorded one, and when it last changed
  ([rule](../../crates/tiny-core/src/clean/large_files/discovery.rs)). You can pick these one by one;
  there is no **Pick all** because each needs a look first, and the confirmation says how many picked files are the only
  copy on this Mac ([page](../../macos/Sources/Tiny/LargeFilesModel.swift)).
- **Other large files** is any other file of 500 MB or more that has not changed for 90 days. When Spotlight knows a
  later date the file was last opened, that date counts and the row says "not used" instead of "not changed"
  ([rule](../../crates/tiny-core/src/clean/large_files/row_words.rs)). You can pick these one by one;
  there is no **Pick all**.
- **Remove these elsewhere** is listed only: it has no pick circle and no total, and **Move to Trash…** never takes these
  rows, because moving them from here frees nothing or leaves an app's list pointing at files that are gone
  ([group](../../crates/tiny-core/src/clean/large_files/mod.rs)). It holds data an app manages (UTM virtual
  machines and Cap recordings, and other virtual machines, Docker's disk image, Finder's device backups and cloud-synced
  copies) ([apps](../../crates/tiny-core/src/clean/large_files/owned.rs)), and a large file whose blocks
  are all shared with another file, which reads "Frees nothing: …" with the file it shares them with
  ([shared](../../crates/tiny-core/src/clean/large_files/elsewhere.rs)). A row offers to open the app
  that owns it, or shows the file in Finder when that app cannot be opened
  ([page](../../macos/Sources/Tiny/LargeFilesView.swift)).

- **While it scans** an arc turns round the ring and its centre counts the entries checked so far; **Stop** ends the
  scan. With Reduce Motion on the ring stays still and only the count moves.
- **A scan that finds nothing but could not read a folder** names that folder and offers **Review Permissions**; it
  never reports that there is nothing to move.
- **What a row frees** is the file's own space on disk: blocks shared with an APFS clone do not count.
  When macOS cannot say, the figure reads **up to** (at most), never rounded up silently.
- Pick rows with their circle, or **Pick all** in the group's header (**Clear** when all are picked).
  The bar under the list reads `N picked · size` and holds **Move to Trash…**.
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

**Applications** in the sidebar opens [Apps](../../macos/Sources/Tiny/AppsScreen.swift), with two
[tabs](../../macos/Sources/Tiny/AppsTabs.swift) under its header: **Installed** and **Updates**. Choosing a tab only reads
the list behind it.

**Updates** lists the apps Homebrew installed that have a newer version, each with its old and new version, and needs
Homebrew; apps that update themselves may not be listed, and versions are as of your last Homebrew update, which TinySift
never runs. An app Homebrew still records but that is no longer on this Mac is
[left out](../../macos/Sources/Tiny/CaskMapping.swift): updating it would install it again. **Update…** on a row or **Update All…** opens a review sheet ([copy](../../macos/Sources/Tiny/CaskCopy.swift))
where you choose the apps; nothing changes until you confirm there. Homebrew cannot replace an app that is open, and
TinySift quits nothing for it: quit the app yourself, then update. While a batch runs, the tile shows which app of how many
with a bar, and **Stop**: an app still downloading stops at once, one Homebrew is installing finishes first
(`Stopping after Figma…`), and the apps after it are not started.

[Installed](../../macos/Sources/Tiny/UninstallView.swift) opens with a
[hero](../../macos/Sources/Tiny/UninstallHero.swift): the total size of your installed apps and
how many there are, and a bar of the five largest with the rest as **N
others**. Point at a part of the bar, or at a name under it, and the other parts dim so you can
see which app is which; its ⓘ says what Uninstall does. Below, the list shows each app, largest first, with its
size, when macOS last recorded opening it, and a **Running** mark for apps in the current process
list. Opening the screen reads the list; nothing is reviewed or moved until you choose
**Uninstall…**; **Refresh** (⌘R) is at the top right. Apps that are part of macOS, or were installed
with Homebrew, cannot be uninstalled here.

For a running app the detail card offers **Quit <app>** where **Open** stands for an app that is not running; it asks first, like every Quit.
The card has no **Review Leftovers…**: **Uninstall…** opens the same review.

A row's **Uninstall…** appears when you point at the row or reach it with Tab, and VoiceOver
offers it as the row's action. It, or Return or Space on a focused row, opens a
[review](../../macos/Sources/Tiny/UninstallReviewSheet.swift) of the app and the files it left in
your Library, in five groups:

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

- A running app cannot be uninstalled. Quit it yourself, then choose **Check Again**;
  TinySift never quits it for you and checks again right before each move.
- In the review, Escape cancels. **Move N items to Trash…** asks once more, and that
  confirmation defaults to Cancel. A review expires after 15 minutes.
- Items go to the Trash only, where **Put Back** restores them. Emptying the Trash usually
  frees the space; local snapshots can keep some of it in use for a while. Uninstalling does
  not cancel a subscription or remove anything the app stored outside your Library.
- **Stop** finishes the current item and leaves the rest. If TinySift refuses the run (the app
  started, or another copy appeared), nothing moves and the review is rebuilt for you to check
  again.
- When the run finishes, the sheet closes and the hero shows the result: a caption such as
  **Discord uninstalled** (or **Discord is still installed** when the app itself did not move),
  how much was moved to the Trash,
  and a bar of what moved, what did not move and your data you did not select; the legend also
  counts the items left in place. A **N not moved** pill appears when something did not move, and
  if the run stopped, a notice under the hero says why. **Show Details** lists each item as moved,
  skipped (for example, it changed after you reviewed it), failed or not attempted, and changes
  nothing; **Done** brings back the list's hero. If the result could not be confirmed, the hero
  says so and offers only **Done**: check the Trash and the app's folder yourself.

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
