# Desktop app

TinySift is the native Mac app (a local build is named TinySift Dev). Its main window is one
[board](../../macos/Sources/Tiny/BoardView.swift) of live tiles on three [tabs](../../macos/Sources/Tiny/BoardPages.swift), **Clean**, **Apps** and
**Monitor**, under a thin top bar with the wordmark, those tabs and **Settings**, a warning chip when an alert stands, and a **…** menu (Edit Board, Search, Show Welcome). There is no sidebar. Each tile shows one real figure and opens its
details in a popover or a sheet, never inside the tile. What it reads stays on your Mac, apart from one number per Clean (see **Add to
the total cleaned on tinysift.app** under Settings) and, if you turn it on, anonymous usage (**Share anonymous usage**), and removing files requires confirmation. TinySift is free and open source under
GPL-3.0-only. The board's decisions are recorded in its [spec](../specs/2026-12-13-widget-board.md).

**Scan Everything** ([sheet](../../macos/Sources/Tiny/ScanEverything.swift)) on the top
bar runs the Smart Clean, Projects, Large Files, Duplicates and Browsers scans one after the other and adds them up. A file two of them
list counts once in the total. It deletes nothing: **Review and Clean…** opens Smart Clean's review, and each other row opens its tool. You
can close the sheet while it scans; **Stop** keeps what the finished tools found,
and the sheet then says how many it scanned and that there may be more.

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

After an update that adds something to see, a gray [**New in …**](../../macos/Sources/Tiny/WhatsNew.swift) label stands beside the app's name in the top bar; a window
without the room shows **New**, or only its gift. Its panel lists up to three new things, each of which opens the feature, and **All changes** opens the changelog on
the website. Closing the panel puts the label away; **Settings → Updates** opens the panel again. A new install has no label, and an update with
only fixes adds none.

While an update waits, the menu bar item's right-click menu reads **Install Update 0.8.0…** and opens Sparkle's window. A check
Sparkle schedules shows its window only while TinySift is frontmost.

If cleanup or another action is still running, TinySift refuses to quit for installation.
Wait for the operation to finish, then retry. Updating replaces the app bundle; your
[Always keep rules](../../crates/tiny-core/src/clean/protection_store.rs) remain outside it.

## Settings

The **Settings** tab in the middle of the top bar, or **TinySift → Settings…** (⌘,), shows
[Settings](../../macos/Sources/Tiny/SettingsView.swift) in the main window, on **General** at first and then where you left it until the
window closes. **Clean**, **Apps** or **Monitor** goes back, with any sheet you had open still there.
Its [list](../../macos/Sources/Tiny/SettingsSections.swift) holds nine sections in this order: **General**, **Menu Bar**,
**Monitor**, **Alerts**, **Agents**, **Clean**, **Permissions**, **Updates** and **About & Support**. A button elsewhere in the app that needs a section (a permission guide or a
failed login item) opens the tab on that section. A search field above the list finds a setting by its name or by words about it and
opens its section with the setting marked ([search](../../macos/Sources/Tiny/SettingsSearch.swift)). Opening it does not scan, clean, request macOS authorization or check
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
  On macOS 26 and later a **Window** group adds **Look**: **Liquid Glass**, which the app starts in, or **Solid**.
  **Settings file** has **Export…** and
  **Import…** ([file](../../macos/Sources/Tiny/SettingsFile.swift)). Export writes one JSON file with your settings, the folders you listed and your
  kept paths, whose folder names anyone you give the file to can read. The global shortcut, permissions, **Open at login**, what you share,
  **Ask Anthropic for Claude Code limits** and the Trash switch are not in it. Import first lists every change, then
  applies them once you press **Import**: folders and kept paths are added, never removed, a value TinySift does not offer is skipped and named,
  and a file from a newer version is refused.
  **Sharing** holds everything TinySift tells tinysift.app about its use ([rows](../../macos/Sources/Tiny/SharingSettings.swift)).
  **Share anonymous usage** is off until you turn it on, here or in the onboarding. A release build then sends up to ten named signals, each
  once or once a month, such as a first scan, a first Clean or the app opened in week 2, with no name, path or ID for your Mac
  ([signals](../../macos/Sources/Tiny/UsageSharing.swift)); **See What Is Sent** lists them all. Off again, nothing more is recorded or
  sent. **Add to the total cleaned on tinysift.app** is on by default: after each Clean, a release
  build sends the space that Clean freed for good, as one number with nothing else, and the home page shows the total
  ([reporter](../../macos/Sources/Tiny/CleanStatsReporter.swift)). What moved to the Trash and a figure that is only an upper
  bound are not sent. Development builds never send either.
  **Reset all settings** with **Reset…** asks first, then returns **Open in the menu bar only at
  login**, the menu bar item's style, readings and their order, the sidebar pages, the global shortcut, the update
  rate, the network unit, the process list's order, GB or GiB, the alerts with their timing, quiet hours and warning levels, the agent switches,
  Clean's idle days, the Smart Clean groups, **Delete your files for good too**, **When space runs low** and automatic scans to their defaults. Your
  Kept paths, **Folders to leave alone**, **Search for projects in**, permissions, **Open at login**, the look (macOS 26 and later), **Use Trash for rebuilt items**, **Share anonymous usage**, **Add to the total cleaned on
  tinysift.app**, **Claude Code limits**, **Ask Anthropic for Claude Code limits** and update checks
  stay as they are.
