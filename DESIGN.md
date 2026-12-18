---
name: TinySift
description: Native macOS menu bar app that shows what is slowing the Mac and clears what your tools rebuild.
# A machine-readable copy of the tokens, for tools that read the DESIGN.md format. The sources are
# macos/Sources/Tiny/Palette.swift, Theme.swift and TypeScale.swift for the app, and the website's
# token stylesheet (`site-` keys). Change this block with the source.
# A colour key with no suffix is the dark appearance; `-light` is the same token in light.
# Data outside the stats pages, severity and status are macOS system colours (Blue, Orange, Red,
# Green), so they have no fixed value and no key here.
# These are the older colour tokens; `Theme.Look` (Palette.swift) is the active app colour set.
colors:
  window: "#1A1A1D"
  panel: "#1F1F22"
  panel-light: "#F3F3F5"
  tile: "#262629"
  tile-light: "#FFFFFF"
  tile-raised: "#2C2C30"
  card-line: "rgba(255, 255, 255, 0.12)"
  card-line-light: "rgba(0, 0, 0, 0.08)"
  hairline: "rgba(255, 255, 255, 0.075)"
  hairline-light: "rgba(0, 0, 0, 0.08)"
  text: "#F1F3F5"
  text-light: "#0A0A0A"
  text-secondary: "#B0B7BE"
  text-secondary-light: "#3F3F3F"
  text-muted: "#868E96"
  text-muted-light: "#6B6B6B"
  chip-ink: "#D6DADF"
  chip-ink-light: "#3A3F45"
  primary: "#F1F3F5"
  primary-light: "#0A0A0A"
  primary-ink: "#0A0A0A"
  primary-ink-light: "#FFFFFF"
  primary-hover: "#FFFFFF"
  primary-pressed: "#D3D6DA"
  destructive: "#B33A32"
  reading: "#479CF1"
  reading-light: "#0073CA"
  reading-warning: "#E99541"
  reading-warning-light: "#B3621E"
  reading-critical: "#E3645E"
  reading-critical-light: "#BA3E3C"
  reading-ink: "#12160A"
  lane: "#0A6FC2"
  quit: "#3E6DB0"
  force-quit: "#B5463F"
  clean-amber: "#C58302"
  clean-amber-light: "#A86D00"
  clean-blue: "#3983DE"
  clean-blue-light: "#1F6FCC"
  clean-pink: "#D0507E"
  clean-pink-light: "#B8395F"
  agent-claude: "#D97757"
  agent-codex: "#7A9DFF"
  agent-antigravity: "#3186FF"
  site-stage: "#0F0F0F"
  site-stage-light: "#F5F5F5"
  site-surface: "#181818"
  site-surface-light: "#FFFFFF"
  site-foreground: "oklch(0.985 0.001 106.423)"
  site-foreground-light: "#0A0A0A"
  site-background: "oklch(0.147 0.004 49.25)"
  site-background-light: "#F5F5F5"
  docs-primary: "#3D75AC"
# App sizes are design sizes; the app draws every font at 90% of them (TypeScale.factor).
# Weight is named by role, three weights only (TypeScale.Weight): `title` Semibold for
# titles and key figures, `value` Medium for a value standing alone and a control's label, `text` Regular for the rest. Every
# number draws in SF Pro Rounded (LV-T1). No text draws under 10 pt (LV-T3) and every weight is its role's, except where a site
# keeps the older type values (`lookV2: false`: the menu bar popover, sheets, dialogs, the welcome page). Policy test:
# scripts/test-native.sh.
typography:
  micro:
    fontFamily: "SF Pro"
    fontSize: "10px"
  caption:
    fontFamily: "SF Pro"
    fontSize: "12px"
  body:
    fontFamily: "SF Pro"
    fontSize: "13px"
  label:
    fontFamily: "SF Pro"
    fontSize: "14px"
  lead:
    fontFamily: "SF Pro"
    fontSize: "15px"
  heading:
    fontFamily: "SF Pro"
    fontSize: "17px"
  subfigure:
    fontFamily: "SF Pro"
    fontSize: "19px"
  title:
    fontFamily: "SF Pro"
    fontSize: "22px"
  figure:
    fontFamily: "SF Pro"
    fontSize: "28px"
  total:
    fontFamily: "SF Pro"
    fontSize: "34px"
  hero:
    fontFamily: "SF Pro"
    fontSize: "42px"
  display:
    fontFamily: "SF Pro"
    fontSize: "52px"
  number:
    fontFamily: "SF Pro Rounded"
    fontWeight: 600
    fontFeature: "tnum"
  site-display:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "80px"
    fontWeight: 600
    lineHeight: 1
    letterSpacing: "-0.03em"
  site-headline:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "48px"
    fontWeight: 600
    lineHeight: 1.04
    letterSpacing: "-0.02em"
  site-title:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "28px"
    fontWeight: 600
    lineHeight: 1.1
    letterSpacing: "-0.01em"
  site-lead:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "21px"
    fontWeight: 400
    lineHeight: 1.381
    letterSpacing: "0.011em"
  site-body:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "17px"
    fontWeight: 400
    lineHeight: 1.4706
    letterSpacing: "-0.022em"
  site-callout:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: 1.4286
    letterSpacing: "-0.016em"
  site-footnote:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.3334
    letterSpacing: "-0.01em"
rounded:
  control: "8px"
  group: "12px"
  panel: "14px"
  dialog: "20px"
  tile: "22px"
  pill: "9999px"
spacing:
  s1: "4px"
  s2: "8px"
  s3: "12px"
  s4: "16px"
  s5: "20px"
  s6: "24px"
  cluster: "8px"
  gap: "12px"
  card: "12px"
components:
  button-forward:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primary-ink}"
    typography: "{typography.body}"
    rounded: "{rounded.pill}"
    height: "36px"
    padding: "0 16px"
  button-forward-hover:
    backgroundColor: "{colors.primary-hover}"
  button-forward-pressed:
    backgroundColor: "{colors.primary-pressed}"
  button-quiet:
    textColor: "{colors.text}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    height: "28px"
    padding: "0 12px"
  button-quit:
    backgroundColor: "{colors.quit}"
    textColor: "#FFFFFF"
  button-force-quit:
    backgroundColor: "{colors.force-quit}"
    textColor: "#FFFFFF"
  tile:
    backgroundColor: "{colors.tile}"
    rounded: "{rounded.tile}"
    padding: "{spacing.s5}"
  stats-card:
    backgroundColor: "{colors.panel}"
    rounded: "{rounded.group}"
    padding: "{spacing.card}"
  chip:
    textColor: "{colors.chip-ink}"
    typography: "{typography.caption}"
    rounded: "{rounded.pill}"
    height: "22px"
  detail-panel:
    backgroundColor: "{colors.tile-raised}"
    width: "400px"
  confirm-dialog:
    rounded: "{rounded.dialog}"
    width: "280px"
  site-button-capsule:
    backgroundColor: "{colors.site-foreground}"
    textColor: "{colors.site-background}"
    rounded: "{rounded.pill}"
    height: "40px"
    padding: "0 20px"
  site-button-capsule-line:
    textColor: "{colors.site-foreground}"
    rounded: "{rounded.pill}"
    height: "56px"
    padding: "0 32px"
---

# Design language

The visual guidance for TinySift: the approved colour system, room for each surface to evolve,
and shared motion rules.

## Colour

Since 2026-10-20 the app and the home page share one colour system.