- [**Menu Bar**](../../macos/Sources/Tiny/MenuBarSettingsView.swift) is one column, with a **Preview** pinned under the title that
  draws the menu bar item as the menu bar will show it, live, and follows every change below at once.
  **Show** picks the item's style from two picture cards: **Logo** (the default) and **Numbers** (the readings, no logo; a Mac
  that had chosen the earlier **Numbers & Graphs** shows **Numbers**). **Readings** has seven rows, all off by default: **CPU**, **Memory**,
  **Network**, **Free disk**, **Agent limit**, **Battery** (on a Mac that has one) and **Heat**, each showing its value now. At
  most two are on (**n of 2** beside the title): with two on, the other switches dim until you switch one off. While the style is
  **Logo** the rows are dimmed and keep their choices; with **Numbers** the last reading left on cannot be switched off, and
  choosing it with none on turns on the first two rows. The item draws the readings in the rows' order. Drag a row anywhere on
  its card, except the switch and **⋯**, and the others slide aside to show where it lands (without sliding under Reduce Motion);
  a row's **⋯** moves it one place with **Move Up** or **Move Down**, for the keyboard, VoiceOver and anyone who does not drag.
- [**Monitor**](../../macos/Sources/Tiny/MonitorSettingsView.swift) has **Update readings every** (**1 s**, **2 s** or **5 s**,
  **2 s** by default) and **Network speed** (**MB/s**, the default, or **Mbps**). **Sort the list by** (**Highest use**, the default, or **Name**) is the
  order the CPU and Memory process lists open in, and **Sizes** (**GB**, the default, or **GiB**) sets the unit of the sizes in the app, all but the scan alert's level, which stays in GB:
  GB counts disk space in thousands, as Finder does, and memory in steps of 1,024; GiB counts both in steps of 1,024. The old **Sidebar pages** switches went with the
  sidebar: pages hidden there before the board start as hidden tiles once, and **Edit Board** hides tiles now; **Search** (⌘K) lists
  every page the board opens ([search](../../macos/Sources/Tiny/AppStateSearch.swift)), by its name or in
  everyday words ([words](../../macos/Sources/Tiny/SearchWords.swift)): `uninstall` finds Applications, `cache` finds Smart
  Clean, and an app that is not running or a setting is found by name. `simulator`, `xcode` and `derived data` find what Xcode leaves, in Smart Clean
  or Projects. The [search field](../../macos/Sources/Tiny/SearchBoardField.swift) stands over the tiles, and Search
  also [acts](../../macos/Sources/Tiny/SearchCommands.swift): scan, empty the Trash, update, uninstall, quit and turn a setting. What deletes, quits
  or updates still opens its own review or question first. A size such as `40 GB` says
  [what Smart Clean would take](../../macos/Sources/Tiny/SpaceGoal.swift) to have that much free and opens its sheet, where **Add** ticks the suggestion.
- [**Alerts**](../../macos/Sources/Tiny/AlertsSettingsView.swift) has one row per alert, each with a **Notify** switch and, where
  it has a number, **Alert at**: **Startup disk almost full**, **Agent limit running low**, **CPU maxed out for 5 minutes**,
  **Memory pressure critical**, **Mac is hot and slowing down**, **Agent limit runs out before reset** and **Scheduled scan found
  space**, whose row has no level or switch, only **Set in Clean**, which opens Settings › Clean, where they sit with the schedule
  ([row](../../macos/Sources/Tiny/AlertsSettingsView.swift)). Under **Startup disk almost full**, which also says its level in free space,
  a **When space runs low** row tells what Settings › Clean has it do and opens it there; that group names this alert in turn, with
  **Set in Alerts**. Each sends one macOS notification per episode; while macOS has notifications
  turned off for TinySift the page says so and opens System Settings. Every alert also
  drops a small dark toast under TinySift's menu bar item once per episode, whatever its **Notify** says, and once more if it gets
  worse (a Mac from Serious to Critical, a limit to 0%). It names the alert and its figure, goes after 6 seconds (it waits while the
  pointer is on it), and a click opens that reading: the startup disk, CPU, Memory, the menu bar popover for a limit, or Smart Clean's review. A
  toast that comes while the popover is open is skipped; one that comes while the screen is locked or the menu bar hidden shows
  when you are back. **Show alerts under the menu bar item**, above the rows, turns every toast off
  ([toasts](../../macos/Sources/Tiny/MenuBarToast.swift)).
  The page has three more groups ([rows](../../macos/Sources/Tiny/AlertTuningRows.swift),
  [rules](../../macos/Sources/Tiny/AlertTuning.swift)). **All alerts** has **Pause all alerts** and **Quiet hours** (22:00 to 07:00 until you
  change them): meanwhile no alert notifies or shows under the menu bar item, and one that comes then is dropped, not kept for later. The
  board still shows what needs attention. **When to alert** has **CPU stays high for** (1, 5 or 15 min, 5 by default), **Memory alert at**
  (**Warning** or **Critical**, the default) and **Alert again after normal for** (10, 30 or 60 min, 10 by default). **Turn orange at** has
  **CPU warning at** (70%) and **Disk warning at** (85% used), which change the colors and the warnings in the menu bar
  popover, and send nothing; each stays under its alert's level.
- [**Agents**](../../macos/Sources/Tiny/AgentsSettingsView.swift) has a switch for **Claude Code**, **Codex**, **Antigravity** (the
  `agy` command line) and **OpenCode**, all on. A tool
  switched off has no sessions, limit tile or logo on any screen or in the popover, and its limit source is no longer read; its
  processes are listed like any other process. With all off, Agents says so in one line with **Agents settings…**. **Claude Code
  limits** is the switch behind **Show Claude limits** and **Turn off** on the Agents sheet: on, it adds a step to Claude Code's status line;
  off, it removes the step and restores yours. It shows what is installed, and is disabled where Claude Code is not set up.
  The status line runs only while Claude Code is open in a terminal, so the app also asks Anthropic for the same figures
  Claude Code's `/usage` shows, with Claude Code's own sign-in, at most every 3 minutes
  ([client](../../macos/Sources/Tiny/ClaudeUsage.swift)); the newer of the two is shown, and with the server's figures the tile
  needs no **Show Claude limits**. **Ask Anthropic for Claude Code limits** (on by default) turns that request off: off, the app
  reads no token and sends nothing, and Claude's limit comes from the status-line step alone
  ([setting](../../macos/Sources/Tiny/AgentsSettingsView.swift)). Claude's limit tile on the board and in the popover shows in every build while **Claude Code** is on and has a reading; until then the Agents sheet offers **Show Claude limits**. Codex's limits come from the end of its newest session log, archived ones included.
- [**Clean**](../../macos/Sources/Tiny/CleanSettingsView.swift) starts with **Scan automatically**
  ([group](../../macos/Sources/Tiny/ScanAutomaticallySettings.swift)): **Off** (the default), **Every day**, **Every week**, **Every 2 weeks** or
  **Every month**. The line under it
  names the day of the next scan, or what a due scan waits for. While it is on, **Notify me when it finds at least** sets the size that sends a
  notification (5 GB, on by default; turning the schedule on asks macOS for permission the first time), **Don’t start before** holds the
  scan until an hour of the due day, and **Only while plugged in** (on a Mac with a battery, on by default) waits for the charger. The
  **Auto:** button on Smart Clean's sheet, beside **Scan Again**, sets the same schedule, to off, every week or every month. TinySift must be open, in the menu bar at least;
  a scan missed while it was closed runs after the next start. A scan waits while something else runs, while a sheet is open on
  screen, and for a day after you change a tick or clean. It only reads: nothing is removed until you clean, and your ticks come back,
  except the Trash's ([scheduler](../../macos/Sources/Tiny/ScheduledScan.swift)).
  **When space runs low** ([group](../../macos/Sources/Tiny/LowSpaceSettings.swift)) is **Off** until you pick **Ask me**: when the startup
  disk's free space stays below the level you set (20 GB, from 5 to 500 and never more than half of the disk)
  for 5 minutes, TinySift runs the same read-only scan and sends one notification with what it found and how much of that is ready to clean; a click opens Smart Clean's review, or Large Files when nothing was
  found. It cleans nothing. One
  drop is answered once, until the disk has been 10% above the level or a week has passed, and two such scans are at least a day apart;
  picking a step again starts afresh. It needs TinySift open, in the menu bar at least, and waits while you use the app, while something
  else runs and for a day after you change a tick or clean. If TinySift still has to ask about Full Disk Access, it waits for your first scan
  ([watch](../../macos/Sources/Tiny/LowSpaceWatch.swift)). Where no
  notification can be shown, the app shows the message itself ([rule](../../macos/Sources/Tiny/LowSpace.swift)).
  While you have never changed that step, a Smart Clean that frees space offers it under its result: **Turn On** picks **Ask me** and lets macOS
  ask about notifications; once you press it or **✕** it is not offered again ([offer](../../macos/Sources/Tiny/LowSpaceInvite.swift)).
  The page also has **Build output is idle after** (**7 days**, **14 days** or
  **30 days**, 7 by default), **Use Trash for rebuilt items** and **Kept paths** (see **Manage Rules…** below). The number is how many days
  without edits, commits or uncommitted changes make a project's build output idle: a project is in use up to and including that
  many days. For a git worktree Smart Clean waits a day, or 4 hours once its branch is merged, whatever the number;
  a Python environment in one waits the chosen days too. Choosing another number discards the results you have and the last-scan figure, because both were sorted by the old
  one: Smart Clean asks for a new scan before it cleans anything. **Use Trash for rebuilt items** is off by default; on, caches and
  project build output go to the Trash instead of being deleted for good, and a scan selects only what goes to the Trash. A pnpm store is always pruned by pnpm, for good:
  other folders link into it, so it cannot be moved. Off, a
  `~/Library/Caches` folder no installed app or known tool claims still goes to the Trash, as do Hugging Face and LM Studio models:
  nothing makes them again by itself, so a scan never ticks them and you tick them in Review. **Delete your files for good too** starts Smart Clean's
  confirmation with its **Also delete … for good** box ticked. That box deletes this Clean's files among old downloads, screenshots and Mail
  attachments in place of moving them to the Trash; it names every one of them, holds for that Clean only, and touches nothing already
  in the Trash. What else would go to the Trash still does: Xcode archives, saved offline data and any other
  folder of yours, files whose name looks private, models and what no app claims ([tick](../../macos/Sources/Tiny/DeleteForGood.swift)). Emptying the Trash, a tool's prune or removal (Homebrew, rustup), system simulator caches and
  simulator-runtime removal stay permanent. Changing the switch never
  changes what is selected or starts cleanup. The idle-days and Trash rows are off while a scan, a
  clean or another action runs.
  The page also has **Smart Clean groups**
  and **Folders to leave alone** ([panels](../../macos/Sources/Tiny/CleanChoicesPanels.swift)). A group that is off is not listed, selected,
  counted or cleaned by Smart Clean; one group always stays on. **App Caches** takes **Caches of unknown apps** with it. **Leave Out of Smart Clean** in a group's right-click
  menu on Smart Clean's sheet turns it off too, and the sheet then says how many are off, with a way back. Nothing in a folder on the second list
  is listed by Smart Clean, Projects, Browsers, Large Files or Duplicates. Changing that list discards what those pages found, so each asks for a new scan.
  Storage still counts the folders, uninstalling an app does not read the list, and your home folder or one above it cannot be added.
  **Reset all settings** turns every group on and keeps the folders. Neither can be changed while a scan, a clean or another action runs, and the folders
  not while Browsers still offers **Undo**.
  **Search for projects in** ([rules](../../macos/Sources/Tiny/ProjectFolders.swift)) adds folders of your home where scans
  look for projects beside the ones they look in already. A folder outside your home or on another disk, a link, a cloud app's folder and a folder that
  holds what macOS, apps or tools keep are refused with the reason. A folder that goes away stays in the list, marked, until you remove it, and
  **Reset all settings** keeps the list. The next scan uses it.