- **The app** uses a neutral primary and the macOS system colours (see
  [App colour](#app-colour-since-2026-10-20) below). It no longer uses the clear-blue ramp.
- **The home page** follows the app in full (chosen on 2026-10-20): the
  same neutral primary, system Blue data, severity tones and canvas glow in its `.theme-dark` tokens.
  Since 2026-10-24 it also shares the app's Stage: a near-black `--stage` ground where each section is
  one lit object (beam, floor pool, rim light) in the waiting states' stage tones
  (`--clean-*` mint→cyan, `--storage-*` purple→pink, `--apps-*` orange). Tones mark identity, never
  severity, and text never takes them; what moved to the Trash stays system Blue.
- **The website has two themes** (since 2026-11-20). Dark is the default; light is the visitor's choice, made with the
  header's switch and kept for the next visit. The system's appearance is
  not read. Every surface in a `.theme-dark` scope follows the theme: the scope's tokens have a dark and a light column,
  and a component names a token, never a theme. The app stage follows
  the page's theme too, so the drawn window has a light column although the app ships dark only; those are
  the site's values, not the app's. No section inverts inside a theme.
  /privacy and /terms have one theme and no switch.
- **`/docs`** stays light and keeps the [clear-blue ramp](#docs-ramp-clear-blue) for links, focus rings
  and its navigation tint until it follows. Changing a website surface's primary colour requires an
  explicit maintainer decision.

### App colour (since 2026-10-20)

Since 2026-11-17, `Theme.Look` in [`Palette.swift`](macos/Sources/Tiny/Palette.swift) is the app's one colour set:
new UI names its tokens, not the older ones below. Older tokens map to `Theme.Look` values (`Theme.reskin`).

Decided on 2026-10-20 and implemented in [`Palette.swift`](macos/Sources/Tiny/Palette.swift). It replaces the clear-blue
brand colour, the light step 300 forward button of 2026-10-15 and the custom status hex pairs.

- **Primary is neutral.** Near-white on dark, near-black on light, for the forward button, the secondary
  outline, the toggle, the checkbox, the selection fill and the tab underline. A view takes the
  tokens, never a hex: `Theme.accentFill` and `accentInk` (ink on it), `Theme.ink`, `Theme.selection`,
  `Theme.outline`. Red is the destructive face (`Theme.destructiveFill`) and appears only on Force Quit
  and final destructive confirmations.
- **Data is system Blue** (`Theme.data`): the chart line, bars, rings, and Storage's strip, whose ranks step from system Blue toward the tile
  ([`StorageTone`](macos/Sources/Tiny/StorageReportView.swift)). What moved to the Trash is data too: Moved is Blue in the
  hero bars and in the uninstall report's result rows, while Failed and Skipped keep red and orange with their symbol
  and word ([`ReportOutcome.fill`](macos/Sources/Tiny/UninstallReportParts.swift)). Blue never carries
  severity; outside data it appears only in info banners and notices (`Theme.info`), the chosen sidebar row, the Clean intro
  card's wash and the canvas's faint corner glow ([`Backdrop`](macos/Sources/Tiny/Theme.swift)).
  The Clean screens are one exception: their data takes a tone per screen, not Blue
  ([Clean screens](#clean-screens)). The stats pages are the other: since
  2026-11-11 every reading's data there is one softer blue `#479CF1` that turns orange or red with a state (Reading
  colours and label chips, below). System Blue for data holds for the screens outside the stats pages: Clean's report
  and Uninstall. The menu bar popover follows the board's colour roles ([Menu bar popover](#menu-bar-popover)).
- **Severity is orange and red.** Warning is system Orange, critical is system Red; normal stays neutral
  (green only inside a "Normal" or "Granted" pill, on the Storage ring of a finished scan and on a state icon). An icon
  that stands for a state takes its state's `lit`: green for done or ok, orange for a warning, red for critical, blue for
  busy or news; an icon with no state (nothing scanned yet, cancelled) keeps the text colour (the maintainer, 2026-11-14).
  The Storage ring (`StorageStatusRing`) takes its state's `lit` on the symbol and on the whole ring: green for a finished scan, blue for news, orange for a warning. A failed scan keeps the grey track, with a red symbol and a solid red arc ending where the scan stopped. A state that is none of these keeps the grey track and the text colour. A tone (`StatusTone`) mixes the system colour: text toward white
  on dark and toward black on light, the fill into the surface, the mark (`lit`) darkened on light
  where orange would fall under 3:1. Values come from SwiftUI and AppKit system colours so they
  follow Increase Contrast; they are not hard-coded. A warning is always the line triangle `exclamationmark.triangle` (critical keeps the filled octagon `exclamationmark.octagon.fill`); a short warning sentence sits in one `StatusPill` with the symbol and its words, tinted by `Theme.warning`: a sentence, never an upper-case tag, and only for a warning. A sentence too long for one line keeps its banner or note with the same colour and symbol. The menu bar item draws no triangle: its warning is a small dot on a glyph's corner (see Menu Bar page below). An alert's toast under the menu bar item draws no triangle either: it wears its reading's own icon (`internaldrive`, `cpu`, `memorychip`, `thermometer.medium`, the agent's logo) in the alert's tone (spec menubar-toasts). The tile that is not fine says so loudly
  ([`Severity.swift`](macos/Sources/Tiny/Severity.swift), [`SeverityViews.swift`](macos/Sources/Tiny/SeverityViews.swift)):
  its edge, wash, glow, number, chart and bar take the tone, it carries a pill with a symbol and a word,
  the Overview header pill counts what needs attention, and the sidebar only points to the screen: a dot on a row, the open Storage card.
  On Overview's strip the segment that is not fine takes the edge, wash, number, chart and bar inside the
  strip, without a glow, so the others stay calm beside it.
  A list screen's hero is the exception: on a full disk the Storage hero's edge, wash, glow, pill and
  startup-disk reading take the tone, but the folder number stays primary and the bar keeps Blue and
  grey, because neither is the disk's severity. The CPU and disk cut-offs (CPU 70% and 90%, disk 85%
  and 95% used) are provisional; RAM follows the memory pressure level macOS reports.
- **Contrast** is checked for the real foreground and background of both appearances: text 4.5:1,
  non-text marks 3:1. Status and risk always carry a word or symbol. Every bar part reaches 3:1 on its
  tile, so the part a hero bar does not name (unselected on Clean, outside the folder on Storage, the
  other apps and unselected data on Apps) is grey (`Theme.textMuted`), never a faded Blue or a light
  `heat` step, which fall under 3:1. Blue and grey side by side are told apart by the bar's 2 pt gap
  and the legend, not by colour. On a warning or critical tile, captions and hero suffixes use
  secondary text ([`Severity.quietTextColor`](macos/Sources/Tiny/SeverityViews.swift)), because muted
  text falls under 4.5:1 on the wash.
- **Forward button: Capsule** (2026-10-22). One forward action per screen (Scan this Mac, Clean… or
  Move to Trash…, Scan Again): a 36 pt full-radius pill with the neutral face, a `body` semibold label (14 pt until 2026-11-15, when every button's label became one token) and a
  leading symbol that names the action (sparkles to clean, trash to move, a circular arrow
  to scan again, a magnifying glass to scan) ([`ForwardButtonStyle`](macos/Sources/Tiny/ActionControls.swift)). No
  trailing cell, glow or colour. Hover lifts the face; a press scales to 0.96 and darkens it; both take `quick`. Disabled is a flat
  outlined face with a muted label. Reduced motion keeps only the fill crossfade.
- **Where the forward button sits.** On a screen with a hero it sits inside the hero, right of the
  number it acts on: Clean… (Move to Trash… when everything selected goes to the Trash) on a hero screen, naming
  the selected amount (**Clean 8 KB…**) and staying there after a run. On Smart Clean's Done the centre has no forward button; the one is **Clean <size>…** in the foot of the `Left to clean` card, in the page tile (disabled while 0 are ticked); the toolbar has no Clean there, and the confirmation sheet it opens is the review step, so Done has no `Review Selected…`. A screen's rescan is not a forward button: it is one
  button at the header's right with one face on every page (UI review 2026-12-07): `↻ Scan Again` in the toolbar's quiet pill, ⌘R, the
  reason it is held as its tooltip ([`LookRescanButton`](macos/Sources/Tiny/LookRescanButton.swift)) on Smart Clean, Large Files,
  Duplicates and Browsers; Storage draws the same face with its own verb (**Measure Again**), Applications with **Refresh**. CPU and Memory have a **Refresh** icon button (`arrow.clockwise`, ⌘R) that reads
  the process list again at once; the list's age is its tooltip, never a line on the page
  ([`LookRefreshButton`](macos/Sources/Tiny/LookRefreshButton.swift)). Empty states keep the forward button centred, and sheets keep it bottom-right.

### Layout, spacing, radius and type

- **Settings — cards over a darker page (2026-11-20).** The owner picked direction B from three: it replaces the native
  sidebar look of 2026-10-25 (direction A) on every section. A 186 pt sidebar panel of 34 pt rows, one step darker than the
  page, with nothing dividing them; the picked row is a card with its ring, a heavier weight and the brighter ink instead of the
  old 3 pt bar, and pointer and keyboard focus only tint a row. Each page is groups on the page: a small semibold heading over
  separate rounded row cards 6 pt apart, no hairline between rows. A row card holds an optional icon (in its category's tone
  where it has one: CPU cyan, Memory purple, Network pink, Storage indigo; quiet elsewhere), a title, an optional quiet note and
  value, and one control at its trailing end ([`SettingsRows.swift`](macos/Sources/Tiny/SettingsRows.swift)); in the board's Settings an Alerts card is the
  exception, holding one alert's controls together on a second line (owner, Settings spec S22). A page's own layout
  sets no colour, border or type size. Settings takes the window's dark
  look and its Liquid Glass shell like the main window ([`SettingsView`](macos/Sources/Tiny/SettingsView.swift)), with 22 pt page
  headings, 13 pt controls and 12 pt supporting text. Nine sections in this order, opening on General: General, Menu Bar, Monitor,
  Alerts, Agents, Clean, Permissions, Updates and About & Support
  ([`SettingsSection`](macos/Sources/Tiny/SettingsSections.swift)). The window opens at
  800×570 and supports 720×500. The kept-path dialog covers the entire Settings window, including navigation.
  The switch is the slim one ([`LookSwitchStyle`](macos/Sources/Tiny/LookSwitch.swift), `SettingsSwitchStyle` is it): a 38 × 22 pt
  track, OFF the `well` track with a small grey dot at the leading end, ON the `action` track with a round knob at the trailing end,
  a switch that cannot be changed the same picture dimmed. A native switch keeps a white knob and macOS dims a near-white tint under
  it, so in dark its ON read like OFF (owner, 2026-11-11); VoiceOver is still given the system's switch. A row that can be
  reordered starts with a six-dot grip and the whole card drags; whatever a drag does, a `⋯` menu on the same row does too
  ([Menu Bar page](macos/Sources/Tiny/MenuBarSettingsView.swift): Show and Readings).
- **Menu Bar page and the menu bar item.** The page is one column: a Preview pinned under the title that draws the status item
  with the item's own renderer, in the menu bar's appearance and not the app's; **Show** as two picture cards (`Logo`, `Numbers`); **Readings**, seven rows each with its live value as a number only and `n of 2` beside the title. At most two readings are on: at two the other switches dim, and Readings is dimmed and inert while
  `Logo` is the style. In the item (owner, 2026-12-15, spec [menubar-board](docs/specs/2026-12-14-menubar-board.md) M11 to M27;
  it replaced a small label over each value, a divider and a warning triangle, then a ring of each figure's share) a reading is one
  line: its own 14 pt icon, then its value at the `label` step (12.6 pt) with tabular figures, regular weight. The icon is the one
  its page wears in the sidebar and in Settings (CPU `cpu`, RAM `memorychip`, Free disk `internaldrive`, Battery a battery filled to
  its charge in quarters, Thermal a thermometer), Agent limit's is its tool's logo, and Network keeps its two stacked rates with
  no icon (`MenuBarItemImage.symbolName`). Everything is the menu bar's ink, so the image is a
  template while nothing warns; the state colour appears only for a warning or critical, taken from the app's own severity (CPU,
  memory pressure, disk, the popover's limit rule, Thermal) and never a new cut-off, in `Theme.MenuBarItem`'s tones (darker on a
  light bar). A reading in warning colours its icon and value and puts a 5 pt dot, cut out of the bar by 1 pt, on its icon's
  top-right corner. The startup disk almost full puts the orange dot on the logo's corner, or in `Numbers` adds a drive icon with
  the dot before the readings unless Free disk is shown: the only time the item grows, because a dot on another reading's icon read
  as that reading's warning (owner, 2026-12-15, M27). A reading's own warning never widens the item. Each
  reading's slot fits its own widest value; two are 8 pt apart, the first set against the middle, so spare width falls on the
  outer edges and neighbours never shift. The item draws numbers only, no graph (owner, 2026-11-23). Its tooltip names each
  reading, one a line ([renderer](macos/Sources/Tiny/MenuBarItemImage.swift)).
- **Window shell (2026-11-04, amended 2026-11-10).** The window is one shell: the sidebar sits on it with no
  divider, and the screen is one rounded panel of `Theme.Look.page`, inset `WindowLayout.panelInset`
  from the top, right and bottom edges with `WindowLayout.panelRadius` corners
  ([`ProcessesView`](macos/Sources/Tiny/ProcessesView.swift)). In dark the shell is solid `#1A1A1D`
  (`Theme.charcoalWindow`), one step darker than the panel; in light it is the system sidebar glass. The owner chose
  the inset panel from a reference screenshot and the solid dark shell from a specimen of ten surface sets: on the
  glass, muted sidebar text measured 4.0:1 over the owner's desktop, and it is 5.2:1 on the solid shell.
  The earlier canvas with blue glows (`Backdrop`) stays for fixtures and dialogs only.
- **Liquid Glass, the second look (2026-11-19).** The `Look` setting picks Default or Liquid Glass. Colours are one set: text, data, state and `action` draw the same in
  both looks; only surfaces change. A new surface names a role through `lookSurface` and never a fill, and glass is drawn only
  in [`LookSurface.swift`](macos/Sources/Tiny/LookSurface.swift) (`test-native.sh` fails elsewhere); its values are
  `Theme.Look.Glass` in [`Palette.swift`](macos/Sources/Tiny/Palette.swift), read only on glass.

  | Role | Default | Liquid Glass |
  | --- | --- | --- |
  | `shell` (window, sidebar) | solid `sidebar`, Settings' sidebar too | the desktop through the window's glass, `Glass.shell` (`sidebar` 52%) over it |
  | `panel` | `page`, Settings' pane too | no glass of its own: `Glass.panel` (`page` 40%) over the shell's glass, Settings' pane too; page fills draw nothing, a sticky row `Glass.sticky` |
  | `card` | `cardTop` to `cardBottom`, 1 pt `border` | glass with `Glass.card` (`page` 20%) over it and `Glass.rim`, a lit edge brightest at the top, in place of `border` |
  | `control` | `quiet` with `border` | an interactive glass capsule; hover and focus `Glass.hover`, picked step `Glass.pick` |
  | `floating` | the card's fill or `cardTop` / `cardBottom`, `border`, shadow | glass, no edge or shadow; a sheet's or popover's whole background `Glass.floating` (the panel's shade) over the system's glass |
  | `primary` | `action` | `action`, solid in both looks |
  | text field ([`LookField`](macos/Sources/Tiny/LookField.swift)) | `field` | `Glass.field` (white 8%), a step of the glass under a picked tab's 14%, never a solid slab |

  Liquid Glass reverses two Default choices on purpose, and Default keeps both: the solid dark shell above, and the solid detail
  panel ([`StatsDetailPanelFrame`](macos/Sources/Tiny/StatsDetailPanelFrame.swift)). Darken glass with a shade over it, never its tint: the
  system's tint lightens the glass, even a dark one. A card's glass bends only what is inside the window, so the panel under it
  stays a shade: on a glass panel the card had only a flat shade to bend and read as a grey box (owner, 2026-11-20). Measured in a probe app compiled against the app's own `LookSurface`, `Palette`
  and `Theme` and captured in-process (not the shipped app window), over the owner's wallpaper, a dark desktop and a white, yellow or
  light-blue one, worst 5th percentile behind the mark: muted text (`ink3`) 6.7, 6.9 and 4.5:1 on the shell, 6.3, 7.6
  and 6.1:1 on the panel, 5.9, 6.5 and 5.4:1 on a card; `memory`, the dimmest data bar, 3.6, 3.8 and 3.2:1 on a card. With the
  panel's shade as a tint and no card shade, a card's muted text was 3.4:1 and `memory` 2.1:1 over the wallpaper.
- **Cards (adopted 2026-12-08; the tile style and tone set are built app-wide, Overview's card dashboard is built behind a switch in development builds; other pages are not).** The owner adopted the card rules of the landing's hero illustration A
  (mock `~/scratch/tiny-cli/2026-12-07-landing-trust-musts/`, `work/hero.py` and `work/hero.css`) for the app. They
  replace the outline card below once a page is rebuilt; until then the app's code still draws the outline. Overview is the first rebuilt page: `LookOverviewDashboard` draws it as the card dashboard (Monitor, Smart Clean, Disk map, Caches and tools, Your files, Startup disk, Agent sessions) in every build. The dashboard is one column under 600 pt of content width; its content stops at the chart pages' 1100 pt cap in today's landscape window, and at the width of a 1120 pt window once the portrait size policy is on (full screen and zoom centre it).
  1. **Shell:** a dark card has its own fill, `#1C1C1E`, one step above the window ground (`#111112` in the mock);
     radius 14 pt, a 1 pt inner line of 8% white, padding 16 to 18 pt, 12 pt between cards.
  2. **Head:** title on the left (15.5 pt, semibold), the card's total on the right, larger and bolder than the title
     (the figure leads); a quiet line under the title only when it carries data (rule 9); a hairline between head and body.
  3. **One big figure per screen** (about 64 pt, such as Clean's ready-to-clean total); every other figure is clearly smaller.
  4. **Row:** 46 pt tall: a 30 pt icon tile (radius 8, the category's tone, white glyph), the name, an optional stack of up
     to three logos (`+N` beyond), a small size bar whose ready-to-clean part is blue, the value right-aligned in tabular digits.
  5. **Colour:** each category takes a mid-depth tone, as deep as hero A's tiles and never the pastel dark-mode system
     variants (owner, 2026-12-08: the pastel set read too light): violet `#9B4FD0`, indigo `#5458D6`, lavender `#7A62C9`,
     magenta `#B054C8`, rose `#D9406A`, teal `#2FA89A`, sea `#2C9C8C`, cyan `#2394A6`, brown `#A67C4E`, amber-brown `#B07A3E`,
     olive-brown `#8A7350`, slate `#6E7687`; no blue, green, orange or red, which mean ready to clean or a state. An icon
     tile runs from the tone at the top to the tone mixed with 28% black at the foot, with a 1 pt highlight of 25% white on
     its top edge. A disk map block runs from 74% to 46% of the tone over the card fill; the never-scanned preview's blocks run from
     30% to 18% with no highlight and their names in the quiet ink (`Theme.Look.DiskMap.preview*`). Category tones appear only in icon
     tiles and the disk map, plus the reading tones on Monitor's sparklines and the lead cards' title dots (owner,
     2026-12-08).
     The tile style and the mid-depth set apply to the whole app, not only rebuilt pages (owner, 2026-12-08): every
     `LookCategoryTile` (sidebar, Smart Clean, Storage, Browsers, Projects…) draws the same gradient and highlight, every
     category takes its tone from the set, and sidebar page tiles keep their own tones below in the same style. Blue (`#0A84FF` family) means ready to clean or the primary action, nothing else; everything else is neutral.
     The disk map is a treemap coloured by category, its ready-to-clean share as separate solid blue blocks (owner picked
     category tones over a hot-to-cold size scale, 2026-12-08).
  6. **Mix of forms:** a page mixes at least three forms (sparkline, treemap, rows with bars, agent session rows); no single
     list takes more than about 40% of the page.
  7. **Grid:** two columns of cards of similar weight; only a picture (the disk map) spans the full width.
  8. **Agent sessions:** named by the folder they run in, with CPU, memory and port; a limit as a bar plus `% left`.
  9. **Text:** a row is its name (`lead`) and its figure (`heading`), with no explanatory line under a clear label, and a
     card title has no explanatory subtitle (owner, 2026-12-08: the large label already tells the user). A second quiet line
     stays only when it carries data (a count, CPU, memory, a port, a size, the disk's name) or a state (`No access`).
     No label badges; names truncate with an ellipsis, figures never do.
- **A stats card is an outline in dark (2026-11-10; to be replaced by Cards above).** On Overview, CPU, RAM, Network, Battery and Agents a dark
  card has no fill of its own: its surface is the panel's, and a 1 pt line of 12% white draws it, with no lit rim
  ([`statsSurface`](macos/Sources/Tiny/StatsControls.swift), `Theme.Look.border`). The owner chose it from the
  same specimen; before it the card was `#131518`, darker than the panel it sat on. Data inside a card is therefore
  measured against the panel: `Theme.laneHex` is `#0A6FC2` in both appearances (3.2:1 there), and RAM's
  Compressed part stays the recorded exception (2.5:1). In light a card stays a white tile with a lit top edge. The
  menu bar popover is drawn in the board's layers ([Menu bar popover](#menu-bar-popover)). Tiles outside the stats pages
  (`Theme.tile`: sheets, the Clean screens) keep their fill.
- **Reading colours and label chips (2026-11-11).** On the stats pages every reading's data is one blue, `#479CF1` dark and
  `#0073CA` light, under the state colours' chroma so a state stays the loudest mark; any other colour on a data mark means a
  state. CPU (70% and 90%), RAM (macOS's Warning and Critical pressure) and Disk (85% and 95% used) take a muted orange
  `#E99541` (light `#B3621E`) at warning and a muted red `#E3645E` (light `#BA3E3C`) at critical, with the pill (`High load`,
  `Pressure warning`, `Getting full`, …) in the system tone beside the figure; Battery takes the red only while macOS reports
  it low; Network has no state. RAM's Wired and Compressed are a darker and a lighter step of whatever RAM is drawn in
  ([`ReadingHue`](macos/Sources/Tiny/Palette.swift), spec BL11). A page sets its colour once (`View.readingHue`) and the
  shared blocks that draw data read it with `Theme.data` as the default, so a block outside a stats page draws as before;
  `Theme.data` itself stays system Blue. The colour reaches every data mark of the reading's page and of its Overview tile,
  Battery's glyph included. Limit bars and session bars are the blue too: a tool's colour lives only in its logo, and the logo
  keeps the brand's own colours, the same in both appearances (owner, 2026-11-29): Claude Code's coral, Codex's logo light
  on dark and dark on light, Antigravity's blue ([`logoInk`](macos/Sources/Tiny/Palette.swift)). Every tool's logo is its own: the brand's artwork from the LobeHub icon set (MIT, named in `AgentTool.logoSource`) or the icon of the tool's own installed app, never a mark drawn here and never another product's icon (owner, 2026-12-15, after the drawn Claude Code mark read as a typed asterisk in the menu bar); the one exception is Codex, which shows ChatGPT's logo (OpenAI's mark) whatever is installed (owner, 2026-12-17). The owner accepts the trademark risk (open-source spec OS8). The
  accent on links and buttons, the state colours and the change arrows' green and red do not change. Text on a full-strength mark is dark (`#12160A`) in dark, white in light. A tile or card label sits in
  a 22 pt chip with a 12 pt semibold label (`StatusPill` at its `chip` size): a section label (`Suspects`, `Others`,
  `Using the most`) and an Overview reading's label look the same since 2026-11-11: a faint fill with no edge, the label in
  Ink (`Theme.chipInk`); a reading's chip adds its page's sidebar symbol, never the reading's hue (`StatsReadingChip`). The chip is the second
  exception to the 2026-10-26 rule against label badges, after the warning pill: it holds a name, never a state.
- **Words regular, figures heavy (2026-11-11).** On the stats pages a word is set in the regular weight: names, titles,
  sentences, section labels and chips. Only a figure keeps a heavy weight: totals, values, sizes and percentages, and the
  strong run of a sentence that holds one (`StatsWeight`). Controls, status pills and units beside a figure keep theirs.
- **Hybrid layout.** Floating tiles for the chart screens (Overview, CPU, RAM, Storage); grouped insets
  for the list and review screens (Apps, Permissions, the uninstall review).
  One shell and one token set for both. The Clean screens use neither: they are
  [Headroom screens](#clean-screens). Since 2026-10-25 Storage leads with one tile of the
  startup disk's available space over a strip of the whole disk, and its ranked list's rows are the strip's segments. The 0.5.1 Overview, drawn since the 2026-11-08 cut-over only when a check turns the
  Overview stats region off, is a readings strip, CPU, RAM and the startup disk in one tile
  ([`OverviewTiles`](macos/Sources/Tiny/OverviewTiles.swift)), over a ranked list of what is using the Mac
  (`UsageTile`) with Listening ports beside it. Each list row carries one bar for the measure the list ranks by (CPU on
  100% or the busiest row, memory on the largest row) and the other measure as a muted figure under its name;
  the RAM screen's bars stay a share of RAM. Same-named background processes fold into one row (`name ×N`). The
  top three bars keep Blue and the rest dim to grey, so the leaders read first; a row at one full core or more turns
  its CPU bar and figure orange, with no symbol: the figure beside it already says how busy it is. The order moves only on a clear lead over a smoothed value
  ([`OverviewRanking`](macos/Sources/Tiny/OverviewRanking.swift)), so rows do not trade places every sample.
  A row opens its app on the CPU or RAM screen and has no actions.
- **The sidebar** opens 212 pt wide (its 204 pt card and the 8 pt inset), and its right edge drags between 180 and
  320 pt (a column-resize cursor). Dragging no longer enlarges the window. Every build keeps a landscape window: a 1024×640 pt minimum, independent of sidebar width, and a 1440×850 pt default with no width cap
  ([`WindowLayout`](macos/Sources/Tiny/Theme.swift)). The portrait policy (opens 880×920 pt fitted to the screen, minimum 740×600 pt, a dragged
  or zoomed width stopping at 1120 pt, full screen exempt; [policy](macos/Sources/Tiny/WindowPolicy.swift)) is built but off in every build
  (`WindowPolicySwitch`, owner 2026-12-08) until every page passes at 740 and 880 pt wide. Once on, a frame saved before its version is
  dropped once (`windowPolicyVersion`), and the window re-fits when it moves to another display; the width is the one
  thing kept from the last drag. Look v2's chart pages (Overview, CPU, Memory) keep their content, toolbar
  included, at 1100 pt at most and centre it in a wider window
  ([`LookFrame.contentCap`](macos/Sources/Tiny/LookBlocks.swift)): a lane's chart has a fixed height, so uncapped it was
  twenty times as wide as tall in a window as wide as the screen. Below 1000 pt of content width, the grid Overview stacks its readings and panels,
  Apps moves Last Used below the name, and the dev resource pages stack charts, lists and details with
  bounded scrolling ([shell](macos/Sources/Tiny/ProcessesView.swift)). Navigation keeps its labels;
  the sidebar's list scrolls without hiding its foot. A collapsed, icon-only sidebar is not designed yet.
- **A hero carries one reading.** A caption row with its pills and an ⓘ for the rules, one large number
  with its unit and what it is part of, the forward button where the screen has one, one bar and a
  legend that states each part's figure in text. The bar's parts are the same deduplicated totals as the number, never a sum of row
  sizes ([`HeroFigures`](macos/Sources/Tiny/HeroFigures.swift)): a Clean path found by two categories
  or inside another selected folder counts once, so the rows do not add up to the hero. After a Clean
  run the list stays and the hero keeps the selection, with one result line above it (deleted, moved,
  requested, not cleaned) and Details for the full result
  ([`CleanRunOutcome`](macos/Sources/Tiny/CleanRunOutcome.swift)); after an uninstall the payoff ([`UninstallReportView`](macos/Sources/Tiny/UninstallReportView.swift))
  replaces the Apps hero until Done.
- **A row's action is always visible; hover and focus only light the row.** Apps shows Uninstall… on
  every row that can be uninstalled; a blocked row keeps the column and shows its note instead. Tab
  reaches each row, and VoiceOver offers the action on the row
  ([`AppsRow`](macos/Sources/Tiny/UninstallView.swift)).
- **The app draws no focus ring.** Keyboard focus tints the control with the hover fill, and a click leaves no tint. A control
  takes focus through [`statsActivatable`](macos/Sources/Tiny/StatsControls.swift), which owns the tint; a face too light or
  dark for it passes `focusTint`. The system still draws its own ring on system controls for anyone with Keyboard navigation on.
  A text field ([`LookField`](macos/Sources/Tiny/LookField.swift)) is the one exception: its edge lightens to a soft ring while it
  holds focus, since it keeps focus while the user types and a tint over its fill hid the prompt. The popover's search draws no
  edge at all, only its `field` fill, like a picked chip: it holds focus whenever the popover is open, so a ring there
  never went away and made the field the brightest thing in the popover (the maintainer's call, 2026-11-29). Doc only: no check
  sees focus.
- **Anything that answers a click shows the hand**, and a disabled control keeps the arrow: buttons, `⋯` menus, tappable rows,
  checkboxes, switches and segmented pickers. The shared button styles and `statsActivatable` own it, and
  [`HandCursor.swift`](macos/Sources/Tiny/HandCursor.swift) wraps the system styles (`test-native.sh` rejects a bare one);
  on macOS 14 the arrow stays. On the site, `buttonVariants` owns `cursor-pointer` and a custom control sets its own.
- **The stats pages' detail is a panel, not a popover** (2026-11-12). On CPU and RAM (and Agents and Search, which open the same
  panel) an app's facts, every process of it and its actions open in a
  [panel](macos/Sources/Tiny/StatsDetailPanelFrame.swift) laid over the right of the page: 400 pt wide, `Theme.tileRaised` with a
  hairline and a shadow, a header (mark, name, kind, ×) and the action rows at the foot. The page underneath keeps its columns; ×,
  Escape or a click outside closes it (2026-11-17, every panel on the right of a page): a
  click on a row, tile or card that has a panel keeps it open (switching it to that item); any other click still does what it aimed at
  and closes the panel on release
  ([`DetailPanelOutsideClick`](macos/Sources/Tiny/DetailPanelOutsideClick.swift)). Smart Clean's list page and Large Files no longer
  have this panel: their Review is a modal that closes on ×, Escape or a click on its scrim (Smart Clean's Review below, 2026-12-03);
  the `Always keep this path?` dialog hands keyboard focus back to the modal when it closes. The two strong actions have their own tokens in
  [`Palette.swift`](macos/Sources/Tiny/Palette.swift): Quit `Theme.quitFill` (`#3E6DB0`) and Force Quit
  `Theme.forceQuitFill` (`#B5463F`), white text on both in light and dark; no label ends in `…`, because every Quit and Force
  Quit asks through `ConfirmDialog` anyway. The words of a Quit that quits another app come from one rule
  ([`AppQuitLabel`](macos/Sources/Tiny/AppQuitControl.swift)): `Quit` where a sentence beside it names the app, `Quit <app>` everywhere
  else (the detail panel's action bar and `⋯`, the popover, a row's menu, an app's card); the click is one shared control
  ([`AppQuitControl`](macos/Sources/Tiny/AppQuitControl.swift)) with one confirmation and one refusal path. One exception asks
  nothing: Storage's Applications table's red `Uninstall…` on a running app (`AppQuitControl.quitWithoutAsking`), where the press quits it and the
  next press opens the uninstall review, including after a failed quit.
  The panel's lead figure on CPU reads `% of one core`, with the same app's share of the whole Mac beside it (`12,5% of this Mac`), so
  the panel and the processes table read together ([`CPUScale`](macos/Sources/Tiny/CPUScale.swift)). `Drop to quit`, drawn while a tile or line is dragged, is one line of `Look.ink` on
  `Look.quiet`: a drop that asks has red dashes and a red `power`, `Can't quit <target>` grey dashes and `nosign`; the reason stays in the panel.
- **The Agents page's repo panel pushes the page** (2026-12-06, mock `agents-page-axis`). A repo's Review (the eye at the end of its
  row) opens a 360 pt panel ([`AgentsRepoPanelView`](macos/Sources/Tiny/AgentsDetailPanel.swift)) that pads the page instead of
  covering it: the top cards stack in one column and the Sessions list drops its CPU · idle and RAM columns while it is open. It holds
  the folder's name and path, Sessions, Memory and `Frees if idle end`, one line per session with `End…` (disabled for a working session,
  tooltip `Only idle sessions can end`), and at the foot a `⋯` (Open Folder, Copy Path, and a `Quit…` for each working session; owner 2026-12-06) beside `End all N idle…`. The repo row itself is not a button: only its chevron (fold or unfold; every
  repo starts unfolded, owner 2026-12-06) and Review act. The page has no warning card for a session above one core (owner, 2026-12-10): its repo row's pill and the toolbar's
  sentence say it.
- **The processes tables scroll and filter (2026-11-23).** On CPU, Memory and Overview the table lists every row and scrolls inside its card: no
  `N more` line and no jump to Search (Overview joined on 2026-12-06; it had kept eleven rows and `N more`). A table that scrolls draws only the rows near its
  viewport, so a list of some 500 processes costs what its visible rows cost. A filter field
  ([`LookFilterField`](macos/Sources/Tiny/LookFilterField.swift): a 28 pt capsule, a leading magnifier, a clear button while there is text)
  narrows the rows by name as the user types. The table's name carries the count and its noun (`182 processes (by CPU)`), never a
  bare figure beside it; while the field stands in the name's place its placeholder carries them (`Filter 182 processes`).
  Escape clears the field only while it holds text, so an empty field lets a detail panel's Escape through; its hover and focus tint is
  never hit-testable. Storage's Applications table has a toolbar filter. Its selection clears when the filter hides that row.
- **Every list of rows in the window scrolls, through one shared scroll (2026-12-03, no exceptions by default since 2026-12-06).** A table
  is `LookTable(scrolls: true)`, or rows a view draws itself take `.lookTableScroll(rows:target:)`
  ([`LookTable.swift`](macos/Sources/Tiny/LookTable.swift)); never a `ScrollView` of its own, and never whole rows cut off behind `N more`.
  `scrolls` has no default, so each call site says it; `scrolls: false` stands only where
  [`scroll-view-sites.txt`](scripts/scroll-view-sites.txt) lists the file with its reason and the maintainer's yes, as does a page that
  scrolls as a whole with its own `ScrollView`. Each table names, in [`table-scenes.txt`](scripts/table-scenes.txt), a scene that draws it
  with 60 rows or more (fewer only with the reason its page can hold no more) and taller than its card. Why: `scrolls` defaulted to
  `false`, so Overview's Top Processes never scrolled while every scroll fix landed behind `true`, and the tables' 16-row scenes fit their
  cards, so nothing showed it. [`check-scroll-views.py`](scripts/check-scroll-views.py) checks the call sites and the list on every
  `test-native.sh` run, `--quick` included; the scene render measures each listed scene's rows and height (full runs and `--packaged-only`).
- **Smart Clean's sidebar figure and page lines (2026-11-23).** The sidebar's Smart Clean row shows the scan's figure rounded until it
  fits beside the name, never cut by an ellipsis: whole MB, whole GB, one decimal in TB, in decimal units, with the bound kept (`3 GB+`, `up to 20 GB`)
  and the rounding never breaking it (a floor rounds down, `3,9 GB+` reads `3 GB+`; a ceiling rounds up, `up to 19,4 GB` reads
  `up to 20 GB`; an exact figure to the nearest), and a size that reaches 1000 of its unit reads in the next (never `1000 GB`); the page keeps
  the exact figure ([`SmartCleanBand.sidebarFigure`](macos/Sources/Tiny/SmartCleanRefreshModel.swift)). In look v2's category table every
  row's bar sits in one column and the figure is right-aligned in its own, so a row's `of <total>` gives way as a whole before a figure is
  cut. A row is 44 pt (`resultRowTwoLine`): its name over what was found (`pnpm up to 6.2 GB · Cargo 4.1 GB · 7 more`, the two largest things a
  tick takes, `N more` drawn apart so a long name gives way first), and the catalogue's pill word as quiet text in the `If cleaned` column,
  the warning triangle only before the one that cannot be taken back; a narrow table and Done's `Left to clean` rows put that word under
  the name (owner, 2026-12-11). In the rail, Done's `Left to clean` rows and the Cleaning card's rows give the name its whole first line and
  put the word (or the run's line) and the figure on the second, and Done's rail is never narrower than 312 pt
  (`LookSmartCleanTableLayout.doneRailMinimum`): the longest name (`Logs & Crash Reports`) and `Downloads again` beside `1.284,9 GB` fit at a
  1024 pt window, where a name beside its figure kept about 80 pt and cut (owner, 2026-12-16). The held line (`Quit Safari and Arc to scan Browser Caches.`) carries a quiet `Quit` before `Scan Again`, drawn only when every name on
  it is a running app bundle in the current sample: a command-line tool (`cargo`, `uv`) belongs to the terminal that started it, so a line
  naming one reads as before, sentence and `Scan Again`; the rescan after Quit starts only once every app that was asked is gone
  ([`SmartCleanHeldQuitRules`](macos/Sources/Tiny/SmartCleanHeldQuit.swift)). Groups macOS left unread, in part or in
  full, turn the status into the pill `Some folders couldn’t be read`, whose tooltip names them (those left out entirely first), and add
  `Review Permissions`, its `lock.open` in the warning tone, beside the rescan while the Full Disk Access probe reads Blocked or Not verified
  (Large Files and Storage say it the same way); the table is not pushed. In the Review modal the box says first, as a warning
  fact, when Clean deletes the card's items for good; a row shows `Always keep…` (a `lock` icon button beside its folder button on hover and
  keyboard focus, and in its context menu), which opens the `Always keep this path?` dialog.
- **Storage and Applications.** Storage gives the breakdown and each level its own full-width list. The toolbar keeps Back
  and the path in the same place. The Applications toolbar keeps Uninstall and Update All visible, and each row reserves
  space for app actions on hover. [Storage](macos/Sources/Tiny/LookStorageMerged.swift)
- **Large Files.** The chip row starts with `All` and ends with the size control. While files move to Trash the floating
  notice shows progress and Stop. [Floating notice](macos/Sources/Tiny/LookFloatingNotice.swift)
- **Settings, the sidebar's foot and the popover (2026-11-23).** The sidebar's foot has a Settings button (`gearshape`, ⌘,) after the
  logo's rail items ([`SidebarRail`](macos/Sources/Tiny/SidebarRail.swift)); the popover has an icon-only one in its header and no Quit
  (FU65; [Menu bar popover](#menu-bar-popover)). Settings › Alerts' level is a `−` field `+` control at the full control height
  ([`SettingsLevelStepper`](macos/Sources/Tiny/SettingsLevelStepper.swift)): the field takes a typed number, its focus tint sits over the
  fill and takes no click, Return or leaving it commits once, and VoiceOver can step it. A recorded global shortcut has a clear button
  beside its value. Kept paths draws the app's own buttons (`PillButtonStyle`, `LookButton`), not system-styled ones. Settings › Permissions
  offers `Quit & Reopen TinySift` under Full Disk Access ([`AppRelaunch`](macos/Sources/Tiny/AppRelaunch.swift)): it is disabled with the
  reason while work runs, a click that finds it blocked says why in the row, the new copy starts before this one quits, and work that
  begins meanwhile keeps this copy open with a note that a second copy is open.
- **Detail on demand.** Elsewhere a screen shows its main readings and per-item facts and actions open in a panel
  ([`StatsDetailPanel.swift`](macos/Sources/Tiny/StatsDetailPanel.swift)): Escape and a click outside dismiss
  it, focus returns to the row or tile, and it scrolls past 420 pt. Secondary actions sit in a `⋯` menu;
  confirmations use [`ConfirmDialog`](macos/Sources/Tiny/ConfirmDialogCard.swift), never `NSAlert`: a 280 pt card on the
  scrim over its window or sheet, with the app icon, a short title, one or two lines naming only what changes the
  decision, and Cancel beside the action at equal width. Cancel is quiet and takes Return and Escape; the action carries
  the colour (red when it cannot be undone); a click on the scrim does nothing. A row states each fact once and only what the list is for
  (Clean: tick, name, size, and one muted line with the owner and what removing it does); a fact the
  section title already says, or the checkbox already shows, does not repeat on the row: a Review item
  carries no badge, because it simply never starts ticked. A cleaned row keeps its place, dimmed, with a
  neutral Deleted, In the Trash or Requested badge where its size was. Warnings that change what to do stay on the row, never only in a popover.
- **Spacing** on a 4 pt step: 4, 8, 12, 16, 20, 24 (`Theme.Space`).
- **Radius by role:** tile 22, group 12, control 8, pill (`Theme.Radius`). Controls are 28 pt high;
  the forward button is 36 pt.
- **Type tokens (2026-11-15; five added 2026-11-16).** Every font size in the app is one of twelve text tokens or four icon tokens, named in
  [`TypeScale`](macos/Sources/Tiny/TypeScale.swift); a view writes the token, never a number (standardizing font sizes across the whole app;
  before it 27 sizes were in use and one role had a different size on each page). Weight is not part of a token: a word is regular, a figure heavy,
  controls and pills keep theirs (below). Hero numerals keep their face (rounded, semibold, tabular; `Theme.number`) at a token's
  size.

  | Token | Design size | Drawn at 90% | What it is for | Example |
  | --- | --- | --- | --- | --- |
  | `micro` | 10 | 9 | The smallest label: a chart's axis, a tracked small-capitals label, a number inside a cell | `13:02` under CPU's Last hour |
  | `caption` | 12 | 10.8 | A quiet line under or beside something else, in one weight with no bold digit inside it; a chip or pill label; a path; a note | `Health 91% · 412 cycles` |
  | `body` | 13 | 11.7 | What is read or pressed: a row's name and value, a button's label, a sentence | A sidebar row; `Quit` |
  | `label` | 14 | 12.6 | New look only: a reading card's label, a sidebar item, a Breakdown's figure | `CPU` on Overview's reading card |
  | `lead` | 15 | 13.5 | The line that leads a tile, card or dialog: Overview's list rows, rates, sessions line and hero strip; a card's name; a dialog's title; a labelled fact's value; the unit beside a `total` | `Xcode` in Overview's `Using the most` |
  | `heading` | 17 | 15.3 | New look only: a table's title, Network's two rates | `Top Processes` |
  | `subfigure` | 19 | 17.1 | New look only: Storage's used figure on Overview | `246 GB` |
  | `title` | 22 | 19.8 | A page's or sheet's title; the verdict's sentence; a tile's own figure (Battery's percent, Disk's free space, a limit); the unit beside a `display` | `CPU`; `62%` on a limit |
  | `figure` | 28 | 25.2 | New look only: a page's title, a reading card's figure | `Overview`; `36%` |
  | `total` | 34 | 30.6 | A card's, panel's or hero's lead figure | Overview's CPU and RAM totals |
  | `hero` | 42 | 37.8 | Smart Clean's new page only: its hero titles and the results band's figure | `Scan this Mac`; `3.68 GB` |
  | `display` | 52 | 46.8 | The one figure a page is about | CPU's `38 %`; Smart Clean's `48.38 GB → 85.51 GB` |

  `label`, `heading`, `subfigure` and `figure` are the new look's;
  no page outside it uses them. `hero` is Smart Clean's new page's. Among the other seven, neighbours are 1.2 to 1.25 apart up to `lead` and about 1.5 apart above it. `caption` and `body` are the one closer pair, kept
  because the owner set both: 12 for a tile's quiet lines (SP104) and 13, the macOS body size, for Settings' controls beside 12 pt
  supporting text (2026-10-25). A unit beside a figure is `Step.unit`, about 0.42 of the figure on the nearest token. A small
  control inside a card or beside a chip (the segmented pick, a card's `Review` chip, RAM's compact `Quit`) and a text link (`Pick all`, `Turn off`) take `caption`; every other button's label is `body`.

  An SF Symbol sized by a font is an icon and has its own tokens (`.icon(.small)`), so a text token can move without resizing it:

  | Icon token | Design size | Drawn at 90% | What it is for |
  | --- | --- | --- | --- |
  | `micro` | 9 | 8.1 | A disclosure mark: a chevron, a link's arrow, the check in a tick box, a lock in a chip |
  | `small` | 12 | 10.8 | A symbol beside a caption or body line; a small button's glyph; a pill's symbol |
  | `medium` | 15 | 13.5 | A symbol that leads a row, a field or a banner |
  | `large` | 22 | 19.8 | A symbol that stands alone: beside a title, above an empty state's words |

  A size that follows a frame is not a token and goes through `Font.fitted`, the one numeric door. `test-native.sh` lists the
  files that use it: the glyph inside Smart Clean's sphere and Storage's ring (`StorageStage`),
  inside Apps' stage object and a missing icon's letter tile (`CaskListParts`), a symbol in an item's icon tile and the length pill over a Review
  row's 32 by 20 pt frame (`ItemIcon`), the mark inside
  look v2's ring, Smart Clean's hub and Large Files' summary strip (`LookRingHub`; the scan hub's broom takes the same share of
  the ring through `BroomGlyph(fitted:)`), a browser profile's letter inside its
  avatar (`LookProfileAvatar`), and the menu bar item's value and Network's two stacked rates in the menu bar's 22 pt
  (`MenuBarItemImage`).
- **Type scale: 90% (2026-11-15).** Every font of the app is drawn at 90% of its design size (chosen after comparing renders of
  seven screens at 95%, 90%, and 85%). A size in this document, a mock or the code is the
  design size (34, 22, 15, 12 …); [`TypeScale`](macos/Sources/Tiny/TypeScale.swift) holds the one factor, and a view writes a
  token (`.scaled(.caption)`, `.icon(.small)`; above), never a bare system size, a text style or a number (`test-native.sh`
  rejects each). A symbol sized by a font shrinks with it. Frames, paddings, control heights, system controls' own labels and text with no font set keep their
  size. The website is not scaled.
- **Row marks are one size (2026-11-22).** In a table's row every mark fills the same box, whatever it is: an app icon keeps its
  artwork, a rounded tile, in the middle 80% of its square, so a tool's logo, a symbol's ink, the loading placeholder and the quiet tile of an app whose icon
  cannot be read are drawn to that box too ([`StatsRowIconView`](macos/Sources/Tiny/StatsRowIcon.swift), [`IconArtwork`](macos/Sources/Tiny/IconArtwork.swift)).
  The square is 20 pt in a table (`Theme.LookSize.rowMark`), which makes each mark 16 pt. A symbol is sized by its measured ink,
  not by a font, because a symbol's ink is a different share of its font size from one symbol to the next. An app icon whose tile
  is dark (edge luminance under 0.25, measured once as the icon loads) wears a half-point rim just outside its artwork
  (`Theme.Look.tileRim`): without it a black tile loses its outline on the dark card and reads smaller than a bright one; a
  bright tile has none. A process with no icon wears a filled symbol by kind, never a tile: a gear for a macOS service, a command
  line for a tool and anything else. Why: logos at 14 pt, glyphs 15 by 12 pt and tiles at 14.4 pt sat in one column, and the
  owner read them as large and small icons. `Theme.LookSize.logo` (18 pt) stays for logos outside these rows.
- **macOS category icons are System Settings tiles (2026-12-03).** An icon that stands for a macOS place or category at the
  head of a row or card is drawn as System Settings › Storage draws it: a white `.fill` SF Symbol on a rounded tile in the
  category's own tone (rule below), at the row-mark size above ([`LookCategoryTile`](macos/Sources/Tiny/StorageLevelNav.swift)). The sites: Storage's groups,
  Overview's Cleanup rows (Smart Clean's categories, [`SmartCleanGroupSymbol.tiles`](macos/Sources/Tiny/SmartCleanGroupSymbol.swift)),
  Smart Clean's category list, where the tile replaces the segment's dot and the row's bar keeps the segment's tone, and Done's
  `Left to clean` card, which had no mark before ([`LookSmartCleanRow`](macos/Sources/Tiny/LookSmartCleanResults.swift)), and
  every mark of the startup disk or a volume (Overview's Storage card, Storage's header, summary and
  volume rows; a volume with no mount path of its own takes the `internaldrive.fill` tile, never the startup disk's icon), and
  the heads of the Browsers profile's part cards, Space, Offline site data, Privacy and Extensions, in the profile's
  panel ([`LookBrowserPart`](macos/Sources/Tiny/LookBrowsersParts.swift), [`LookBrowserExtensions`](macos/Sources/Tiny/LookBrowsersExtensions.swift)).
  A macOS item with its own icon shows that icon, read on the user's Mac (`NSWorkspace.icon(forFile:)`,
  [`LookCategoryMark`](macos/Sources/Tiny/LookCategoryMark.swift)): iCloud Drive, Mail Attachments (Mail's icon), the disk
  (the icon of `/`); never an Apple image file shipped in the app, and a tile when the icon cannot be read. The sidebar's
  rows wear a deeper tile of their own (next rule). Not tiles: buttons (two exceptions, the Projects page's Clean button and the Duplicates page's Move to Trash button, rule below), toolbar and navigation icons, Large Files' kind chips (controls), a process with no icon
  (its plain filled gear stays, so a macOS service never reads as System Settings' own icon), third-party apps (their
  logo), and state icons (their colour, no tile). Why: the owner wants TinySift's macOS categories to read like the system's
  own, and the tile is one of the permanent boxes the rulebook's "icons stand alone" allows here. Doc only: nothing checks it.
  - **Each category tile has its own tone (owner, 2026-12-05).** A category keeps one fixed tone on every page it appears on,
    with the sidebar tile's light top-to-bottom shade, and no two categories in one list share a tone. Tones come from the
    sidebar's band (rule below) and may repeat a page's tone; they stay clear of the state colours. Storage's set, as approved
    on the mock: Documents `#3F6FE0`, Downloads `#2A9DB3`, Pictures `#C25C8E`, Movies `#7B61D9`, Developer `#1F8F7A`,
    System Data `#6E7687`, Trash `#8A7F6B`; the tile behind a real icon that cannot be read takes iCloud Drive `#4C93E6`, Mail
    `#5B63D3`, the disk `#59708F`. **Superseded 2026-12-08:** every tone in this bullet now comes from card rule 5's twelve
    mid-depth tones (`Theme.Look.CategoryTone`), in the one tile style (tone to tone + 28% black, 1 pt 25% white highlight);
    Smart Clean's 25 categories take the twelve in turn, Storage's groups, the disk, the four Browsers part tiles and Projects'
    ecosystems each take one by name, and a tile with no tone of its own takes slate (`Theme.Look.tileNeutral`). Built 2026-12-06 (`Theme.Look.categoryTile`, `storageTile`, `diskTile`): Smart Clean's 25 categories take the band's ten tones in turn, so a list of more than ten repeats from the eleventh; Storage's other groups (Applications, Other Users, macOS, iCloud Drive) took free tones of the band.
    Browsers' part cards (2026-12-07): Space `#5B63D3`, Offline site data `#2A9DB3`, Privacy `#7B61D9`, Extensions `#C25C8E`
    (`Theme.Look.browserSpaceTile`, `browserOfflineTile`, `browserPrivacyTile`, `browserExtensionsTile`).
    Why: the owner wants each tile told apart at a glance, as in System Settings; a repeat with a sidebar tone is accepted
    because about ten tones fit one band once green, orange and red are out. Doc only: nothing checks it.
- **Sidebar rows lead with a deep System Settings tile (owner, 2026-12-05).** Every sidebar row, Monitor and Clean alike, starts
  with a 24 pt tile in its page's tone with a light top-to-bottom shade and a white glyph, the `.fill` SF Symbol where one exists.
  Tones: Overview `#3F6FE0`, CPU `#6E7687`, Memory `#2A9DB3`, Agents `#7B61D9`, Smart Clean `#B8742A`, Large Files `#1F8F7A`,
  Browsers `#2F86D6`, Storage `#5B63D3`, Login Items `#C25C8E`. A new page takes a tone clear of the state colours (ok green,
  warning orange, critical red). Why: the owner picked this over the old look and seven tries so every page reads like a
  System Settings item, and a tone near a state colour would read as a warning.
  - The glyph is semibold in every tile. Why: an outline symbol (one with no filled form) then weighs like a filled one.
  - Rows sit 8 pt apart; every name is `ink` at Medium 500, and the picked row's text does not change: only its fill marks
    it (the 2 pt bar was dropped from the sidebar on 2026-12-08: the owner saw it crowd the tile; tables keep their pick bar). Why: a pick that changes weight or colour makes the list shift as the pick moves.
  - Not taken from Shedi: its full-row blue pick and its coloured section dots. Why: the owner rejected anything that reads as
    a copy of Shedi.
  - This tile, the category tile above and the Clean button's tile below are this product's exceptions to the global rulebook's "Icons stand alone. No
    permanent box around an icon" (`~/.claude/rules/frontend.md` §5); this file wins over it.
  - Sidebar rows (owner, 2026-12-08; spec 2026-12-08-sidebar-figures): 34 pt rows, the name at `lead`, a figure at `label` in `ink3`,
    the tile in the same one tile style as every other tile; page tones above stay. A figure shows only where the app knows it:
    Storage's free space (`248 GB free`, the word drops when the row has no room, red when the disk is critical), Smart Clean's
    figure as before, Large Files, Duplicates, Projects and Browsers the found total of that page's last scan (kept 7 days across
    launches, blank while the scan runs, after a failed or stopped scan and before the first one), Login Items the item count
    (read once at launch). Built 2026-12-08 (`AppState.sidebarValue(of:)`, `SidebarFound.swift`).
  - Built (2026-12-06): `SidebarRowFace` draws every row's tile and `Theme.Look.pageTile` holds the nine tones; search results and the folder options reuse them. The scan heroes keep their older tones for now. Doc only: nothing checks it.
- **A button that opens another macOS app shows that app's own icon (owner, 2026-12-05).** The icon is read from the
  installed app at runtime (`NSWorkspace.icon(forFile:)`), never bundled and never an SF Symbol: the `System Settings`
  button wears System Settings' icon, 24 pt (20 pt on a folded line); a Browsers extension's `Remove in <Browser>` button wears
  that browser's icon at the row-mark size (20 pt). Why: the app's icon says the click leaves TinySift
  for that app, which `switch.2` and `arrow.up.forward.app` did not. Doc only: nothing checks it.
- **Every forward button wears its glyph in the page's tile (owner, 2026-12-06).** Inside the forward button, the
  `trash` symbol sits in the page's sidebar tile (same tone, same light top-to-bottom shade, semibold white `trash.fill`): 24 pt on
  the hero, 20 pt on the folded line, dimmed with the button when it is disabled. The button's pill, label and states stay the
  Capsule's. It began on the Projects `Clean` and the Duplicates `Move … to Trash…` buttons and the owner extended it the same day to every hero
  forward button: Smart Clean's `Clean` on Results, Large Files' `Move to Trash…`, Storage's `Clean Inside …` and the rest (the symbol
  is `trash` or `xmark.bin` by what the action does, drawn in its `.fill` form in the tile). Why: the owner picked it on the Projects mock over the plain symbol, so the one action on the page carries the page's tone like its sidebar row, and saw a mix of tiled and plain buttons as the flaw. These are the only buttons this file lets hold a tile (the "Not tiles" rule above), and a
  second exception to the global rulebook's "Icons stand alone" (`~/.claude/rules/frontend.md` §5). Doc only: nothing checks it.
- **Browsers is one table with a profile panel (owner, 2026-12-06).** The page ([`BrowsersTableModel`](macos/Sources/Tiny/BrowsersTableModel.swift), cut over 2026-12-11) draws the Clean-page frame: a hero ("Ready to clean N GB, X of Y profiles") with the forward button at its right end (`trash` in the `#2F86D6` tile), `Scan again` in the header, and one table card whose browser group lines (logo 30 pt, flush left) sit over profile rows indented under them (20 pt avatar). The header and every row share one column grid (tick, avatar, name and email, Cookies and Size right-aligned, size track, chevron). A row opens that profile's detail (Space, Offline site data, Privacy, Extensions, Open tabs, a quiet `Clean profile…`) in a 430 pt right panel over a dimmed page; it closes on an outside click and Esc. The panel's part cards tick with the same tick box as the rows, wear a System Settings tile at their head (rule above), and list each extension with its own icon, the manifest's that core reads (`FfiBrowserExtension.icon_path`), or the puzzle piece when it has none. A row's one tick box is the profile (owner, 2026-12-07): it covers Space and Privacy (offline site data stays in the panel), acts when either has something to clean, reads on, mixed or off, and a press on off ticks both cleanable parts while one on on or mixed unticks both; only Space starts ticked. A running browser's group line says `Running`, and its rows can be ticked too: Clean then asks to quit it with the app's own Quit confirmation (one browser at a time), scans again once it has quit and asks for the Clean; declined, nothing cleans, and a browser the app cannot quit from here (several copies, not listed) keeps the button off with the quit line's reason as its tooltip. The Privacy bar is neutral grey. Why: the mock's one-table frame put the button where the other Clean pages have it and let the rows line up on one grid. Doc only: nothing checks it.

### Clean screens

Decided on 2026-11-05 from the Headroom mock (direction A · Headroom and palette Charcoal), amended on 2026-11-06
for Smart Clean: Smart Clean's cards are mini tiles and the ring has three families. Since the cut-over of 2026-11-08
([`NavigationSections`](macos/Sources/Tiny/NavigationSections.swift)) every build lists the sections below with Smart Clean; the
capsule sidebar and the single Clean screen are gone (2026-11-29), and the three per-screen Clean screens (Caches & Logs,
Developer, Files & Trash) are deleted (2026-12-05).
The Charcoal surfaces apply to every screen.

- **The panel is solid, and in dark so is the window around it** (amended 2026-11-10, see Window shell above). In dark the
  window, the sidebar included, is `#1A1A1D`, the panel `#1F1F22`,
  a tile `#262629`, Smart Clean's three cards `#2C2C30` with the lit top rim and shadow of a tile, and `Theme.textMuted` is
  `#868E96` so muted text keeps 4.5:1 on a tile ([`Palette.swift`](macos/Sources/Tiny/Palette.swift)). Light keeps its
  surfaces, and its window stays the system sidebar glass.
- **Each Clean screen has one tone** (`Theme.cleanTone`, by hue slot in `Theme.cleanHueHex`): Caches & Logs amber `#C58302`,
  Developer blue `#3983DE`, Files & Trash pink `#D0507E`, with light-appearance values `#A86D00`, `#1F6FCC`, `#B8395F`. A
  fourth and fifth screen would take green `#34A56C` and violet `#8F6BDB` (light `#1E8A57`, `#7650CE`), which a screen keeps
  for good; from a sixth screen on no hue is added and the smallest screens share one grey. All five sit in one lightness band
  (OKLCH L 0.61–0.68, chroma 0.13–0.18, checked in `CleanRoundButtonTests`) so no screen outweighs another. A tone shows in three strengths only: full (the screen or tile name, data bars), own (about 40%
  into the surface: the part only a row's own Clean removes) and track (about 9%: a bar's track). The tones are fixed values,
  not system colours, so each strength has an Increase Contrast variant: full lifts to 4.5:1 and own to 3:1. This is the
  Clean screens' exception to "data is system Blue". Amber is identity, never severity: a Clean warning takes the warning colour, system Orange, whose hue sits about 3–4° from amber's
  (checked 2026-11-08, accepted by the owner), so on Caches & Logs the symbol and the word carry the difference, never the colour.
- **No colour on controls or status.** Every button, the Review panel's checkboxes and every
  consequence pill take the neutral primary; a pill is a grey fill under secondary text, so its word carries the
  meaning. Colour lives only in data. The chosen sidebar row
  keeps the info tone.
- **Headroom screens replace grouped insets** for Smart Clean. The screen leads with one reading, not
  a hero tile: free space now and after Clean. Under it a stepped bar and ranked rows
  ([`LookSmartCleanResults`](macos/Sources/Tiny/LookSmartCleanResults.swift)). A row has a plain name, a neutral
  pill, one caption, a bar, the amount and Review; report-only categories are one sentence at the end, never
  ranked. Every figure is what Clean would remove.
- **Smart Clean's cards are mini tiles that are checkboxes** ([`SmartCleanCards`](macos/Sources/Tiny/SmartCleanCards.swift)).
  A grid of columns at least about 148 pt wide with small gaps, largest first, never reordered by a click. A card holds a 5 pt dot
  in its family's tone and the name in secondary text, the figure (`3.10 GB of 9.30 GB` when partial, the "of" muted), and one 3 pt
  bar on a scale all cards share. No caption line. The selection mark sits top right in the neutral primary (VX2), never a family
  tone: a filled check when selected, an empty muted circle when not, a dash when partly selected. A card not selected dims its
  figure to muted text and its bar to the own strength. Review is a small neutral chip, drawn on hover or keyboard focus only.
  After a run a cleaned card stays, dimmed, with its result word where the figure was.
- **One checkbox, and only it ticks (owner, 2026-12-11).** Every checkbox is the rounded square of `LookTickBox`, never a circle (a
  round mark is a radio: one choice of several). In a list or table, only the checkbox (and Space on a focused row) ticks; a click
  anywhere else on the row, and Return, open the item's Review or details, and do nothing on a row that has none. A control that is only
  a checkbox with its label (select all, a modal's tick-all) takes the click on the label too. Why: a click meant to look at an item
  also selected it for deletion. Doc only: nothing checks it.
- **Smart Clean's Review is a modal over the list page (2026-12-03)** (RM1 to RM7; it was
  a panel, decided 2026-11-14). A click anywhere on a row of the category table opens it, as
  its `›` button (muted, brighter on row hover, a soft fill on its own hover; tooltip `Show items`) and Return do; only the checkbox and
  Space tick, and Browser Caches opens the Browsers page. The page has no right-hand panel: its columns keep their width when the modal opens or closes, at the minimum
  window too. The modal is a card centred over the page on a dim scrim ([`LookReviewModal`](macos/Sources/Tiny/LookReviewModal.swift), shared
  with Large Files' modal): 400 pt wide (Large Files 360), at most 440 pt tall and never closer than 28 pt to the window's edge, a fixed
  header and foot and a body that scrolls with its scroller always shown, a 12 pt corner. ×, Escape and a click on the scrim close it and
  focus returns to the row it opened from; it fades over 0.15 s, at once under Reduce Motion. The header is the category's tile
  (`LookCategoryMark`, as in the table), its name (the one semibold text of the modal), `<size> · <n> items` muted and ×. The body opens
  with the soft box of what removal does (one line per fact with a muted symbol; the line that cannot be undone first, in system Orange's
  triangle, never coloured text), then one flat list: no tool sub-group rows, so a row is a 13 pt checkbox, the name, a muted second line
  that starts with its tool (`Go · Modified yesterday · ~/Library/Caches`, `pnpm`, `npm`, `Cargo`), and the size, 34 pt tall with no icon;
  what an app holds and what is report only follow under their sentences, without checkboxes; hover shows `Always keep…` and Show in
  Finder, and Keyboard focus on a row is the selection tint, never a ring. Every text is one step below the page (name 12, second line
  11) and regular weight. The foot is the tick-all checkbox with `N of M · <size>` and a quiet `Done` that closes it; there is no Clean in
  it, the toolbar's Clean is the only one. `Review Selected…` opens the same modal with one head (three-state tick, name, amount) per
  ticked category and the flat list under each. A tick in the modal is the table's: the row, the hero and Clean follow at once
  ([`CleanReviewPanel`](macos/Sources/Tiny/CleanReviewPanel.swift) in the `modal` style of `CleanReviewPanelStyle`).
- **Large Files' details are a modal too (2026-12-03)** (RM2 to RM4, RM7; the right-hand
  details panel of DS85/DS88 is gone). A click anywhere on a row opens the file's modal and picks nothing; only the row's checkbox picks.
  A picked row keeps the pick bar and the blue size bar, and the row the keys are on takes the hover tint. Every row ends in a `›`
  (shared with Smart Clean's, tooltip `Details` and `Space · Quick Look`) that opens the modal; Return on a focused row does too and Space
  stays Quick Look. A `Remove these elsewhere` row cannot be picked: it opens the same modal, and hover keeps `Open in
  <app>` over the size bar, left of the `›`. The modal is the shared shell at 360 pt ([`LookLargeFilesModal`](macos/Sources/Tiny/LookLargeFilesModal.swift)):
  the file's own icon (24 pt), its name (the one semibold text) and its kind, ×; the body is the size figure with its unit (and the
  `up to` lead) beside `Modified`, `File` / `Goes` / `Stays`, `On disk`, `From` and `Where`, `What it is`, `If you remove it` and
  `<app> is running`, with no preview box; the foot is icon-only `Quick Look` and `Reveal in Finder` on the left (tooltips and accessible
  names) and `Move to Trash…` for that one file on the right through the usual confirmation, or `Open in <app>` on a group 5 row. No
  `Pick` button. Text is one step below the page, regular weight. The toolbar's status no longer says `Review before moving`.
- **Smart Clean's hub is the Scan button.** Centred before and during a scan, with a neutral ring that
  is progress ([`LookSmartCleanHub`](macos/Sources/Tiny/LookSmartCleanHub.swift)); once there are results the page leads with its
  ready-to-clean hero. The Smart Clean panel is flat for now: no stage light, no
  full-window gradient or 3D object. The scan hub's glow (next) is the one light on a Clean page: the page's tone behind its
  ring, soft and still.
- **A page that waits for a scan is known by its hub (2026-11-28).** Smart Clean, Large Files and Browsers
  share one frame, look v2's 140 pt ring ([`LookRingHub`](macos/Sources/Tiny/LookRingHub.swift)), and before and during a scan each
  draws its own hero on it in the tone of its sidebar icon ([`LookScanHeroRing`](macos/Sources/Tiny/LookScanHero.swift),
  `Theme.Look.HubTone`; what each state draws is [`ScanHero`](macos/Sources/Tiny/ScanHeroModel.swift)). Before a scan the mark is
  in the tone, the track is the tone mixed into the track colour, and one glow of the tone sits behind the ring; it brightens
  while Start Scan is under the pointer and nothing else follows the pointer. Smart Clean's ring is one tick per place its scan
  names, around the broom; Large Files keeps its track and its symbol; Browsers carries the icons of the browsers core's discovery
  finds, evenly from 12 o'clock around the globe, each on a disc in the page's colour so the ring never crosses an icon. Browsers'
  states with no list (before a scan, scanning, no browsers found, a failed scan) are this hub in place of a card over the page:
  the toolbar then has no button, Start Scan is in the body and ⌘R scans from the hub
  ([`LookBrowsersHub`](macos/Sources/Tiny/LookBrowsersHub.swift)). While a scan runs the ring turns neutral and one stretch in the
  tone turns over it (Motion); the scan's figures sit under the title, as Smart Clean's three: Large Files' count over `Checked`,
  Browsers' `2 of 3` over `Browsers`, with the icon of the browser being read inside the ring and its name in the title. Stop
  sits under the figures, and a figure's room is kept before it has a value, so nothing moves when it appears. The hub's title is
  one type step larger (`title`), on one line. A finished state draws none of this: it keeps the neutral ring and its state mark,
  so an identity tone never competes with a state colour.
- **The sidebar has sections, not tools.** Two small, non-clickable headers, MONITOR (Overview, CPU, RAM, Agents)
  and CLEAN (Smart Clean, Large Files, Browsers, Storage). Every row has one style
  and no badge; no capsule or card, and a row's reading is one short value (Smart Clean's is rounded to fit, above)
  ([`NavigationSections`](macos/Sources/Tiny/NavigationSections.swift)).

### Docs ramp: clear blue

One OKLCH ramp at hue 250 with chroma up to 0.11. Since 2026-10-20 only the light `/docs` pages use it;
take their brand colours from these steps instead of picking new hex values per element. The app icon
keeps its own blue.

| 50 | 100 | 200 | 300 | 400 | 500 | 600 | 700 | 800 | 900 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `#F1F8FF` | `#DDEDFF` | `#BADBFF` | `#97C6F7` | `#73ADE7` | `#5590CC` | `#3D75AC` | `#2A5B8A` | `#1C4267` | `#0B2843` |

- **Primary is step 600 `#3D75AC`.** It carries white text at 4.8:1, so it is the lightest
  step for filled buttons and links on light backgrounds.
- Step 500 fills progress, step 100 is the quiet tint for tracks, and step 900 is text on
  brand tints.
- Smoky blue `#91AEC9` survives only as a tint inside gradients. Its chroma is too low to
  pair as a flat UI colour.

### Where colour goes

- Colour appears in a few meaningful moments per surface: data in system Blue and a reading that
  is not fine in orange or red. Everything else is neutral.
- A CLEAN page has one identity tone (`Theme.Look.navSmartClean`, `navLargeFiles`, `navBrowsers`, `navApplications`,
  `navStorage`): one lightness and chroma, clear of the data ramps, the state colours and the action blue. It fills the page's
  sidebar tile (a white `.fill` glyph on the tone, since 2026-12-03) and sits, before and during a scan, on its hub's hero
  (Clean screens), and adds no hue of its own. It says which page this is, never a state: a finished state's ring and mark take the neutral and state colours alone.
- The landing hero (dark since 2026-10-19) leads with Monitor and Clean since
  2026-11-08: a two-line headline, a one-line lede and Download, then the app's window drawn in code
  as glass over a blurred glow of the page's tones. The window plays five jobs on sample
  data, opening on Overview, with no job pills and no visible caption; its sidebar navigates.
  The website's type comes from its own family; the app keeps SF.
- On the landing page the main call to action takes the app's Capsule look: a 40 px
  full-radius pill in the foreground colour with background-coloured ink, and a trailing Apple mark.
  A press scales to 0.96; reduced motion keeps only the colour change.
- Status, actions and progress never share one tint. On the home page green appears only inside
  a status pill (`--success`), blue only as data, and every other button, link and
  focus ring stays neutral. On `/docs` a success tag uses a green ramp at the same
  chroma (fill `#DBF2DF`, text `#2B663B`) plus a check mark.
- Verify contrast for the actual foreground/background pairs. Status and risk must also
  have a label or symbol; colour alone must not carry their meaning.
- Supporting colours stay adjustable within these rules: backgrounds, borders, selection
  fills and semantic colours may evolve to suit the surface and preserve contrast.

### Headlines and references

- No serif display face. The landing hero pairs one headline line with a short lead and the
  Download beta button, and shows no commands: TinySift is presented as a Mac app you use with the mouse,
  with the CLI backstage (decided 2026-10-12).
- Learn principles from reference apps such as Supaste, CoolDock and Letra, but do not copy
  what identifies them: an italic serif second headline line, a dark-to-white sky gradient
  under a centred Apple-logo eyebrow, a floating black navigation pill, rolling-hills
  wallpaper behind every screenshot, or their exact blues.

## Board (in design; development and canary builds only)

The main window is being redesigned as a **board of live tiles** grouped in dark strips, with no sidebar. Until the owner
turns it on for release it ships behind a development-only switch ([`WidgetBoardSwitch`](macos/Sources/Tiny/WidgetBoardSwitch.swift)),
and every rule above keeps governing the released app. Built so far (step 1, 2026-12-13): the tokens below, the blocks
`BoardTile`, `BoardStrip` and `BoardRingGlyph` ([`BoardTile.swift`](macos/Sources/Tiny/BoardTile.swift)), the geometry in
[`BoardLayout`](macos/Sources/Tiny/BoardLayout.swift), and a board window with the top bar and a live SYSTEM strip
([`BoardView.swift`](macos/Sources/Tiny/BoardView.swift)); scenes `board`, `board-worst` and `blocks-board-tiles`. Step 2 (2026-12-13) adds every strip with real data, the disk chip and tiles that open the existing pages
(`BoardStrips.swift`). Step 3 (2026-12-14) adds CPU's and Memory's popovers ([`BoardPopover.swift`](macos/Sources/Tiny/BoardPopover.swift)). The Startup disk sheet (2026-12-14, D31) is the first sheet ([`BoardDiskSheet.swift`](macos/Sources/Tiny/BoardDiskSheet.swift)). Step 4 (2026-12-14) adds the Smart Clean Review sheet and its Empty Trash dialog ([`BoardReviewSheet.swift`](macos/Sources/Tiny/BoardReviewSheet.swift)). Decisions, data sources, states and build order are in the
[widget board spec](docs/specs/2026-12-13-widget-board.md); this section holds only the visual rules. Lines without
"inferred" are the owner's decisions of 2026-12-13, made on Stitch renders (project "Sift macOS Design System").

- **Source of truth (owner, 2026-12-13).** This file and the spec are authoritative. The scratch design file Stitch reads
  is only its input: changes flow one way, from the repository to it, before a Stitch session.
- **How this file changes (owner, 2026-12-13).** While the board is behind the switch, this section grows beside the
  current rules, which stay because the released app still has the sidebar. The shared rules (`TypeScale`, no focus ring,
  `.mayCutOff()`, radii, contrast) apply to the board too, except where this section names an exception. At cut-over, the
  same commit removes the sidebar, page and old Overview rules and drops the development-only label from this heading.

**Scope of the exceptions.** The board decides three things differently from [App colour](#app-colour-since-2026-10-20)
and [Cards](#layout-spacing-radius-and-type): its action colour is system Blue (the forward button stays neutral
elsewhere), its cleanable colour is green (Cards rule 5 makes blue "ready to clean"), and its geometry steps by 10 pt
(Visual axes rule 3 lists `Theme.Space` steps). These hold on the board, its popovers and its sheets, and on the menu bar popover
(released 2026-12-14), only. Whether
they become app-wide at cut-over is an open question in the spec.

### Direction

- A board of tiles in five strips, one rule per strip: **SYSTEM** (live readings, no scan), **CLEAN** (Smart Clean
  and its biggest groups), **TOOLS** (features with their own scan), **APPS**, **AGENTS**. TOOLS and APPS share one
  row, so the board reads as four rows. Every former sidebar page has a tile.
- No sidebar. The top bar holds the **TinySift** wordmark (not "Sift"; a rename is a separate decision), a segmented
  control `Board · Agents`, a warning chip for machine alerts, and a circular "…" button whose menu holds Edit Board,
  Search (⌘K) and Settings… (⌘,).
- Monochrome white on near-black; colour appears only on live data.
- Details open in a popover or a sheet from a tile, never inside the tile. Sheets are designed anew in the board's
  style; they do not port the old pages' layouts.
- The board is the whole window: nothing on it opens a sidebar page. A page with no sheet yet stays shut and a toast says
  `<Page> isn’t on the board yet.` (owner 2026-12-14, spec D68).
- Dark appearance first. The light appearance is designed later, and the board stays behind the switch until then.

### Layers

Depth is an order of lightness, darkest to lightest: **strip → window → tile**. A tile is always the lightest layer, or
it reads as a hole (the CoolDock reference order, darker tiles, looked sunken without a wallpaper behind the window).

| Layer | Stitch value | App token (`Theme.Look.Board` in `Palette.swift`) | Rule |
| --- | --- | --- | --- |
| Window | `#1C1C1E` | `Board.window` = `Theme.Look.page` (same value) | Plain fill, no gradient. |
| Strip | `#050505`, shadow `0 24 60` at 55% black | `Board.strip`, `Board.stripShadow`, `stripShadowY` 24, `stripShadowRadius` 30 (SwiftUI's radius is about half a CSS blur) | Floats on the window; radius = tile radius + strip padding. |
| Tile | `#2A2A2C`, 1 pt inner rim at 12% white, 1 pt top highlight at 6% white | `Board.tile`, `Board.tileRim` = `Theme.Look.border` (12% white), `Board.tileHighlight` | No drop shadow. |
| Sheet, popover | `#161618` at 96% with blur, board dimmed behind a sheet | `Board.sheet`, `Board.sheetFill` (96%), `Board.sheetRim` (10% white), `Board.sheetScrim` (black at `dimmed`); rows and the summary card `Board.row` (5% white), hovered `Board.rowHover` (8%), round buttons `Board.button` (10%, 16% hovered) | A popover does not dim the board. Drawn first by the Startup disk sheet (`BoardSheetFrame`, 2026-12-14). |
| Agents tab list | `#161618`, 1 pt rim at 10% white, 30 radius, no shadow | `Board.sheet`, `Board.sheetRim` | An exception to this order (owner, spec D132, D135): the SESSIONS panel is darker than the window and its rim draws its edge; only this panel. |
| Text | `#FFFFFF` value, `#959595` caption, `#5B5B5B` fine print | `Board.value` = `ink`, `Board.label` = `ink2`, a tile's label `Board.tileLabel` = `ink` (13.3:1; owner, D69), `Board.caption` = `ink3` (`#A9AEB8`, a step lighter than Stitch's caption, kept because it is the app's quiet ink and Increase Contrast raises it; inferred, agent); fine print open (see spec) | `#5B5B5B` on `#2A2A2C` is under 4.5:1. |

New values go into `Palette.swift` as tokens, never as literals in a view; [`check-token-values.py`](scripts/check-token-values.py)
holds its ceilings.

### Colour roles

| Role | Stitch value | Use | Never |
| --- | --- | --- | --- |
| System Blue (`NSColor.systemBlue`) | `#007AFF` | Buttons, the selected tile's 2 pt ring, links, the selected segment | Data; text on a row or sheet, which reads under 4.5:1 (a row's `Show N more` draws white with a chevron; owner 2026-12-16, spec D85) |
| Green (`NSColor.systemGreen`) | `#30D158` | Only the Smart Clean total, its bar (one full green, segments split by 2 pt gaps in the children's order; owner 2026-12-14, spec D56), a 6 pt dot before a CLEAN child's caption, and the Result sheet's freed figure when it leads (spec D72, D76) | Any other size (rejected: too much green lost its meaning) |
| Cyan | `#3CD3FE` | CPU: the tile's ring glyph, the popover's usage line, and the Processes sheet's lane; its breakdown takes two lighter solid tints (`#94E7FE`, `#CEF4FE`, `Board.cpuParts`) for agents and macOS, each over 3:1 on the sheet, with the bar's 2 pt gaps (`partsGap`) and the legend's words telling them apart (spec D224); Idle keeps the track's fill and an outlined legend swatch | Faded opacities for the parts (`StatsCategory.shade`) |
| Purple | `#AF52DE` | Memory: the ring glyph, the Pressure line, and the popover's "Where it went", with two lighter tints (`#CB8FEA`, `#E3C2F3`) for compressed and macOS so every part reaches 3:1 (inferred, step 3) | Faded opacities for the parts |
| Orange (`NSColor.systemOrange`) | `#FF9230` | The top bar's warning chip (orange words and dot on the app's `warningWash`, no rim), shown exactly while the `diskFull` alert would fire (D45); a tile's "Scan failed" triangle; the held-app triangle of the Review sheet and of any board sheet whose app must quit (the Browsers sheet's `<browser> is open` line; spec D204) and a group's "in use by" line; on the Agents tab a limit at 10% or less and a repo's "N above one core" pill (with a small filled triangle), and a limit bar's run-out tick with a 1 pt gap each side (spec D137); in a Processes level, a 5-minute memory growth at the critical line and a low `Spends` line (never red: nothing there is irreversible) | Errors in the top-bar chip |
| Red | `#FF383C`; the button takes `Theme.destructiveFill` (D40) | Irreversible actions only (Empty Trash's button, "Can't undo") | |

The Stitch hexes are macOS 26's dark system values; the build takes the system colours so they follow Increase
Contrast. Tokens: `Board.action` (System Blue), `Board.cleanable` (System Green), `Board.warning` (System Orange), and
`Board.cpu` and `Board.memory` with Stitch's cyan and purple, over the ring's `Board.ringTrack` (10% white). Cyan and purple against the app's own `Theme.Look.memory` (`#9B63FA`) and `parts` cyan are an open question.

The [Contrast](#app-colour-since-2026-10-20) rule holds on the board (measured on the renders, 2026-12-13):

- **Exception (owner, 2026-12-13, spec D40):** a System Blue button keeps a white label at 4.0:1, as macOS's own push
  buttons do. The red destructive button does not take `#FF383C` (3.6:1 with white): it takes `Theme.destructiveFill`. "Can't undo" in red text on a row is 4.45:1: it takes the critical tone's text colour.
- Captions `#959595` pass (4.8:1 on a tile, 6.0:1 on a sheet); `#5B5B5B` does not (2.1:1) and is for disabled text only.
- Every bar part and mark reaches 3:1: the startup disk's free dots are 14% white (Stitch's `#2A2A2A` is invisible on the
  tile), an unticked checkbox's edge is at least 45% white, and Smart Clean's bar and Memory's parts are told apart by
  gaps and words, never by faded opacity alone. The Startup disk sheet's group shades run white to `#6B6B6B` (`Board.diskShades`,
  3.4:1 on the sheet; inferred, agent, 2026-12-14), not the render's `#5B5B5B` (2.7:1); `Not measured` is hatched.
- Sizes follow Visual axes rule 6: MB under 1 GB, one rounding rule per unit in a list.

### Tiles

- Every tile is 100 pt tall. More content makes a tile wider, never taller: 1x 100, 2x 210, 3x 320, 4x 430 pt (the
  widths include the 10 pt gaps they span).
- Tiles keep their width class and never stretch. A strip hugs its tiles, is centred in the window, and carries its
  label above its own left edge.
- Anatomy: a context row (a 14 pt glyph or the real app icon, then the label), then **one value and one caption** as a
  tight group, plus at most one graphic. Values sit on one baseline across a strip. A label stays on one line: widen
  the tile instead of wrapping. The label is `caption` at the title weight (semibold) in `ink`, so the name that tells tiles
  apart reads before its caption (owner, D69; `BoardLayout.labelWeight`).
- A CLEAN group's label is its short board name where the catalogue name does not fit a 1x tile (`Xcode`, `Logs`, `Site Data`, `App Cache`;
  `CleanCatalog.boardNames`, owner 2026-12-14, D69); VoiceOver says the whole name.
- The strips scroll vertically only when the window is shorter than them; the top bar stays (owner 2026-12-14, D52).
- Icons: a monochrome white SF Symbol from `SmartCleanGroupSymbol` for a group; the real app icon only where the tile
  is one app (Xcode, Docker, and agents through `ToolLogo`). Every icon sits in the same 14 pt box. No icon mosaics.
  Smart Clean's is its broom (`BroomGlyph`), on the board, the menu bar's board and its toasts, never the `paintbrush.pointed`
  that stood in for it; Pressure's is Memory's `memorychip`, since it opens Memory's popover (owner, 2026-12-17).
- A tools tile whose finished scan found nothing says Smart Clean's words, `Nothing to clean`, never `0 KB`: on the caption's line
  with the scan's age, its value slot empty, as `Unavailable` sits there, since the words are wider than a 1x tile's value
  (owner, 2026-12-17; `BoardTileContent.State.nothing`). A floor of nothing (`0 KB+`, part unreadable) keeps its figure.
- One word per action on every board surface (owner, 2026-12-17): `Scan Again`, `Allow Full Disk Access` (wherever the
  guide opens), `Show in Finder`, `Copy Command`, `Copy Path`; a button's words are in title case. `Check Again` (a permission)
  and `Measure Again` (the disk) are other actions. An icon-only button has its name as its tooltip.
- CPU and Memory: a big number ("36%") with its caption ("4.3 of 12 cores"); the glyph is a 14 pt ring showing the same
  level (round caps, 10% white track). No ring with a value inside it, no ring in the corner.
- No duplicate labels on the board. A tile shows only a figure the code produces, in the code's unit; a scan's figure
  says how old it is; no figure yet is a state ("Scan"), never an invented number.
- A hovered tile brightens its rim and shows a pointer; a selected tile shows the 2 pt blue ring; arrow keys move
  between tiles and Esc clears the selection. The ring marks selection, a state, not keyboard focus, which stays a tint, so
  the app's no-focus-ring rule holds (owner 2026-12-14, spec D59).
- Smart Clean scans in place: while it scans its round arrow becomes a gray Stop (15% white) and the whole tile stops the scan;
  the caption names the place and the count (`Scanning · Xcode · 21 of 54 places`), and a 4 pt white bar fills in the tile's
  bottom inset, ending before the Stop, so the value keeps the strip's baseline (spec D34, inferred placement).
  A running clean looks the same (owner 2026-12-16, spec D78): the value is what the run has processed so far, in white, the
  caption the page's `Cleaning… N of M · P%` (`SmartCleanRefreshRun.caption`), the bar the run's meter, and the whole tile is Stop,
  held while macOS's password dialog waits (built; scene `board-cleaning`).
- A TOOLS tile's scan reads as Smart Clean's does, in its caption only (spec D153): `Scanning · 41,203 checked` under the
  dimmed last figure, the words alone for a scan that reports no count; no bar, since the code knows no total, and no Stop,
  which the tool's sheet holds. A 1x tile falls back to the count alone (`41,203 checked`; from 100,000 on `1.3M checked`,
  inferred, agent, so millions still fit 84 pt). A stopped scan is no failure: the tile reads as before a scan (built;
  scene `board-scan-failed`); a stopped rescan drops its earlier total, as the sidebar blanks the row (built, inferred).
- A failed or `Unavailable` tile opens a reason popover under it, never a toast (spec D150, D151): Smart Clean, the TOOLS,
  Applications, Login Items and an unreadable limit. Smart Clean's arrow stays and opens it; VoiceOver names the click
  `Show why`.
- A tile is one button for VoiceOver, named by its label, value and caption ("Startup disk, 69.5 GB free of 494.4 GB");
  its graphic is named by what it shows, not by its form.

### Geometry and type (mapping to the app's tokens)

| Stitch value | App mapping | Status |
| --- | --- | --- |
| Tile radius 20, strip and sheet radius 30, row radius 10 | `Board.tileRadius`, `Board.stripRadius`, `Board.rowRadius`; 30 = 20 + the strip's 10 padding (Visual axes rule 7) | Inferred; built |
| Strip padding and tile gap 10, unit 5 | `BoardLayout.stripPadding`, `gap`, `Width.points`; a board geometry exception to Visual axes rule 3: the approved tile widths (210 = 2 × 100 + 10) depend on it | Inferred; built |
| Top bar 52 | `BoardLayout.topBar` | Inferred; built |
| Window size | The board's own default: the widest row (TOOLS and APPS, 1030 pt) and 40 pt each side by the four rows' height, computed by `BoardLayout.defaultWindow`; the sidebar window keeps 1440 × 850 | Owner, D49 |
| A size's unit | `12.1 GB`: the number at `figure`, the unit at the figure's unit step (`caption`), so a 1x tile holds it | Agent, step 2 |
| A value too wide for its tile | Steps down to `title`, then `subfigure` (`987.6 GB` in a 1x tile), never past the tile's inset and never cut; every size the app writes fits a 1x tile at `subfigure` (`BoardStripsTests`) | Agent, 2026-12-14 |
| Tile inside (no Stitch value) | 10 pt top and bottom, 8 pt at the sides (`tileInset`, `tileSideInset`), the context row's glyph box 14 pt; then one value and one caption line (`micro`), so `4.3 of 12 cores` fits a 1x tile; only a missing tool's words (`Docker isn’t on this Mac`) take a second line, in a tile with no value | Agent, step 1 |
| Startup disk sizes | One rounding rule per unit (Visual axes rule 6): whole MB under 1 GB, one decimal in GB and TB, for the free figure and the whole alike (`69.5 GB free`, `of 494.4 GB`; `ResourceFormat.diskSize`, which the disk toast writes too); memory's `14.8 of 24 GB` is `ResourceFormat.memoryOf` | Agent, step 1 |
| Inter, px sizes | SF Pro for words, SF Pro Rounded for numbers (`Theme.number`), `TypeScale` steps drawn at 90%; no Inter | Owner, D41 |
| Tile caption (fine print) 10, label 11, caption 12, row title 13 | Read as drawn sizes: 10 → `micro` (tile caption; drawn at the 10 pt floor), `caption` (10.8), `body` (11.7), `label` (12.6) | Owner, D41 |
| Ring value 20, tile value 28 | `title` (19.8), `figure` (25.2) | Owner, D41 |
| Strip label 11, tracked 0.04 em, upper case | `caption` | Owner, D41 |
| Narrow window | A row wraps strip by strip (APPS below TOOLS) down to the 1024 pt minimum; a strip never splits, a tile never shrinks; the strips scroll when the window is shorter than them (D52, which superseded D50's minimum size) | Owner, D42, D52 |

The board names a `TypeScale` step for every text; it adds no font size. The owner chose option A on 2026-12-13: the
board looks like the Stitch renders to the eye, in the app's own fonts and steps.

### Interaction recipes

- **Popover** (quick look, six or fewer items): opens from its tile with an arrow, does not dim the board, Esc or a
  click outside closes it. CPU and Memory open below their tile; Pressure opens Memory's.
  Built (step 3, inferred from the renders): 360 pt wide on the sheet's fill at 96%, 16 pt inset and 12 pt between parts; a
  header with the reading's glyph at `.icon(.medium)`, the size of its `lead` name (Type's `large` row means a
  title at `title` size; spec D157), its name, a quiet word (the chip, the pressure) and a round close button; the figure and
  its caption; one graphic (CPU's last hour as the cyan line with its two ends, then the load; Memory's three-part bar and its
  legend two to a line); `Top apps` in 32 pt rows (icon, name, Quit on hover, figure); "Show all processes" in System Blue.
  It hangs centred under the tile pressed, which shows the selected ring meanwhile.
  The first-scan Full Disk Access popover (D32) hangs under Smart Clean's tile the same way: its title, the draft's one
  sentence, then `Scan Without It` (10% white) and `Allow Full Disk Access` (System Blue) at their own widths at the trailing
  edge, neither the default key (`BoardScanAskView`).
  The reason popover (spec D150, D151; render "TinySift — Board — Scan Failed") hangs under a failed or unavailable tile the same
  way: the tile's glyph at `.icon(.medium)` and its name at `lead` with the round close, no quiet `Scan failed` word (the tile says
  it); the state's own failure message in body text at the label ink, wrapping, never cut; then, at their own widths at the
  trailing edge, Smart Clean's gray `Review Last Scan` while its last figures stay on the board and the blue `Scan Again` (a scan)
  or `Try Again` (Applications' list, Login Items), the first-scan popover's buttons (`BoardPopoverButton`). A retry another
  operation holds (`AppState.boardRetryHeld`) is off, in the quiet gray face, and its reason sits above it in `caption` words
  (`Wait for Clean to finish.`), never a press that closes the popover and changes nothing. A limit's has no
  button: its source is read on its own schedule (`BoardReasonPopoverView`; scenes `board-scan-failed`, `board-reason-worst`).
- **Sheet** (long lists, file previews): 85% of the window's height (the Result sheet hugs its content up to that; owner
  2026-12-16, spec D75), 760 pt wide, 30 pt top radius, a grab handle, the board
  dimmed; Esc or a click on the dimmed board closes it (`BoardSheetFrame`, `BoardLayout.sheet*`). A sheet's title carries no symbol
  (spec D157). A level opens in place with a
  crumb and Back, never a second sheet (D31); a row's hover lights its part of the summary bar and the reverse. A sheet opened
  from another sheet takes its place the same way (spec D154, D158; `AppState.boardFollow`): the one it came from waits behind it,
  drawn and hidden, so Back finds it at its level, open group and scroll. One crumb line per sheet (`BoardSheetCrumb`), under the
  disk sheet's summary or under the header of a sheet with no summary: the round Back (⌘[), then where the person came from in
  caption gray, each a link, and the current level in white only where it is not the title (`‹ Macintosh HD`); a sheet opened
  from a tile has none, and the disk sheet at its own level with no trail draws none. Back goes one step: a level first, then
  the sheet. A link to a sheet already in the trail goes back to it, so the trail never loops; Esc and the dimmed board close it
  all (scenes `board-review-from-disk`, `board-disk-after-clean`).
  It enters as a panel (D74, `BoardSheetMotion`): the dim fades in while the card fades in and rises `distance` (16 pt), within
  `slow`; it leaves, or gives way to another sheet, as one fade within `base`. Reduced motion keeps only the fades, within `base`;
  a scene render shows it settled. A new focus inside the open Review sheet moves no sheet. It still needs the Motion review.
  The Review sheet (step 4, D29, D30; inferred from the render "Sift — Review Sheet" where the spec is silent): `Smart Clean`
  over `<selected> selected of <found> found · scanned <age>`, Scan Again (⌘R; Stop while a scan runs) and Close; the held-app
  line under the header; one flat list of 52 pt rows (the tick box, the group's symbol, its name, its catalogue pill in
  caption gray or `Can’t undo` in red, the figure white when ticked and gray when not, `of <whole>` when partly ticked, a
  round chevron that opens the group's items inside its row); a quiet caption `Not on the board · N groups` after the board's four; `TinySift can’t remove these for you`
  (a size and one action, no tick) and the groups with nothing to clean below them; a footer over a 1 pt rim with the
  confirmation's split in its words (D55) and the blue `Clean <figure>…` (`Clean…` for a selection that adds up to nothing,
  `Clean` while nothing is ticked and it is off; owner, 2026-12-17). After a relaunch the last scan's rows have no tick
  and the footer's button is Scan Again. A held control says why in the footer's words, in the split's place (spec D152):
  Clean's hold (`Large Files is scanning. Wait for it to finish.`), then Scan Again's lock; its tooltip stays. While a scan
  runs with nothing to list, the body is the tile's picture (spec D153): its words and count over the white bar of places
  checked, 320 pt wide (`BoardLayout.sheetScanBar`), and the footer reads `Wait for the scan to finish.` with no button
  (scenes `board-review-held`, `board-review-scanning`). The Startup disk sheet's status line adds a held Measure's reason
  after its own words (`Measured 2 days ago · Wait for Clean to finish.`), and its measuring body shows the walk's words and
  count over the same bar where core knows the volume's count, a small spinner beside the words where it does not (scenes
  `board-disk-held`, `board-disk-measuring`).
  A group's items open inside its row (track A, D79 to D81, D85; render "TinySift — Review Sheet — App Caches"), one group at a
  time, the chevron turned down: a 1 pt rule at the sheet's rim colour under the group's line, then 36 pt items whose tick sits
  under the group's symbol and whose size ends where the group's figure does; the name in body white (gray when unticked), one
  caption line (the tool first when the group spans several categories, the fact, the folder when the items do not share one),
  orange when an app or a process holds the item; Show in Finder and `Always keep…` as 24 pt round buttons before the size on
  hover or keyboard focus; ten items, then `Show N more · <size>` in white with a chevron (D85), which lists the rest and ends in
  `Show fewer`. A group's items slide open below its line, or away, within `base` (at once under Reduce Motion). What was clicked
  stays under the pointer: opening a group below the open one fades that one's items out in place within `quick`, closes it while
  the list holds the clicked line where it was on screen, then only the new items open; `Show fewer` holds its line the same way (owner, 2026-12-17). A held or report-only item has no tick, and why follows the items in caption gray. The Trash lists its five
  largest with no tick, then the rest in one line. A child tile opens the sheet with its group open (D79).
  The tool sheets (track B, D90 to D94, D104 to D111; first built: Large Files, [`BoardLargeFilesSheet.swift`](macos/Sources/Tiny/BoardLargeFilesSheet.swift) on the shared blocks
  of [`BoardToolSheet.swift`](macos/Sources/Tiny/BoardToolSheet.swift)): the header's title over `<scope> · scanned <age>`, Scan Again (⌘R; Stop while a scan runs) and Close; a summary card with the figure, `<size> selected` and one bar; a row of chips
  (`All` with no count, only kinds that have files, the size floor's menu pinned last, wrapping rather than scrolling); one flat list of
  52 pt rows whose details open inside the row (one at a time); ten rows, then `Show N more · <size>`; the result line under the header with no ×; a footer
  over a 1 pt rim with `N of M selected` and the blue button naming its size (scenes `board-large-files*`). Rows that belong to a
  row (a project's worktrees, [`BoardProjectsSheetView.swift`](macos/Sources/Tiny/BoardProjectsSheetView.swift)) sit indented under it, their ticks in one column under its symbol; a row that
  cannot be ticked has a lock in the tick's place and says why on hover and keyboard focus; a row's state is gray words, no dot (D114; scenes `board-projects*`).
  A tool sheet whose rows have nothing to open draws no chevron and keeps its column; a row that cannot be ticked shows a lock, or
  nothing where it only informs, in the tick's place. A group of one kind of thing carries its symbol in the rows' picture column and
  what removing it means under its name. Once a removal that ends the list's use has run, the footer's one button is Scan Again
  (Docker, D117; [`BoardDockerSheet.swift`](macos/Sources/Tiny/BoardDockerSheet.swift); scenes `board-docker*`).
  A tool sheet with several lists puts a compact segmented control, its selected segment System Blue, under its header, and ticks exist only under the segment that
  cleans; a running app's line carries the orange triangle and its Quit; a result line with no Undo has a × (Browsers,
  [`BoardBrowsersSheetView.swift`](macos/Sources/Tiny/BoardBrowsersSheetView.swift), scenes `board-browsers*`).
  A tool's review and its report take the sheet's place in the same frame, never a second sheet (D97): a round Back, the app's icon when
  there is one, the title, Close, and the confirm in the same rimmed footer; Close is refused while a move runs (Applications,
  [`BoardApplicationsReviews.swift`](macos/Sources/Tiny/BoardApplicationsReviews.swift), scenes `board-applications*`).
  The Processes sheet (D99, D218 to D227; [`BoardProcessesSheetView.swift`](macos/Sources/Tiny/BoardProcessesSheetView.swift)) is no tool sheet: the same frame, header and 52 pt rows, but a
  `CPU · Memory` switch, the lane and range across the width, one 8 pt Breakdown bar in solid tints, and a table whose rows end in a chevron and
  open a level in place (crumb `Processes › <name>`, [`BoardProcessesLevelView.swift`](macos/Sources/Tiny/BoardProcessesLevelView.swift)); a level's footer holds Force Quit on the destructive fill and Quit
  on System Blue, neither ending in `…` (scenes `board-processes*`).
  The Result sheet (track A, D39, D70 to D77, D83, D84; render "Sift — Result Sheet"): opens by itself when Smart Clean's run ends and
  hugs its content; `Cleanup complete` or `Cleanup stopped` over `Smart Clean · <age>` and Close; the run's figures on one baseline,
  the lead at `figure` and the rest at `title`, 1 pt rules between them, freed green only when it leads, `moved to the Trash` with a
  quiet Empty Trash; `Free now <x> · was <y>` in plain digits with a quiet `Show Disk` in Empty Trash's face (spec D155; the disk
  sheet takes its place, measures nothing, and while its measurement predates the clean reads `Measured before this clean` over
  Measure Again, D159) and Done's facts in caption gray and label ink; `Stayed` with one row per cause (a small
  orange line triangle, the sentence wrapping, its action, a round disclosure that opens the cause's paths inside the row: a 1 pt
  rule, then 36 pt lines largest first with the name, the folder as one caption line cut in the middle and the size, Show in Finder
  on hover or keyboard focus, no tick, `Gone · <folder>` and no Show in Finder for a path gone since the run, a hovered line in
  `rowHover` in place of the row's 5%, and after ten `Show N more · <size>`; the parts between the header and Left to clean scroll once
  they pass the sheet's share; spec D156, scene `board-result-stayed-open`); the GitHub invite with a white star; then `Left to clean <figure> in N groups` and
  the blue Review over a 1 pt rim. The Review sheet carries `Last clean: …` with Show Result while the run's report stands.
- **Confirmation**: the app's `ConfirmDialog`, centred over the dimmed board, never a popover, for anything that cannot
  be undone. Cancel is the default for Return and Escape; the destructive button is red and names the action.
- Never delete in one click on a tile. A destructive button names the size ("Clean 12.1 GB").
- **Edit Board** edits in place from the "…" menu: the top bar shows Edit Board, Reset Board and Done; a tile gets "−"
  and drags within its own strip; rows reorder with their label's arrows; hidden tiles wait in a HIDDEN tray with "+";
  a right click offers Move Left, Move Right and Hide. Tiles the app generates (CLEAN's groups and More, agent sessions)
  are locked, with one gray note per strip saying why; an AGENTS limit tile is fixed and editable (D122). Smart Clean has no
  "−", so CLEAN always keeps a way to scan (D58). Reset Board acts at once with no confirmation and turns into Undo Reset in
  the same place until Done (D57, D121). Tiles keep full opacity while editing; the approved render "Sift — Edit Board"
  dims them, and the spec wins (D120). The "−", "+" and arrow
  controls keep their small glyphs on a hit area of at least 20 pt.
- A control that appears on hover (a popover row's Quit, the Startup disk sheet's Show in Finder) also appears on keyboard focus and is offered as an
  accessibility action.

## Menu bar popover

The popover behind the status item is a small board, on for release (owner, 2026-12-14) ahead of the board window it borrows from ([`MenuBarBoardFrame`](macos/Sources/Tiny/MenuBarBoardFrame.swift),
[`MenuBarBoard`](macos/Sources/Tiny/MenuBarBoardModel.swift); spec [2026-12-14-menubar-board](docs/specs/2026-12-14-menubar-board.md),
layout B, built 2026-12-14). It uses the board's blocks, layers, colour roles and geometry ([Board](#board-in-design-development-and-canary-builds-only)),
which hold here in the released app.

- **Layout (owner, M10).** 470 pt wide: the header (the `TinySift` wordmark at `label`, the 220 pt search field, the boxed
  Settings gear), one strip with no label holding three rows (Smart Clean 4x; CPU 1x, Memory 1x, Startup disk 2x; the agents),
  a plain `Top apps` list (20 pt icon, the name, CPU and Memory right-aligned, 28 pt rows with a 5% white hover), and the
  footer. The strip sits 10 pt in from the popover's sides, so the tiles' edges are at 20 and 450 pt, and the header, the list
  and the footer keep those edges (inferred, review). Typed text puts the search's results in the strip's and the list's place
  at the same height.
- **Tiles.** The board's tiles and figures from the same derivations. Smart Clean keeps its blue arrow and no bar (M17); it
  opens Review in the window and starts nothing, so before a scan it reads `No cleanup scan yet`. The Startup disk is 2x with a
  10 × 5 grid of 4 pt dots, one per 2% used (inferred). The AGENTS row fits four units: a limit and two sessions, or one session
  and More `+N`.
- **A reading in warning (owner, M14).** Its value takes the warning or critical tone (`Severity.lookInk`), its size unit stays
  `Board.label`, and the severity's symbol in the tone follows its label: the line triangle for a warning, the filled octagon for
  critical (App colour; owner, 2026-12-17, replacing M14's filled triangle). Only the reading's own tile is marked: a hot Mac or
  a run-out warns in the footer alone. The board's own tiles never take this tone.
- **Footer (owner, M13, M21, M22).** `Normal` with the green check (`Theme.Look.ok`): an exception to the board's rule that
  green marks only Smart Clean's total and the cleanable dot, for this footer only. A warning is the board's chip (6 pt dot and
  the words in the tone, on the tone's wash, no rim) in orange, or red when the worst warning is critical; the words are
  `PopoverStatePill`'s. `Open TinySift` is System Blue text ending on the tiles' right edge.
- **Alert toast (spec [menubar-toasts](docs/specs/2026-12-16-menubar-toasts.md); development and canary builds only).** A small
  popover under the item, dark on either menu bar, on `Board.popover` with its arrow in the same fill
  ([`MenuBarToastView`](macos/Sources/Tiny/MenuBarToastView.swift)). 12 pt padding; the reading's own icon at `.icon(.medium)` in the
  alert's tone (an agent's logo as one flat mark in the tone, never its brand colour); the alert's title at `.scaled(.body, .title)`
  in `Board.value`; one line at `.scaled(.caption)` in `Board.caption` whose figure is `Theme.number(.caption)` in the tone. The tone
  is the alert's `ActiveWarning` severity, but the full disk is always orange (T15); a scan that found space is no warning: its icon is
  `Board.label` and its figure the cleanable green. No button and no action word: the whole toast takes the click, with the hand.

## UI flexibility

- Layout, navigation placement, information hierarchy, grouping, density and component
  arrangement remain flexible within the hybrid layout and detail-on-demand rules above.
- Icon treatments are flexible too. Monochrome SF Symbols for rows and small actions and app icons from
  their bundles are the current direction, not fixed assignments. A row never carries an icon that only
  repeats its words: Clean's rows dropped their risk ring, then the REVIEW pill; REPORT ONLY and ADMIN remain. Choose by
  context and keep equivalent roles visually consistent within each surface.

Evaluate future UI changes against their task and content. Follow the project's existing
visual review gate; approval of this colour system does not pre-approve future layouts.

## Visual axes

The measurable rules every screen and every mock of a screen keeps (owner, 2026-12-05, after several visual-axis review
rounds kept finding the same faults). A mock is checked before the owner sees it and a scene render before cut-over; the
commands are under the list. Where a section above names an exception (Settings rows 6 pt apart), it stands until changed.

1. **Left edge.** A screen's title, hero label and figure, hero strip, legend and list start on one left edge. Nothing
   sits in front of the hero figure (the page icon tile is gone, 2026-12-05).
2. **Right edge.** The header's last control, the forward button, the hero strip's end and the legend's last item end on
   one right edge; inside a list, the value column, group totals and every bar end share one right edge each. Right edges
   are measured as often as left ones: they drifted in every review round.
3. **Spacing.** Padding, gaps and insets use `Theme.Space` steps, 4, 8, 12, 16, 20, 24 pt (`spacing` tokens above), and
   2 pt only for hairline insets. No factor multiplies a metric: the popover's ×0.88 (`PopoverFrameLayout.scale`) put
   its insets at 14.08 and 6.5 pt and is the fault to remove.
4. **Columns.** A list's columns are fixed before it is drawn: tick, icon, name (the only flexible one), bar, value
   (right-aligned, wide enough for the worst value), chevron. Rows of one kind share one height.
5. **Type.** `TypeScale` steps only, drawn at 0.9 (a mock draws design size × 0.9). One size per level on a surface (one
   list title size, one card title size), and a card uses at most two text styles.
6. **Numbers.** The locale's decimal mark, MB under 1 GB, one rounding rule per unit within a list, tabular figures,
   right-aligned.
7. **Radius.** `rounded` tokens only (control 8, group 12, panel 14, dialog 20). A filled element in its parent's
   padding corner takes the parent's radius minus that padding: a card inset 2 pt in a 12 pt frame is 10 pt.
8. **Colour.** As [App colour](#app-colour-since-2026-10-20): the forward button is neutral near-white, blue is the
   disk-space data colour (the hero strip, Overview's Disk bar) and nothing else, a list row's bar is grey, ticks are
   neutral, orange is a warning.

**Checks.** On an HTML mock or web page, `~/.claude/skills/kyant-visual-axis/scripts/axis-lint.mjs` measures rules 1–3,
5 and 7 in headless Chrome and exits 1 on a fault. Point `--left` and `--right` at the screen's own edge groups, for
example on a Clean page mock:

```sh
node axis-lint.mjs "file://$PWD/index.html?capture=1" --size 1560x860 --wait 'html[data-ready="1"]' --root '#stage' \
  --left '.bar b, .hero .lead, .meter, .legend' --right '.tools .pill, .hero .fwd, .meter, .legend .end' \
  --right '.row .z, .tier .sum' --space 0,1,2,4,8,12,16,20,24 \
  --type 9,10.8,11.7,12.6,13.5,15.3,17.1,19.8,25.2,30.6,37.8,46.8 --radius
```

On a scene render (PNG), `measure.py IMAGE --side left` and `--side right` in the same folder print the edge histogram
and near-misses for each side. Literals in Swift stay under [`check-spacing.py`](scripts/check-spacing.py) and the
type policy in [`test-native.sh`](scripts/test-native.sh).

## Motion

Motion is quiet and smooth, and every animation on either surface speaks the same language.
A user should never have to watch an animation to understand what happened.

### Principles

- **Motion explains a change of state.** It shows that something started, finished or moved
  (a scan completes, items go to the Trash). Nothing moves only to decorate.
- **One moving focus at a time.** At most one Lottie animation is on screen, and a Lottie never
  plays on the same element as an SF Symbol effect.
- **Loops only while work is running.** A loop stops the moment the work it represents ends.
- **No bounce, overshoot, rotation or particles.** The one exception is the Storage ring's symbol, which bounces once
  (the SF Symbols `bounce` effect) as its state appears and stays still under reduced motion and in snapshot renders
  (the owner's call on 2026-11-14). It still needs the review below. The one turning mark is the Large Files scanning
  ring (`StorageCountRing`): its scan has no total, so an arc in the stage tone
  turns once every 1.6 s while the scan runs and the centre counts the entries checked; reduced motion, a hidden window
  and snapshot renders keep the ring grey and still (the owner's call on 2026-11-15). It needs the review below too.
  In look v2 that mark is the hub's ([`LookTurningArc`](macos/Sources/Tiny/LookTurningArc.swift)), and with the scan hub's hero
  (the owner's call on 2026-11-28) all three scan rings turn, Smart Clean's and Browsers' as Large Files':
  a fifth of the ring in the page's tone, once every 1.6 s. Smart Clean's ticks stay where they are and a lit stretch runs
  over them, brightest at its head (`LookTurningTicks`). Each is one layer and one repeating rotation, never a redraw per frame.
  The turn runs only while the scan runs, the window shows, the app is active and reduced motion is off; otherwise the ring is
  neutral and still, and the title, the figures and Stop say a scan runs. A turning ring no longer shows how far a scan is:
  the figures under the title do. Smart Clean's finished scan lights every tick until its results draw. These need the review
  below too.
- **Safety pulse (landing).** The one motion outside the tokens below: in the Safety section a dot of light runs each
  lane's connector once, the first time the card scrolls into view.
  It takes 1.6 s on `ease`, crosses the whole connector, starts 70 ms after the lane above, and shows the outcome: it
  vanishes into "deleted for good", stops at the Trash and fades there, and turns back off the "never touched" shield. It never
  loops or replays; reduced motion draws the connectors without it (the owner's call on 2026-11-15).
- **The landing hero moves only when asked.** Choosing a screen in the drawn window's sidebar
  crossfades to it over `base`; nothing changes on a timer or on scroll, and reduced motion swaps
  instantly. The timed screen story (2026-10-12) went with the device on 2026-10-19.

### Tokens

Both surfaces use the same values: SwiftUI code as `Theme.Motion` constants (added with the
first SwiftUI-driven animation), Lottie files as their keyframe easing and timing, and the
landing page as CSS custom properties. A value outside this table needs a design review, not a local
override.

| Token      | Value                             | Use                                              |
| ---------- | --------------------------------- | ------------------------------------------------ |
| `ease`     | `cubic-bezier(0.22, 0.8, 0.24, 1)` | The only curve. SwiftUI: `.timingCurve(0.22, 0.8, 0.24, 1, duration:)` |
| `quick`    | 0.2 s                             | Hover, press, toggle                             |
| `base`     | 0.35 s                            | Content or state swap                            |
| `slow`     | 0.6 s                             | A panel entering, a completion moment            |
| `distance` | ≤ 16 pt                           | Largest translate                                |
| `scale`    | 0.96 – 1                          | The only scale range                             |
| `stagger`  | 60 – 80 ms, at most 4 elements    | Lists that appear together                       |

Nothing runs longer than 0.8 s except a progress loop. Live data keeps its
[two-second sampling cadence](macos/Sources/Tiny/ResourceHistory.swift), while each [chart transition](macos/Sources/Tiny/LookLineChart.swift)
uses `base` (0.35 s), leaving the chart idle between updates. It is off under reduced
motion. [App-row numbers](macos/Sources/Tiny/LookTable.swift) use a `quick` opacity
crossfade rather than a per-glyph rolling effect. The default transition is a fade
combined with a short rise of at most `distance`.

Smart Clean's [hero number](macos/Sources/Tiny/LookSmartCleanResults.swift) counts up from zero in its own
format, and its bar fills from the leading edge, within `slow`, only when the hero appears: on
entering the screen, and when a scan, a Clean or an uninstall finishes. Every other change,
such as a selection tick, crossfades the number and moves the bar within `quick`, and never
counts. Reduced motion and snapshot renders show the final values from the first frame
(`playsEntryMotion` in [`Theme.swift`](macos/Sources/Tiny/Theme.swift)), and the spoken label always
carries the final value. Choosing a screen in the sidebar replaces the old screen at once and fades
the new one in within `base` while it rises 12 pt
([`screenEntry`](macos/Sources/Tiny/ProcessesView.swift)); reduced motion keeps only the fade. The
12 pt rise and the forward button's 0.96 press sit inside the `distance` and `scale`
ranges above. The count-up and the screen switch, added on 2026-10-22, still need the review below.

A table's picked row is one block under its rows ([`LookPickFill`](macos/Sources/Tiny/LookTable.swift)). Picking another row
slides the block there within `quick`, and it stays on its row when the list reorders. It travels a whole row or more, past
`distance`: the one move that long, because it carries the pick the eye is already following (the owner's call on 2026-11-22).
Reduced motion moves it at once.

A scan hub's hero enters once, when the idle hub appears ([`LookScanHeroRing`](macos/Sources/Tiny/LookScanHero.swift)): the ring
with its ticks and mark fades in and scales from 0.96 as one element within `base`, then Browsers' icons follow in at most four
steps 70 ms apart. Nothing draws around the ring on entry, so nothing reads as progress, and after it nothing moves: the hub has
no timer and no loop at rest. Hovering Start Scan brightens the glow within `quick`. Reduced motion, a hidden window and
snapshot renders show the final frame from the first. It still needs the review below.

### Lottie

- Colours come from the app theme; stroke weight matches SF Symbols at the same size.
- A one-shot animation lasts at most 1.2 s. A loop has a cycle of at least 1.5 s and low
  contrast.
- The text next to an animation carries the meaning, so the animation is hidden from
  assistive technology.

### Reduced motion

When the system asks for reduced motion, movement becomes a crossfade of at most `base`, and
a Lottie animation stays still on its final frame. No information may depend on an animation
finishing.

### Review

An animation is accepted only after it has been watched on a recording or a running build,
including with reduced motion turned on. A passing build does not count.