- **Permissions** shows existing observations; **Updates** shows the updater controls and what is new in the latest release; **About & Support**
  opens the User Guide, Privacy Policy or problem-report form only when requested. **Star** stars TinySift's GitHub
  repository with your account when the GitHub CLI (`gh`) is installed and signed in; the app never reads or keeps the
  sign-in. Without it, or when it fails, the repository page opens in your browser. Nothing runs until you click.
  A Smart Clean that frees space with no warning under the figure also offers it under the figure, unless the low space offer is there; once you press **Star** or **✕** it is
  not offered again ([star](../../macos/Sources/Tiny/GitHubStar.swift)). The app's name, version and build sit at the
  foot of the Settings sidebar; a missing one is explicitly unavailable.

**Manage Rules…** opens the existing Kept paths dialog across Settings; its **Remove Rule** action changes protection,
not the files.

## Menu bar

The item shows the TinySift logo, with an orange dot on its corner when the startup disk is almost full. In Settings › Menu Bar you
can instead show up to two readings in the bar (CPU, Memory, Network, Free disk, Agent limit, Battery or Heat), each on one line: the
reading's icon (a chip for CPU, a memory stick for Memory, a drive for Free disk, a battery filled to its charge, a
thermometer), or the agent tool's logo, then the value; Network shows its download over its upload. A value turns orange or red,
with a dot on its icon's corner, only at its warning or critical level. When the startup disk is almost full, the readings
stay as you chose them: an alert drops under the item once, and the tooltip says it. A
reading with no measurement shows a dash. Hover the item for a tooltip naming each reading. Everything below, the popover and the right-click menu, works the same in
every style.

Click the item for the [popover](../../macos/Sources/Tiny/MenuBarBoardFrame.swift): a small board, 470 pt wide and as tall as its
content, up to 660 pt, or the screen's visible height less 34 pt where that is shorter. Its figures come from the same readings as
the window's. Top to bottom:

- **TinySift**, a search field and a gear that opens Settings. Typed text replaces the tiles and the list with matches, apps first and then
  lone processes; a result's **Details** opens it on CPU, and its **Quit** asks in the window first.
- One dark strip of tiles in three rows:
  - **Smart Clean**: what the last scan found and how old it is, or "No cleanup scan yet"; after a Clean, what it freed or moved to the Trash. It turns blue while
    the scan has something ticked, and opens Smart Clean's Review. A scan from before this launch is gray, and the round button on it opens the window and
    scans again.
  - **CPU** (share of the whole Mac and the busy cores), **Memory** (GB in use and their share) and **Disk** (free space,
    with a dot for every 2% used). CPU and Memory open their board popovers; Disk opens its sheet.
  - The agents: two limits, each with the share left, when it resets and how many of its sessions run; with one limit, the **Agents** tile
    beside it. With none of either, "No agents running".

  A reading at warning or critical shows its figure in orange or red with a small triangle after its name.
- **Top apps**: up to five apps, busiest first, each with its CPU as a share of the whole Mac (15% is 15% of every core together,
  not of one) and its memory. A row opens that app on CPU; under the pointer or keyboard focus it shows **Quit**, which
  asks in the window first. A shorter popover shows fewer rows.
- A footer: a green **Normal**, or the worst warning in words, such as "Startup disk getting full", "CPU busy" or "Codex limit
  low", orange or red as it is a warning or critical; then **Open TinySift**. The words are not a button.

Nothing in the popover cleans, and nothing in it scans or quits by itself: tiles and rows open the window, a scan runs there, and **Quit** asks there
first. The popover has no Network or Battery surface.

Right-click or Control-click the logo for a [menu](../../macos/Sources/Tiny/MenuBarMenu.swift): **Open TinySift**,
**Smart Clean…** (opens Smart Clean without scanning), **Settings…**, **Open at Login**, **Check for Updates…**, **Report a
Problem…** and **Quit TinySift**. It works while the window is closed.

## The board

- **Disk**, on Clean, and **CPU** and **Memory**, on Monitor, read live and never scan: **Disk** shows the GB free, with an orange triangle after its name once 85% of the disk is used (**Disk warning at**, where Settings has it), **CPU** the
  share in use and **Memory** the GB in use. CPU and Memory open a [popover](../../macos/Sources/Tiny/BoardPopover.swift) under their tile with the top five apps
  and agents (an app has Quit on hover or keyboard focus, TinySift itself does not) and **Open in Activity Monitor**. CPU's and Memory's also draw the whole Mac over
  **1h**, **24h** or **7d** and say [which app was behind it](../../macos/Sources/Tiny/AppHistoryDetail.swift): press a moment on CPU's chart, or **Show peak**, and the list
  is that moment's until **Back to now**; Memory's lists the apps that grew the most. Memory's also says macOS's memory
  pressure and the swap in use. The record, a day by the minute and a week by the quarter hour, holds the use of the whole Mac and its battery, and for the apps, background processes and agent sessions using the most their name, location or folder, process number for a session, and CPU, memory and energy use; it stays in a
  [file on this Mac](../../macos/Sources/Tiny/AppHistoryKeeper.swift). Disk opens [its sheet](../../macos/Sources/Tiny/BoardDiskSheet.swift): what fills the disk by
  group, one level down into a group's ten largest items. Applications, Documents and Developer each lead to the tools
  that clean what they hold; macOS says there is nothing to clean. In Applications an app's row shows **Uninstall…** under the pointer or on keyboard focus,
  which opens that app's review; an app TinySift will not uninstall shows the reason instead. A folder there opens its own level in place, with Back (⌘[); the
  header's **⋯** adds **Choose Folder…**, which measures a folder you pick, and **Search Folders**. A folder's right-click menu
  offers **Clean Inside This Folder** (Smart Clean's Review for that folder) and **Find Large Files Here**.
  APFS copies that share their space count once in the level shown, so a folder can read more once opened than in the list it is in
  ([sizes](analyze.md#reading-the-list)).
- The [**Trash**](../../macos/Sources/Tiny/TrashTile.swift) tile beside **Disk** shows what the Trash holds, or *Needs access* until you allow
  Full Disk Access. Click it to empty the Trash: a confirmation counts what goes, names the largest items and offers **Open Trash in Finder**,
  and Finder then empties it, iCloud Drive's and other disks' Trash included. The tile shows only the Trash on this Mac's own disk. Its size and the
  Disk's change when a clean ends. When a clean ends, dots fly from the cleaned tile: to the Disk when 100 MB or more was
  deleted, to the Trash when 100 MB or more was moved. If you are in another app when it ends, they wait until you are back. An open sheet [steps aside](../../macos/Sources/Tiny/BoardFlight.swift) for them and comes back. It stays, and the tiles light up when it closes, after a clean that was stopped, with VoiceOver on, or while you type in it or a question in it waits. With Reduce Motion on, only the figures change.
- The **Clean** tab holds everything that frees space: **Smart Clean**, then **Projects**, **Large Files**, **Duplicates** and **Browsers**, each with its own scan and sheet. **Scan this Mac** on the **Smart Clean** tile opens its sheet and scans there (the first scan asks about
  Full Disk Access in that sheet; closing it leaves the scan running, on the tile). The tile then shows everything it found over how much of it is ticked, as in **2.8 GB ready to clean** (**Review and clean** with nothing ticked), turns
  [blue](../../macos/Sources/Tiny/CleanHighlight.swift) while something is ticked to clean, and opens the
  [Review sheet](../../macos/Sources/Tiny/BoardReviewSheet.swift), where you tick groups and items and press the one **Clean**. The sheet leads with
  what the scan [found](../../macos/Sources/Tiny/BoardReviewSummary.swift) and how much of it is ticked, the green part of its bar, and ends with the names of the groups that had nothing to clean.
  The groups come in two lists: **Ready to clean**, where the scan ticked something, and [**Also found, not selected**](../../macos/Sources/Tiny/FoundMore.swift),
  which waits for you: simulator systems Xcode can download again, those your simulators use included (one nothing uses that you installed over 90 days ago is ticked), caches no app claims, packages `npx` downloaded, a pnpm
  store, which joins the total only once ticked, and what open apps hold. Simulators that use a deleted system stop working until Xcode downloads it again.
  With Xcode on this Mac, [**Xcode build files**](../../macos/Sources/Tiny/SidebarFound.swift) has a line there too: its size from the last **Projects** scan, in no
  total (no size when that scan is over 7 days old, or Xcode was open during it), and **Show**, which opens **Projects**, where you clean it.
  Simulators whose system is gone are listed by name and system in **Xcode & Simulators**. Deleting one deletes its apps' data for good, so the group's
  [box](../../macos/Sources/Tiny/CleanHeadroom.swift) ticks them only while the group is open and nothing in it is ticked, and lists them all as it does. Closed, it
  ticks what else the group holds, or opens the group when there is nothing else.
  A group the scan did not tick says [what it is](../../macos/Sources/Tiny/CleanCatalog.swift) after its name; hover any other to read it. In a group of
  caches each row is [called by its app](../../macos/Sources/Tiny/BoardReviewColumns.swift), with the app's icon; hover it for the folder. Open a group that needs a decision, such as your files or
  AI models, and its first line, **After cleaning:**, says [what follows](../../macos/Sources/Tiny/CleanReviewPanelCopy.swift).
  The [tick box beside **Clean**](../../macos/Sources/Tiny/BoardReviewModel.swift) at the foot ticks every group but projects in use, simulator systems, `npx` packages, a pnpm store and caches no app claims, or clears them all when those are ticked; like the groups' ticks, it waits
  while a scan or a clean runs. Clean leaves the caches of open apps alone, and you need not quit any: its confirmation says how many
  it skips and how much they hold. **Show** lists them, and **Quit…** beside one quits it, scans what it held and asks again (a tool a build uses has no button); a folder's Smart Clean has no such line
  ([open apps](../../macos/Sources/Tiny/SmartCleanHeldCaches.swift)). An item you untick stays, and so does a ticked folder that holds it. Closing the sheet before the
  confirmation appears cancels that Clean. A scan [ticks](../../macos/Sources/Tiny/CleanCatalog.swift) what comes back by itself or with one
  install command, test browsers (Playwright, Puppeteer, Cypress), old Codex releases, Rust toolchains no project names,
  Xcode's device support for older OS versions and iPhone and iPad updates included; the confirmation names what you install again yourself, with the command. AI models, old Node
  versions, Android's SDK, macOS installers, simulators with no system left, a pnpm store, `npx` packages, caches no app claims, your files and the Trash wait for your tick.
  **Project Output** is what builds and installs left in your projects (`node_modules`, `target` and the like). A scan ticks the folders of
  projects nobody works on ([rule](../internals/clean.md#project-build-output)); open the group for the rest. **Not in git** and **Hard to
  get back** (files changed after install, or slow or hard to download again) wait for a tick of their own, and the confirmation names what is hard to
  get back in orange. **Recent Projects**, the last group, is build output in use: no scan ticks it and the total leaves it out.
  Device support comes back only when a device on that OS version connects, and an update only while Apple offers it. While a scan or a clean runs, only the tile's round **Stop** button stops it; a click anywhere else on the tile opens the sheet, which lists each group and where it stands.
  Once pressed during a clean, the tile says *Stopping…* until the item
  under way is done. After a run the
  [result sheet](../../macos/Sources/Tiny/BoardResultSheet.swift)
  says what was freed, what moved to the Trash and what stayed. What moved still takes up space, so a row offers **Empty Trash…**, or
  **Review Trash…** when the Trash also held older items; the confirmation then puts those apart. Large Files, Duplicates, Projects,
  Browsers and Applications offer the same after a move. Once emptied from there, the app says how much was freed. The Review sheet then
  [leads on](../../macos/Sources/Tiny/SmartCleanNextStep.swift): what the clean freed, with **Show Result**, stands over what is left, and with nothing ticked its blue
  button is **Select** with a size, which ticks what apps and tools make again and cleans nothing by itself, or **Done**.
  Until the next scan the tile
  says what that clean deleted for good (*13.7 GB freed*) over what it left in the Trash or what is left to review; a clean that only moved
  things says *2.3 GB moved*. When the scan could not read some folders, both sheets say so and offer **Allow Full Disk Access** while macOS does not grant it; the result names the groups,
  and the Review sheet lists them with why when you open its line
  ([rule](../../macos/Sources/Tiny/LookSmartCleanModel.swift)). After you allow it, scan again: the line describes the scan you are looking at.
- **Apps** and the agent tiles on **Monitor** show their figures and limits; a limit at 10% or less is orange. A [tool's tile](../../macos/Sources/Tiny/BoardTile.swift) with no
  figure says where it stands: *Not scanned yet*, *Scanned 9 days ago* once its last scan is older than
  7 days, *Scan stopped*, or *Needs access* (Browsers without Full Disk Access); click it to open the tool and scan there. A scan that found nothing still says *Nothing to clean* after
  TinySift restarts. The **Agents** sheet lists the limits and the running sessions by
  repo. The **Agents** tile counts the running sessions, says how many are working, and opens that sheet. A session line there opens the session's
  [popover](../../macos/Sources/Tiny/BoardSessionPopover.swift): its folder and branch, its CPU in cores, how long it ran, its CPU
  time and memory, its ports, PID and parent, its five busiest processes, and **Open Folder**, **Copy Path** and **Quit…**, which asks
  first. Force Quit stays in the session line's **⋯**, and every process in the full process list.
- The **Login Items** tile, on **Apps**, opens the [Login Items sheet](../../macos/Sources/Tiny/BoardLoginItemsSheetView.swift): how many of the
  items that start on their own are on, with a bar of those running now, waiting and off, then **Open at login** and **In the
  background**, ten items each before **Show N more**. Each item is [called by its app](../../macos/Sources/Tiny/ReadableName.swift), or by its program where no app owns it, and says when it
  starts and whether it runs, with a green dot. Hover its name for its label and what it runs. It has a switch that acts at once. A turned-off item gets **Undo**
  on the line under the header, which stays until **Refresh** (⌘R) or the next switch, closing the sheet included. An item in Documents, Desktop, Downloads, a cloud folder or another volume is
  opened only once this sheet is, so macOS may ask for that folder then, and it says *Not checked* until its signature is read. A lock marks an item TinySift cannot switch: its switch says why, and for an
  item System Settings can switch it offers **Open Login Items**. **System Settings** in the header opens Login Items there.
- **…** › **Edit Board** arranges the tab it is opened on: drag a tile anywhere in the tab, or hide and show it; the others close up, so no gap is
  left. A tile hidden before the tabs came stays hidden; the order starts new.
- [Tiles](../../macos/Sources/Tiny/BoardGrid.swift) come in three sizes. The large ones show more: **Smart Clean** its three largest groups, **Disk** a colored
  bar of what fills it, **Applications** the icons of the eight largest apps, **CPU** its last hour, and the first agent limit a second window.
  A medium tile shows [what its figure counts](../../macos/Sources/Tiny/BoardTileMarks.swift) as icons: the apps with an update on **Updates**, the browsers with something to clean, the kinds of your largest files.
- **Apps** also has **Updates** and **Leftovers**, two doors to the Applications sheet. [**Monitor**](../../macos/Sources/Tiny/BoardMonitor.swift) also has **Battery**,
  **Heat**, **Network** and **Ports**. Each tile opens [its own popover](../../macos/Sources/Tiny/BoardMonitorPopovers.swift), charts over time are drawn in small grains, Battery's lists what used the most since the charger was unplugged, and the words a tile leaves out show under the pointer.
- **Scan Everything** is on Clean, and the disk's warning chip on the other tabs. An orange dot on another tab means something there runs low: the
  disk, the battery, the heat or an agent's limit.
- What a [scan from before this launch](../../macos/Sources/Tiny/LastScanLook.swift) found is gray, with a clock and its age; the round button on
  **Smart Clean** scans again, and a sheet's list stands under **Results from 2 days ago** with **Scan Again**.
- **Disk**'s bar has a color for each group of the last [measurement](../../macos/Sources/Tiny/BoardDiskBar.swift), with the change over the last week beside the
  free space. Its sheet has two lists, **Space Used** and **What Changed**: what grew and what shrank since a day or a week ago, with **Review** where
  a tool can clean it. For that TinySift [measures the disk by itself](../../macos/Sources/Tiny/DiskMeasureSchedule.swift) about once a day, only on
  mains power, with Full Disk Access, while nothing else runs and you are not in the app; it stops when you come back. The measurements of a week stay on
  this Mac.

### Sheets

Large Files, Duplicates, Projects, Browsers, Applications (with Uninstall and updates), Agents, Login Items and the full
process list open as sheets over the board; so does Docker, in development and canary builds only
([switch](../../macos/Sources/Tiny/DockerPageSwitch.swift)). A link to a page the board has no drawing for keeps the board and shows a
toast, `<Page> isn’t on the board yet.` ([rule](../../macos/Sources/Tiny/AppStateBoard.swift)).

**Applications** lists your apps with their kind, when you last used each (hover the name for the date), its size and, at the right, **Update** where there is a newer
version ([list](../../macos/Sources/Tiny/BoardApplicationsSheetView.swift)). A green dot after a name says the app is running. Under the pointer or on keyboard focus a row shows **Uninstall…** and its other
actions over its kind and last use. The sheet looks for newer versions when it opens, at most every 6 hours, and on **Check for Updates**, with or without Homebrew.
**Update** replaces an app that has its own update feed, once its developer's signature checks out; an app Homebrew installed is updated
through Homebrew. An Electron app that updates from its developer's public GitHub releases or web folder, such as T3 Code or Orca, is
replaced too: TinySift takes the file the app's own updater would ([rules](../../macos/Sources/Tiny/ElectronFeed.swift)) and installs it only
when its hash matches, the same developer signed it and macOS's Gatekeeper accepts it
([checks](../../macos/Sources/Tiny/ElectronAppUpdateLive.swift)). For an app from the App Store, or any other that updates itself, it shows
the new version and opens the store or the app. An
open app is not updated. An app with no known source has no **Update**
([sources](../../macos/Sources/Tiny/AppReleases.swift)). **Uninstall…** on a Homebrew app moves it to the Trash, then has Homebrew take
it off its list. When Homebrew needs your password or would remove more than the app, nothing moves and the sheet gives the command.

A sheet that has to wait shows what runs, how far it is and a button to it, such as **Show
Updates**. **Scan When Done** leaves its scan to start by itself once that ends; **Cancel Scan** takes it back, and quitting TinySift
drops it. Only scans start this way: TinySift never cleans, moves or updates anything after a wait. Large Files, Duplicates, Projects
and Browsers can scan while Homebrew updates apps ([rules](../../macos/Sources/Tiny/WaitingStates.swift)).

Applications also has **Leftovers**: files in `~/Library` from apps no longer on this Mac, each under the app's name, or
the best name its identifier gives (hover for the identifier), with
their size and last change ([rules](../internals/clean.md#the-desktops-checked-uninstall)). Files show here only once nothing in
them has changed for [14 days](../../crates/tiny-core/src/uninstall/gone.rs), so those of an app you just removed come later. The
**Leftovers** tile keeps [the size the last scan found](../../macos/Sources/Tiny/SidebarFound.swift) for 7 days, in gray with its age once it is
a day old or TinySift was opened again; a scan that found nothing then leaves only its age. Below them, **Check these yourself** shows what may still
be in use, or hold your documents, with the reason: other apps of the same maker are installed, the app's container holds something you may have made, or only a folder's name is known. Those can be opened in Finder,
never moved. Tick an app and **Move to Trash…** moves the files found for it,
after a confirmation; nothing starts ticked. TinySift scans again first and leaves an app that is back, was used, or is held by a kept path. App containers are checked
only with Full Disk Access, and without it nothing can be moved. Folders that apps share (group containers) are left out. An app on a drive that is not connected can be listed too.

Large Files, Duplicates, Projects and Browsers keep their [last list](../../macos/Sources/Tiny/KeptList.swift) after you quit TinySift, for 7 days
from its scan. It is for reading, in gray and with no ticks: scan again to choose what to clean. The old list stays in sight while that scan
runs. TinySift keeps it in `~/Library/Application Support/com.mxrsv.tinysift/last-lists/`: names, folders, sizes and the reason on each row, at most
500 rows a tool, and for Browsers only the browser, the profile's name and its size. Only your account can read it, Time Machine leaves it
out, and it is never sent anywhere. **Reset all settings** deletes it.

**Scan Again** in Large Files replaces the list only when the scan finishes. Stop it, or let it fail, and the earlier list comes back with
its ticks and the last move's **Undo** ([rule](../../macos/Sources/Tiny/LargeFilesState.swift)).

A file can be in more than one list. What Smart Clean, Projects, Large Files or Duplicates removes leaves the other lists, their sizes and
the **Scan Everything** total at once, with no new scan; the **Undo** of Large Files or Duplicates brings it back there, not ticked, unless
that list was scanned again in between. When the copy Duplicates was keeping is the one you moved, the copy TinySift suggested, or else the
first one left, is kept instead and you tick the group again. Copies that share their space and folders that lost a file wait for the next
scan, and a copy leaves Large Files with its original ([rule](../../macos/Sources/Tiny/FilesMoved.swift)).

A tool at work says so on its tile: **Cleaning · 3 of 12** or **Moving 2 of 3** over a bar, and
**Measuring** with the count on Disk. **Scan Again** in Large Files, Duplicates, Projects, Browsers and Docker, and **Measure Again** in
Startup disk, keep the last list on the sheet, dimmed and to look at only, until the new scan finishes. If Docker
is off by then, its sheet says so instead ([rule](../../macos/Sources/Tiny/BoardRunning.swift)).

Large Files searches your git projects too ([rules](../internals/clean.md#large-files)): it lists a large file only when git does not track it (`git has no copy`). It lists files of any age, with an age filter beside the
size filter, and shows a document kept as a folder, such as a Logic project, as one row. With Full Disk Access it also shows how much your Photos,
Music and TV libraries take, to look at only; without it TinySift does not look inside them, so a scan never makes macOS ask for your photos.
Media kept outside a library is listed like any other file.
**See what and why** at the end of the list names the places it leaves out.

## Permissions

The first time TinySift opens on a Mac, a few [cards](../../macos/Sources/Tiny/GuidedClean.swift) show how a scan and a Clean go, ask
whether to share anonymous usage, and offer Full Disk Access. They scan and remove nothing; **Skip** closes them, and **Show Welcome** in the
**…** menu brings them back. If you do not allow access there, TinySift asks once more at the first Smart Clean scan,
and says that without it macOS asks about places such as Desktop, Documents and Downloads one by one
([state](../../macos/Sources/Tiny/PermissionState.swift), [guides](../../macos/Sources/Tiny/PermissionSheets.swift)).
Choose **Allow Full Disk Access** at that scan and the scan you pressed runs by itself once TinySift reads the access, within 30 minutes:
when you come back from System Settings, with the guide still open or already closed, or after macOS quits and reopens TinySift.
A guide opened from Settings never starts a scan.

Without access macOS can keep Chrome's and Safari's data private. When a scan finds nothing in the browsers it could read, the **Browsers**
tile then says **Needs access**; its sheet names the browsers it could not read, or marks them in the list, and
offers the way to allow it ([rule](../../macos/Sources/Tiny/BrowsersModel.swift)).

**TinySift → Settings… → Permissions** (⌘,) lists both permissions with what macOS currently reports:

- **Full Disk Access** lets scans read protected folders. TinySift can only test a read of
  one protected folder, so a pass reads "Access observed" and never promises a complete scan. While it does not read as granted, **Quit &
  Reopen TinySift** starts a new copy and quits this one, for the restart macOS asks for after the switch changes
  ([rule](../../macos/Sources/Tiny/AppRelaunch.swift)). It waits while Clean, a scan or another action runs and says why; if work begins
  while the new copy starts, both stay open and the row says this copy stays until that work ends.
- **Finder Automation** lets TinySift ask Finder to empty the Trash and to move an uninstalled
  app's items to the Trash; Clean moves items to the Trash itself. macOS asks the first time a
  confirmed operation needs Finder; TinySift never asks at launch or while scanning.

Each guide names the running app (TinySift Dev for a local build), gives the System
Settings route when the button does not open the right pane, and has **Check Again**.
The Full Disk Access guide is three steps: open System Settings, click **+** and add TinySift (or turn it on if it is listed), and
choose **Bypass System Protections** if macOS asks. macOS 27.3 and later no longer take an app dragged into that list, and access to
chosen folders only leaves scans incomplete.
A guide opened from Settings closes when you go back to the board or close the window.
Opening System Settings or returning to TinySift never counts as granted, starts a scan or
repeats a move. TinySift does not poll: it looks again when Settings or a guide opens, when
you return to the app, and after a Finder denial. A development build and the released app
are separate entries in System Settings.

## While a scan or a clean runs

Your Mac stays awake until it ends, also with TinySift's window closed: a scan you started, and every clean, move, Undo, uninstall or
update ([rule](../../macos/Sources/Tiny/KeepAwake.swift)). The display still turns off, and closing the lid or choosing Sleep still puts
the Mac to sleep. A scheduled scan, a low-space scan and the daily disk measurement keep nothing awake.

## If TinySift stops mid-action

If TinySift quits or crashes while a Quit, Force Quit, Clean, uninstall or Leftovers move is running, the next
launch shows a notice that the result is unknown. Check the target or the Trash yourself;
TinySift never repeats an action on its own.

## Reporting a problem

**Help → Report a Problem…** and the menu bar item's right-click menu open a new issue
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
