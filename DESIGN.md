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
  and final destructive confirmations. One exception: the words `Uninstall…` on an app's row are red on the gray button (spec D320).
- **Data is system Blue** (`Theme.data`): the chart line, bars, rings, and Storage's strip, whose ranks step from system Blue toward the tile
  (`StorageTone`). What moved to the Trash is data too: Moved is Blue in the
  hero bars and in the uninstall report's result rows, while Failed and Skipped keep red and orange with their symbol
  and word (`ReportOutcome.fill`). Blue never carries
  severity; outside data it appears only in info banners and notices (`Theme.info`), the chosen sidebar row, the Clean intro
  card's wash and the canvas's faint corner glow ([`Backdrop`](macos/Sources/Tiny/Theme.swift)).
  The board is one exception: its data follows the board's [colour roles](#colour-roles). The stats pages are the other: since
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
  and 95% used) are provisional, and the defaults of Settings › Alerts; RAM follows the memory pressure level macOS reports.
- **Contrast** is checked for the real foreground and background of both appearances: text 4.5:1,
  non-text marks 3:1. Status and risk always carry a word or symbol. Every bar part reaches 3:1 on its
  tile, so the part a hero bar does not name (unselected on Clean, outside the folder on Storage, the
  other apps and unselected data on Apps) is grey (`Theme.textMuted`), never a faded Blue or a light
  `heat` step, which fall under 3:1. Blue and grey side by side are told apart by the bar's 2 pt gap
  and the legend, not by colour. On a warning or critical tile, captions and hero suffixes use
  secondary text (`Theme.textSecondary`), because muted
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
  reason it is held as its tooltip (`LookRescanButton`) on Smart Clean, Large Files,
  Duplicates and Browsers; Storage draws the same face with its own verb (**Measure Again**), Applications with **Refresh**. CPU and Memory have a **Refresh** icon button (`arrow.clockwise`, ⌘R) that reads
  the process list again at once; the list's age is its tooltip, never a line on the page
  (`LookRefreshButton`). Empty states keep the forward button centred, and sheets keep it bottom-right.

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
  ([`SettingsSection`](macos/Sources/Tiny/SettingsSections.swift)). Settings is a tab of the main
  window (spec D282). The kept-path dialog covers all of Settings, its list of sections included.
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
  its page wears in the sidebar and in Settings (CPU `cpu`, Memory `memorychip`, Free disk `internaldrive`, Battery a battery filled to
  its charge in quarters, Heat a thermometer), Agent limit's is its tool's logo, and Network keeps its two stacked rates with
  no icon (`MenuBarItemImage.symbolName`). Everything is the menu bar's ink, so the image is a
  template while nothing warns; the state colour appears only for a warning or critical, taken from the app's own severity (CPU,
  memory pressure, disk, the popover's limit rule, Heat) and never a new cut-off, in `Theme.MenuBarItem`'s tones (darker on a
  light bar). A reading in warning colours its icon and value and puts a 5 pt dot, cut out of the bar by 1 pt, on its icon's
  top-right corner. The startup disk almost full puts the orange dot on the logo's corner; in `Numbers` it adds
  nothing, because the item shows only the readings the person chose (owner, 2026-12-16, M28): the disk's alert toast says it, and the
  tooltip and VoiceOver name it. A reading's own warning never widens the item. In `Numbers` the item
  keeps 12 pt from each edge to its ink, macOS's own 10 pt included, and 8 pt between two readings; it is as wide as what it
  shows, so it changes width as a value gains or loses a digit, but never
  narrows while a popover or toast hangs from it (owner, 2026-12-26, M31). The item draws numbers only, no graph (owner, 2026-11-23). Its tooltip names each
  reading, one a line ([renderer](macos/Sources/Tiny/MenuBarItemImage.swift)).
- **Liquid Glass, the second look (2026-11-19).** The `Look` setting picks Solid or Liquid Glass, which it starts in from macOS 26 on (spec D336). Colours are one set: text, data, state and `action` draw the same in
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
  panel. Darken glass with a shade over it, never its tint: the
  system's tint lightens the glass, even a dark one. A card's glass bends only what is inside the window, so the panel under it
  stays a shade: on a glass panel the card had only a flat shade to bend and read as a grey box (owner, 2026-11-20). Measured in a probe app compiled against the app's own `LookSurface`, `Palette`
  and `Theme` and captured in-process (not the shipped app window), over the owner's wallpaper, a dark desktop and a white, yellow or
  light-blue one, worst 5th percentile behind the mark: muted text (`ink3`) 6.7, 6.9 and 4.5:1 on the shell, 6.3, 7.6
  and 6.1:1 on the panel, 5.9, 6.5 and 5.4:1 on a card; `memory`, the dimmest data bar, 3.6, 3.8 and 3.2:1 on a card. With the
  panel's shade as a tint and no card shade, a card's muted text was 3.4:1 and `memory` 2.1:1 over the wallpaper.
- **The board on Liquid Glass (owner, 2026-12-27, spec D336, D296; on for release 2026-12-29).** Automatic from macOS 26 on until the person
  picks Solid. The board's surfaces are `lookSurface(.board(…))`, solid in the other look:

  | Role | Solid | Liquid Glass |
  | --- | --- | --- |
  | `window` | `Board.window` | a standard material behind the window under `Glass.boardWindow` (80%), never Liquid Glass: it is the app's background |
  | `strip` | `Board.strip` with its shadow | `Glass.boardStrip` (black 26%), no shadow |
  | tile | `Board.tile` | the same solid tile: it is content |
  | top bar's tabs, `…`, Reset Board | their quiet fill | the system's glass (`lookGlassControls`) |
  | `sheet`, `popover` | 96% fill, rim, shadow | the system's glass under `Glass.boardFloating` (72%); a sheet floats 8 pt above the foot, round on every corner |
  | `inset`, a sheet's own buttons | their fill | a shade or the same fill: no glass on glass |

  In both looks, the board has one blue, `Theme.Look.action`; System Blue is left to a link's words
  (`Board.actionInk`), and `label` and `caption` are neutral grays.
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
- **The app draws no focus ring.** Keyboard focus tints the control with the hover fill, and a click leaves no tint, also
  when a popover the click opened closes and gives the focus back ([`ClickFocus`](macos/Sources/Tiny/ClickFocus.swift)). A control
  takes focus through [`statsActivatable`](macos/Sources/Tiny/StatsControls.swift), which owns the tint; a face too light or
  dark for it passes `focusTint`. A board tile and the top bar's warning chip pass a clear `focusTint` and lighten their 1 pt rim
  to `Board.focusRim` (50% white, 4.7:1 on the tile) instead: the tint over a whole tile put its caption at 2.9:1 (owner,
  2026-12-21). The system still draws its own ring on system controls for anyone with Keyboard navigation on.
  A text field ([`LookField`](macos/Sources/Tiny/LookField.swift)) is the one exception: its edge lightens to a soft ring while it
  holds focus, since it keeps focus while the user types and a tint over its fill hid the prompt. The popover's search draws no
  edge at all, only its `field` fill, like a picked chip: it holds focus whenever the popover is open, so a ring there
  never went away and made the field the brightest thing in the popover (the maintainer's call, 2026-11-29). Doc only: no check
  sees focus.
- **Anything that answers a click shows the hand**, and a disabled control keeps the arrow: buttons, `⋯` menus, tappable rows,
  checkboxes, switches and segmented pickers. The shared button styles and `statsActivatable` own it, and
  [`HandCursor.swift`](macos/Sources/Tiny/HandCursor.swift) wraps the system styles (`test-native.sh` rejects a bare one);
  on macOS 14 the arrow stays. On the site, `buttonVariants` owns `cursor-pointer` and a custom control sets its own.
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
- **Settings, the sidebar's foot and the popover (2026-11-23).** The sidebar's foot has a Settings button (`gearshape`, ⌘,) after the
  logo's rail items (`SidebarRail`); the popover has an icon-only one in its header and no Quit
  (FU65; [Menu bar popover](#menu-bar-popover)). Settings › Alerts' level is a `−` field `+` control at the full control height
  ([`SettingsLevelStepper`](macos/Sources/Tiny/SettingsLevelStepper.swift)): the field takes a typed number, its focus tint sits over the
  fill and takes no click, Return or leaving it commits once, and VoiceOver can step it. A recorded global shortcut has a clear button
  beside its value. Kept paths draws the app's own buttons (`PillButtonStyle`, `LookButton`), not system-styled ones. Settings › Permissions
  offers `Quit & Reopen TinySift` under Full Disk Access ([`AppRelaunch`](macos/Sources/Tiny/AppRelaunch.swift)): it is disabled with the
  reason while work runs, a click that finds it blocked says why in the row, the new copy starts before this one quits, and work that
  begins meanwhile keeps this copy open with a note that a second copy is open.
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
  | `figure` | 28 | 25.2 | New look only: a page's title, a reading card's figure; on the board, the Smart Clean sheet's found figure (spec D254, D298) and the Result sheet's lead | `Overview`; `36%` |
  | `total` | 34 | 30.6 | A card's, panel's or hero's lead figure | Overview's CPU and RAM totals |
  | `hero` | 42 | 37.8 | Smart Clean's new page only: its hero titles and the results band's figure; on a board sheet only the Everything sheet's total (spec D286, D298), what a clean freed and a tool's first scan (spec D297, D335) | `Scan this Mac`; `3.68 GB` |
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
  category's own tone (rule below), at the row-mark size above (`LookCategoryTile`). The Startup disk sheet's items take one gray instead (spec D331). The sites: Storage's groups,
  Overview's Cleanup rows (Smart Clean's categories, [`SmartCleanGroupSymbol.tiles`](macos/Sources/Tiny/SmartCleanGroupSymbol.swift)),
  Smart Clean's category list, where the tile replaces the segment's dot and the row's bar keeps the segment's tone, and Done's
  `Left to clean` card, which had no mark before (`LookSmartCleanRow`), and
  every mark of the startup disk or a volume (Overview's Storage card, Storage's header, summary and
  volume rows; a volume with no mount path of its own takes the `internaldrive.fill` tile, never the startup disk's icon), and
  the heads of the Browsers profile's part cards, Space, Offline site data, Privacy and Extensions, in the profile's
  panel (`LookBrowserPart`, `LookBrowserExtensions`).
  A macOS item with its own icon shows that icon, read on the user's Mac (`NSWorkspace.icon(forFile:)`,
  `LookCategoryMark`): iCloud Drive, Mail Attachments (Mail's icon), the disk
  (the icon of `/`); never an Apple image file shipped in the app, and a tile when the icon cannot be read. The sidebar's
  rows wear a deeper tile of their own (next rule). Not tiles: buttons (two exceptions, the Projects page's Clean button and the Duplicates page's Move to Trash button, rule below), toolbar and navigation icons, Large Files' kind chips (controls), a process with no icon
  (its plain filled gear stays, so a macOS service never reads as System Settings' own icon), third-party apps (their
  logo), and state icons (their colour, no tile). Why: the owner wants TinySift's macOS categories to read like the system's
  own, and the tile is one of the permanent boxes the rulebook's "icons stand alone" allows here. Doc only: nothing checks it.
  - **Each category tile has its own tone (owner, 2026-12-05).** A category keeps one fixed tone on every page it appears on,
    with the sidebar tile's light top-to-bottom shade, and no two categories in one list share a tone. Tones came from the
    old sidebar's band and may repeat a page's tone; they stay clear of the state colours. Storage's set, as approved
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

## Board

The main window is a **board of live tiles** on dark strips, with no sidebar, in every build since the cut-over
(owner, 2026-12-17), which removed the sidebar window, its pages and their rules. Built (step 1, 2026-12-13): the tokens below, the blocks
`BoardTile`, `BoardStrip` and `BoardRingGlyph` ([`BoardTile.swift`](macos/Sources/Tiny/BoardTile.swift)), the geometry in
[`BoardLayout`](macos/Sources/Tiny/BoardLayout.swift), and a board window with the top bar and live CPU and Memory tiles
([`BoardView.swift`](macos/Sources/Tiny/BoardView.swift)); scenes `board`, `board-worst` and `blocks-board-tiles`. Step 2 (2026-12-13) adds every strip with real data and the disk chip
(`BoardStrips.swift`). Step 3 (2026-12-14) adds CPU's and Memory's popovers ([`BoardPopover.swift`](macos/Sources/Tiny/BoardPopover.swift)). The Startup disk sheet (2026-12-14, D31) is the first sheet ([`BoardDiskSheet.swift`](macos/Sources/Tiny/BoardDiskSheet.swift)). Step 4 (2026-12-14) adds the Smart Clean Review sheet and its Empty Trash dialog ([`BoardReviewSheet.swift`](macos/Sources/Tiny/BoardReviewSheet.swift)). Decisions, data sources, states and build order are in the
[widget board spec](docs/specs/2026-12-13-widget-board.md); this section holds only the visual rules. Lines without
"inferred" are the owner's decisions of 2026-12-13, made on Stitch renders (project "Sift macOS Design System").

- **Source of truth (owner, 2026-12-13).** This file and the spec are authoritative. The scratch design file Stitch reads
  is only its input: changes flow one way, from the repository to it, before a Stitch session.
- **How this file changes (owner, 2026-12-13).** The shared rules (`TypeScale`, no focus ring, `.mayCutOff()`, radii, contrast)
  apply to the board too, except where this section names an exception. The sidebar, page and old Overview rules went with the
  cut-over (2026-12-17).

**Scope of the exceptions.** The board decides three things differently from [App colour](#app-colour-since-2026-10-20)
and [Cards](#layout-spacing-radius-and-type): its action colour is system Blue (the forward button stays neutral
elsewhere), its cleanable colour is green (Cards rule 5 makes blue "ready to clean"), and its geometry steps by 10 pt
(Visual axes rule 3 lists `Theme.Space` steps). These hold on the board, its popovers and its sheets, and on the menu bar popover
(released 2026-12-14), only. Whether
they become app-wide at cut-over is an open question in the spec.

### Direction

- Three tabs of tiles beside Settings, `Clean | Apps | Monitor | Settings` in the top bar (owner, 2026-12-28, spec D310 to D312; scenes `board`,
  `board-apps`, `board-monitor`). A new tile goes to the tab of its purpose: frees space, Clean; an app's life, Apps; a live reading, Monitor. The window is one
  size on every tab. A 6 pt orange dot on a tab's name says something there runs low.
- Each tab is one strip with no label, a grid of four columns whose tiles are large (2 by 2), medium (2 by 1) or small (owner, 2026-12-29, spec D350). What a
  tab leads with is large: Smart Clean and the Disk, Applications, CPU and the first limit. The size belongs to the feature, never to its number. A large
  tile shows more of its subject, never a small tile scaled up. It reads in clear groups: its name, the figure's row (Smart Clean's round button at its
  end), one quiet caption, space, then its block along the foot.
- A tile keeps its proportions and is drawn a quarter larger on the board, text and marks included (`BoardTileSize`): never stretch a tile to fill a window. A
  figure carries its unit or what it counts beside the number (`60 apps`), and the line under it only adds to it, or is absent.
- One scale on every tab (owner, 2027-01-01, spec D373): cells are 139.5 pt wide (`BoardLayout.Tabs.unit`), so the strip and the search field are as wide as a
  sheet and a change of tab moves no edge. Only the number is bright: its unit and the one line under it are gray, that line at `micro`, never larger because it
  has room. Blue tiles keep white words, and a large tile with no figure says its state in larger, brighter ones.
- Monitor in grains (owner, 2026-12-30, spec D362 and D363; scenes `board-monitor` and `board-ports`): marks and
  names are neutral and colour stays in the chart. Grains ([`GrainChart.swift`](macos/Sources/Tiny/GrainChart.swift)) draw a line over time and nothing
  else: progress is a thin solid bar, a count is a row of dots. They stand still. A low figure stays white beside its triangle, a limit's too,
  and a small tile's trailing inset is 10 pt, as every tab's. A figure has at most a few words beside it (`GrainTileFace`, `Aside`)
  and no line under it, unless that line is news (the battery's time left, a hot Mac); the rest shows under the pointer. A popover is one solid surface under hairlines, with no card inside it.
- The board leads with what needs you: the Disk's figure is the only one at `hero` (at `figure` over its coloured bar, D323), and only the figure of an agent limit
  that runs out, a low battery or a hot Mac turns orange (spec D259, D312, D366): the Disk's stays white beside its orange triangle, so Smart Clean's blue is the board's one large colour.
- No sidebar. The top bar, 52 pt with the window's three buttons on its middle too (`MainWindowButtons`, spec D262), holds the logo (`LogoMark`, 18 pt, in the app icon's blue, spec D263) and the **TinySift** wordmark (not "Sift"; a rename is a separate decision), a warning chip for
  machine alerts (no `Board · Agents` control since Agents became a sheet, spec D142), the tabs in the middle (spec D310), and a circular "…" button
  whose menu holds Edit Board, Search (⌘K) and Show Welcome.
- News is quiet (owner, 2027-01-01, spec D369; scenes `board-whats-new`, `board-whats-new-panel`): after an update, a gray 30 pt capsule with a gift stands 12 pt
  after the wordmark (`WhatsNewLabel`), never blue or orange, which are for what can be cleaned and what needs a look. It opens a popover of at most three rows, a 32 pt
  gray icon tile, a title and one caption line each, and is gone once that is closed. No toast, dialog or dot announces a feature.
- A search row is two lines: its name, and its detail under it in `caption`, which for a page is one line on what it is for (owner, 2026-12-26, spec D284).
- The search field (spec D340) is the board's one control over the tiles: a 54 pt pill as wide as a strip. Open, it
  stands still with a 2 pt rim of `data` and is typed in; its results hang 8 pt under it, as wide as it and 582 pt tall, down to the foot of the
  board's rows: the list on the left, the chosen result's facts and actions on the right. Nothing around them is dimmed (owner, 2026-12-29), so the results
  stand on a solid face, on Liquid Glass too, with a rim and the strip's shadow: no tile shows through their words (spec D368).
  A result's name is `lead` at `value` weight and its line `caption` in the muted grey, on the chosen row too, so the name always leads (owner, 2026-12-29).
  Only apps' and tools' own logos have colour there; every other mark is a glyph on a flat grey tile. ↵'s action is the panel's one filled button
  (scenes `search-panel`, `search-panel-app`, `search-panel-uninstall`, `search-panel-none`).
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
| Tile | `#2A2A2C` | `Board.tile` | At rest its fill is its only edge (spec D366). A 1 pt rim shows under the pointer (`Board.tileRimHover`) and with Increase Contrast (`Board.tileRim`). No drop shadow. |
| Sheet, popover | `#161618` at 96% with blur, board dimmed behind a sheet | `Board.sheet`, `Board.sheetFill` (96%), `Board.sheetRim` (10% white), `Board.sheetScrim` (black at `dimmed`); rows and the summary card `Board.row` (5% white), hovered `Board.rowHover` (8%), round buttons `Board.button` (10%, 16% hovered) | A popover does not dim the board. Drawn first by the Startup disk sheet (`BoardSheetFrame`, 2026-12-14). |
| Agents sheet's SESSIONS panel | `#161618`, 1 pt rim at 10% white, 22 radius, no shadow | `Board.sheet`, `Board.sheetRim` | An exception to this order (owner, spec D132, D135): the SESSIONS panel is darker than the window and its rim draws its edge; only this panel. |
| Text | `#FFFFFF` value, `#959595` caption, `#5B5B5B` fine print | `Board.value` = `ink`, `Board.label` = `#D9D9DB`, a tile's label `Board.tileLabel` = `ink` (13.3:1; owner, D69), `Board.caption` = `#AEAEB0`, both neutral grays (spec D296); the caption is a step lighter than Stitch's, and Increase Contrast raises it; fine print open (see spec) | `#5B5B5B` on `#2A2A2C` is under 4.5:1. |

New values go into `Palette.swift` as tokens, never as literals in a view; [`check-token-values.py`](scripts/check-token-values.py)
holds its ceilings.

### Colour roles

| Role | Stitch value | Use | Never |
| --- | --- | --- | --- |
| Action blue (`Board.action`, the app's `#0B6FE4`); a link's words System Blue (`Board.actionInk`) (spec D296) | `#007AFF`, for both | Buttons, the selected tile's 2 pt ring, links. Smart Clean's whole tile while there is something ticked to clean, in `Board.readyFill` (the app's `#0B6FE4`), its words, bar and arrow's circle white at 4.76:1 (spec D271). Behind `foundFill`, 10% to 50% of `Board.readyFill` over a tool's tile, by the size its scan found (spec D292) | The picked step of a segmented control or a chip, which is gray everywhere (`Theme.Look.pickStep`, spec D365); any other tile's fill; a tool's figure; data; text on a row or sheet, which reads under 4.5:1 (a row's `Show N more` draws white with a chevron; owner 2026-12-16, spec D85) |
| Green (`NSColor.systemGreen`) | `#30D158` | Only the Smart Clean total, its bar (one full green, segments split by 2 pt gaps, the largest group first; owner 2026-12-14, spec D56) and the Result sheet's freed figure when it leads (spec D72, D76), and on Smart Clean's tile after a Clean (spec D272); on the blue tile the total and its bar are white. The tile's bar is one solid part for what is ticked, the rest at `Board.fadedPart` (40%) for the rest (spec D301). On its sheet, the found figure and the bar's ticked part, with the dot that names it (spec D367). On the Startup disk sheet's What Changed, what shrank: its bar and change (spec D345). As `Board.running`, a 6 pt dot for what runs now, an app or a login item, and the bar's part for it (spec D364): never words or a figure | Any other size (rejected: too much green lost its meaning) |
| Cyan | `#3CD3FE` | CPU: the tile's ring glyph, the popover's usage line, and the Processes sheet's lane; its breakdown takes two lighter solid tints (`#94E7FE`, `#CEF4FE`, `Board.cpuParts`) for agents and macOS, each over 3:1 on the sheet, with the bar's 2 pt gaps (`partsGap`) and the legend's words telling them apart (spec D224); Idle keeps the track's fill and an outlined legend swatch | Faded opacities for the parts (`StatsCategory.shade`) |
| Purple | `#AF52DE` | Memory: the ring glyph and the popover's "Where it went", with two lighter tints (`#CB8FEA`, `#E3C2F3`) for compressed and macOS so every part reaches 3:1 (inferred, step 3) | Faded opacities for the parts |
| Orange (`NSColor.systemOrange`) | `#FF9230` | The top bar's warning chip (orange words and dot on the app's `warningWash`, no rim), shown exactly while the `diskFull` alert would fire (D45); the figure of a limit at 10% left or less (spec D259), of a low battery and of a hot Mac (spec D312); the small filled triangle after such a tile's label, and after the Disk's from its warning level (85% used by default), whose figure stays white (spec D366); a tile's "Scan failed" triangle; the held-app triangle of a board sheet whose app must quit (the Browsers sheet's `<browser> is open` line; spec D204) and a group's "in use by" line; on the Agents sheet a limit at 10% or less and a repo's "N above one core" warning under its name (with a small filled triangle), and a limit bar's run-out tick with a 1 pt gap each side (spec D137); in a Processes level, a 5-minute memory growth at the critical line and a low `Spends` line (never red: nothing there is irreversible); on the Login Items sheet, an item's `App is gone` (where its switch works) and `Not signed by Apple` with the line triangle (owner, spec D245) | Errors in the top-bar chip |
| Red | `#FF383C`; the button takes `Theme.destructiveFill` (D40) | Irreversible actions only (Empty Trash's button, "Can't undo"), and the words `Uninstall…` on an app's row, in `Board.danger` on the gray button (spec D320) | |

The Stitch hexes are macOS 26's dark system values; the build takes the system colours so they follow Increase
Contrast. Tokens: `Board.action` (the app's action blue, a fixed colour), `Board.actionInk` (System Blue), `Board.cleanable` (System Green), `Board.warning` (System Orange), and
`Board.cpu` and `Board.memory` with Stitch's cyan and purple, over `Board.tileTrack` (`#767678`, 3.2:1 on the tile). Cyan and purple against the app's own `Theme.Look.memory` (`#9B63FA`) and `parts` cyan are an open question.

The [Contrast](#app-colour-since-2026-10-20) rule holds on the board (measured on the renders, 2026-12-13):

- A blue button's white label reads 4.76:1 (spec D296, which ends D40's exception for System Blue at 4.0:1). The red destructive button does not take `#FF383C` (3.6:1 with white): it takes `Theme.destructiveFill`. "Can't undo" in red text on a row is 4.45:1: it takes the critical tone's text colour.
- Captions `#959595` pass (4.8:1 on a tile, 6.0:1 on a sheet); `#5B5B5B` does not (2.1:1) and is for disabled text only.
- A kept figure (D35, D38) is text, not disabled: it dims to `Board.dimmedFigure` (0.52, 4.7:1 on the tile), not a disabled
  control's `Board.dimmed` (0.45, 3.9:1) (owner, 2026-12-21).
- Every bar part and mark reaches 3:1, but the white symbol at the top of the Startup disk sheet's gray tile (2.8:1, D331): on a tile the startup disk's free dots, a bar's track and the ring's track take
  `Board.tileTrack` (`#767678`, 3.2:1; the 14% and 10% whites read 1.6:1 and 1.4:1, owner, 2026-12-21; Stitch's `#2A2A2A` is
  invisible on the tile), an unticked checkbox's edge is at least 45% white, and Smart Clean's bar and Memory's parts are told apart by
  gaps and words, never by faded opacity alone. The Startup disk sheet's group shades run white to `#6B6B6B` (`Board.diskShades`,
  3.4:1 on the sheet; inferred, agent, 2026-12-14), not the render's `#5B5B5B` (2.7:1); `Not measured` is hatched. The first level's
  groups take a colour each instead (`Board.diskApplications` to `Board.diskSystemData`, D323), all at 3:1 on a tile and on the sheet, and
  the Disk tile's bar leaves its free part at the sheet's 14% white, which the figure over it says in words.
- Sizes follow Visual axes rule 6: MB under 1 GB, one rounding rule per unit in a list (`ResourceFormat.fileBytes`). A partly selected
  figure says a shared unit once: `4.3 of 12.7 GB`, `640 MB of 3.2 GB` (`CleanFigure.part`; owner, 2026-12-24).
- A sheet with nothing to list (never scanned, scanning, failed, empty) keeps its height and stands its message in the middle of the
  room under its header or summary (`BoardSheetCentred`; owner, 2026-12-24).

### Tiles

- Every tile is 100 pt tall, but the board's large ones, two cells and their gap (210 pt; spec D350). Elsewhere more content makes a tile wider, never taller: 1x 100, 2x 210, 3x 320, 4x 430 pt (the
  widths include the 10 pt gaps they span).
- Tiles keep their width class and never stretch, but on the board's grid, where the last tile before a hole takes it, a small one up to two cells unless no large tile is left to give up its row. A strip hugs its tiles and is centred in the window.
- Anatomy: a context row (a 14 pt glyph or the real app icon, then the label), then **one value and one caption** as a
  tight group, plus at most one graphic. Values sit on one baseline across a strip. A label stays on one line: widen
  the tile instead of wrapping. The label is `caption` at the title weight (semibold) in `ink`, so the name that tells tiles
  apart reads before its caption (owner, D69; `BoardLayout.labelWeight`).
- Every tile has the same inset, whatever its size, so names, figures and captions start on one line down the board (spec D366). Off the tabs, on the
  narrower cells, a 1x tile's words may run on to 6 pt from its trailing edge, where nothing else stands.
- A figure from a scan before this launch is gray, its caption the scan's age alone (`2 days ago`) after a clock, and Smart Clean's round button scans
  again; a sheet's gray list stands under a banner with the age and Scan Again (owner, 2026-12-29, spec D353).
- A figure not read yet is a gray shape in its place and at its size, never `Collecting…` (owner, 2026-12-30, spec D356): `LoadingFigure` for a value and its caption, a large tile's icons or chart line along its foot, `LoadingRow`
  for a list. The shapes (`Board.loading`, 17% white) breathe for half a minute, then stand still, as they do under Reduce Motion; VoiceOver keeps the words. One
  figure of a row being measured is a mini spinner. A state that will not change by itself (`Unavailable`, a Claude Code limit before its next reply) and a scan that says how far
  it is keep their words.
- A tool's tile with no figure is a door, not a reading (spec D251): it keeps every tile's places, its name at the top and, on the caption's line, where it
  stands (`Not scanned yet`, `Scanned 9 days ago` for a scan kept past 7 days, `Scan stopped`, or `Needs access` for Browsers, D332, and Leftovers), with the room between them
  empty (spec D366, in place of a large centred glyph). It has no `Scan` pill and no value; its click opens the tool's sheet, which holds Scan (D94). A scan, a
  failure and a figure keep the reading above. VoiceOver says the label and the words (`Large Files, Not scanned yet`).
- The strips scroll vertically only when the window is shorter than them; the top bar stays (owner 2026-12-14, D52). The scroll fades in
  over its top 20 pt, so the top strip's shadow and a scrolled strip soften under the bar, never a hard line (D230).
- Icons: a monochrome white SF Symbol from `SmartCleanGroupSymbol` for a group; the real app icon only where the tile
  is one app (Xcode, Docker, and agents through `ToolLogo`). Every icon sits in the same 14 pt box; a ring and an agent's logo draw
  12 pt across in it, a `small` symbol's optical size, and an app's icon fills it (D228). Icons beside a figure are the things it counts, never
  decoration: the large Applications tile's eight largest apps (spec D350), and up to three 28 pt icons at the end of a 2x tile's figure line, the apps
  with an update (`+15` after them), the browsers with something to clean, the kinds of the largest files (`BoardTileMarks`, spec D366). A tile that says
  less shows none, and a figure that needs the room drops them.
  Smart Clean's is its broom (`BroomGlyph`), on the board, the menu bar's board and its toasts, never the `paintbrush.pointed`
  that stood in for it.
- An item on the Startup disk sheet, but a file (spec D333), leads with a 20 pt tile (`BoardLayout.sheetRowMark`): one filled white symbol
  per kind (`BoardDiskSheet.Mark`) on one light gray, nearly flat, as macOS 27's Storage draws its groups (`Board.itemTile`; owner, 2026-12-28,
  spec D331, in place of the one icon-tile style on this sheet), or the installed app's own icon with its artwork at that size. App data no installed app claims takes a dashed question mark,
  never an empty square, which reads as a tick box (owner, 2026-12-27, spec D293).
- A tools tile whose finished scan found nothing says Smart Clean's words, `Nothing to clean`, never `0 KB`: on the caption's line
  with the scan's age, its value slot empty, as `Unavailable` sits there, since the words are wider than a 1x tile's value
  (owner, 2026-12-17; `BoardTileContent.State.nothing`), after a relaunch too: a scan that found nothing is kept at zero (D251). A floor
  of nothing (`0 KB+`, part unreadable) keeps its figure.
- A size's mark on a tile (owner, 2026-12-21, spec D250): a 2x or wider tile writes the app's words before the figure
  (`up to 13.6 MB found`); a 1x tile has 84 pt, so a ceiling says `max` after its unit (`2.1 MB max`) and an estimate takes `~`
  before it (`~2.1 GB`), and the caption keeps its own words whole. The
  words around a figure draw at its unit's step, so only the number is large. A 1x ceiling too wide even at the smallest step
  draws UR-S2's whole GB, rounded up so it stays a ceiling (`988 GB max`, `BoardFigure.compact`). VoiceOver says the app's words
  (`up to 2.1 MB`). Smart Clean's value ends in `found`, as Disk's ends in `free`, and its caption is the scan's age.
- One word per action on every board surface (owner, 2026-12-17): `Scan Again`, `Allow Full Disk Access` (wherever the
  guide opens), `Show in Finder`, `Copy Command`, `Copy Path`; a button's words are in title case. `Check Again` (a permission)
  and `Measure Again` (the disk) are other actions. An icon-only button has its name as its tooltip. `Show in Finder` as a
  button is always Finder's own icon, its words the tooltip, with no circle until the pointer is on it: 20 pt in a row, 28 pt in a footer
  ([`BoardFinderButton`](macos/Sources/Tiny/BoardFinderButton.swift), spec D334; `Show in Trash` too). A file's row puts Quick Look's eye before it, also with no circle at rest
  (`BoardFilePeek`). Only menus and Search spell the words out, over D225's `Reveal in Finder`; a sheet's first scan is `Scan`, never `Start Scan`;
  a button that asks before acting ends in `…`, `Empty Trash…` included; a tooltip and a held reason say `select`, never `tick`
  (owner, 2026-12-19).
- A held control says why in words on the sheet (spec D152): a tool sheet's footer puts the hold before `Nothing selected`, since
  the header's Scan Again waits on it too, and a sheet with no list says it under its Scan. The words are `Wait for <it> to
  finish.` (`Wait for Clean to finish.`), or `Wait for the current task to finish.` when the app cannot name it (owner, 2026-12-19).
  A job elsewhere ([spec](docs/specs/2026-12-24-waiting-states.md); scenes `board-waiting*`) is shown, not only named. A sheet with no list gives its body to the job: a title
  (`Apps are updating`), one reason, a 320 pt card with the step, the count and the white bar where the code knows a total, then gray
  `Show Updates` and blue `Scan When Done`; once pressed the title is `Your scan is next`, over the same card, with `Cancel Scan`. A sheet
  with a list keeps it, and its footer reads `Updating Slack · 3 of 11` after a small spinner, with the way to the job, or a scan's
  `Stop Scan`, beside the held blue button. `Scan Again` queues too. Tiles: Applications shows `3 of 11` over `Updating Slack…` and the
  bar while Homebrew runs, and a queued scan's tile says `Scan is next` over `after app updates` (`scan is next` alone on a 1x tile).
- CPU and Memory: a big number ("36%") with its caption ("4.3 of 12 cores"); the glyph is a 12 pt ring in the 14 pt box (D228) showing the same
  level (round caps, `Board.tileTrack` track). No ring with a value inside it, no ring in the corner.
- No duplicate labels on the board. A tile shows only a figure the code produces, in the code's unit; a scan's figure
  says how old it is; no figure yet is a state (a door, D251), never an invented number.
- A hovered tile gets a rim and shows a pointer (a running Smart Clean tile included: its round Stop stops, the rest opens the sheet, D280, D315); a selected tile, one whose popover or sheet is open, shows the 2 pt blue ring; arrow keys move
  between tiles and Esc clears the selection. The ring marks selection, a state, not keyboard focus, which draws the tile's
  1 pt rim (`Board.focusRim`) and never its face, so the app's no-focus-ring rule holds (owner 2026-12-14, spec D59; rim, owner
  2026-12-21).
- Once this session's scan found something, Smart Clean's caption reads `2.8 GB ready to clean · 2 days ago`, what is ticked now (spec D301), or `Review and clean · 2 days ago`
  with nothing ticked, beside its round arrow (the words
  alone when the age does not fit), and VoiceOver says it. A scan kept from before a relaunch, which its Review cannot clean, says its
  age alone, as do Nothing to clean and every state before results (spec D260, which moves D252's words from the arrow into the caption
  because the tile has no room beside the arrow; release 0.17 B13). Large, it says the figure under it once: `4.3 GB ready to clean` or `Review and clean`,
  with no `found` before it unless the figure is a floor or an estimate (spec D366).
- `Clean | Apps | Monitor | Settings` stands in the middle of the top bar: the compact segmented control
  (30 pt), both steps one width. Settings' sections are a list of 34 pt rows beside the page, the picked one filled and semibold; the list
  and the cards stand on the board's 810 pt (owner, 2026-12-26, spec D282; scene `settings-general`).
- Smart Clean's tile is the board's one fully blue tile while this session's scan has
  something ticked, a scheduled scan's held ticks included: blue, its words and bar white, its arrow blue on a white circle, its selected
  ring and focused rim (`Board.readyFocusRim`) white. With nothing ticked, or for a scan kept from before a relaunch, it stays gray
  (owner, 2026-12-26, spec D271; scene `board-ready`).
- A tool's tile whose scan found something takes a share of that blue, deeper the more it found and never past half, so
  Smart Clean's is the deepest whenever it is blue; while it is gray the tools keep theirs. The tile's caption, selected ring and focused
  rim are white (8:1 at the deepest). Nothing found, a dimmed figure or no scan: gray (owner, 2026-12-27, spec D292; scene `board-ready`).
- After a Clean the tile leads with what was deleted for good (`13.7 GB freed`, green) over what is left
  (`587 MB left to review`, or `Nothing left to clean`), with a gray arrow and no bar, until the next scan. What only moved to the Trash
  is never `freed`: beside something freed the caption says `2.3 GB in the Trash`, alone the tile says `2.3 GB moved` over
  `to the Trash`, in white (spec D272, D276; scene `board-freed`).
- Smart Clean scans in its sheet, and its tile shows the same scan: while it scans its round arrow becomes a gray Stop (15% white), the only part of
  the tile that stops it (owner 2026-12-24, spec D265); the rest of the tile opens the sheet, which lists the scan's groups
  (owner 2026-12-26, spec D280), and does the same while a Clean runs (spec D315);
  the caption names the place and the count (`Scanning · Xcode · 21 of 54 places`, on the board's tile `Xcode · 21 of 54` where that does not fit, and
  `Scanning · 21 of 54 places` for a place too long for that), and a 4 pt white bar fills in, ending before the Stop. Every bar on a tile's foot (a scan's, a clean's, the green result, a limit) stands on the 10 pt bottom inset,
  4 pt under the caption, its foot level with the arrow's or the Stop's and its round ends clear of the tile's corners; every strip of the
  board, and a menu bar row that can show one, keeps that 8 pt lane under every value, so a row shares one baseline and never moves when a
  bar comes or goes (owner 2026-12-20, spec D231, D295).
  A running clean looks the same (owner 2026-12-16, spec D78): the value is what the run has processed so far, in white, the
  caption the page's `Cleaning… N of M · P%` (`SmartCleanRefreshRun.caption`), the bar the run's meter, and the round button alone is Stop,
  held while macOS's password dialog waits (built; scene `board-cleaning`).
- A tool's tile shows its scan as Smart Clean's does, in its caption only (spec D153): `Scanning · 41,203 checked` under the
  dimmed last figure, the words alone for a scan that reports no count; no bar, since the code knows no total, and no Stop,
  which the tool's sheet holds. A 1x tile falls back to the count alone (`41,203 checked`; from 100,000 on `1.3M checked`,
  inferred, agent, so millions still fit 84 pt). A stopped scan is no failure: the tile reads as before a scan (built;
  scene `board-scan-failed`); a stopped rescan drops its earlier total, as the sidebar blanks the row (built, inferred),
  except where the earlier list comes back, which keeps its total with its own date (D280, D291).
- A tool that cleans, moves or puts back reads the same way (spec D290): its dimmed last figure over
  `Cleaning · 3 of 12`, with the 4 pt white bar the full width of the tile where the total is known, and the words alone where it is not.
  The Disk tile does so while it measures, its live figure undimmed (over its coloured bar, D323, the words alone). The click opens the sheet, which holds Stop (scene `board-running`).
- A failed or `Unavailable` tile opens a reason popover under it, never a toast (spec D150, D151): Smart Clean, the tools,
  Applications, Login Items and an unreadable limit. Smart Clean's arrow stays and opens it; VoiceOver names the click
  `Show why`.
- A tile is one button for VoiceOver, named by its label, value and caption ("Disk, 69.5 GB free of 494.4 GB");
  its graphic is named by what it shows, not by its form.

### Geometry and type (mapping to the app's tokens)

| Stitch value | App mapping | Status |
| --- | --- | --- |
| Tile radius 12, strip and sheet radius 22, row radius 10 (spec D264) | `Board.tileRadius`, `Board.stripRadius`, `Board.rowRadius`; 22 = 12 + the strip's 10 padding (Visual axes rule 7) | Owner, 2026-12-24; built |
| Strip padding and tile gap 10, unit 5 | `BoardLayout.stripPadding`, `gap`, `Width.points`; a board geometry exception to Visual axes rule 3: the approved tile widths (210 = 2 × 100 + 10 on a strip, 289 = 2 × 139.5 + 10 on a tab) depend on it | Inferred; built |
| Top bar 52 | `BoardLayout.topBar` | Inferred; built |
| Window size | One size on every tab (`BoardLayout.Tabs`): a sheet's 760 pt and its inset on both sides, by the grid's four rows, the search field and the same clear room above and below; computed by `BoardLayout.defaultWindow`, the width also the least one | Owner, D49; D310 |
| A size's unit | `12.1 GB`: the number at `figure`, the unit at the figure's unit step (`caption`), so a 1x tile holds it; the words around a size (`up to`, `found`, `max`, `~`) take the unit's step too | Agent, step 2; words owner, D250 |
| A value too wide for its tile | Steps down to `title`, then `subfigure` (`987.6 GB` in a 1x tile), never past the tile's inset and never cut; every size the app writes fits a 1x tile at `subfigure` (`BoardStripsTests`) | Agent, 2026-12-14 |
| Tile inside (no Stitch value) | One inset of 10 pt (12.5 as drawn on the board) on every side (`tileInset`, spec D366), a 1x tile's words ending 6 pt from its trailing edge (`wordsInset`) off the tabs, whose cells are wider (D373); the context row's glyph box 14 pt; then one value and one caption line (`micro`), so `4.3 of 12 cores` fits a 1x tile; only a missing tool's words (`Docker isn’t on this Mac`) take a second line, in a tile with no value | Agent, step 1 |
| Disk sizes | One rounding rule per unit (Visual axes rule 6): whole MB under 1 GB, one decimal in GB and TB, for the free figure and the whole alike (`69.5 GB free`, `of 494.4 GB`; `ResourceFormat.diskSize`, which the disk toast writes too); memory's `14.8 GB` over `62% of 24 GB` is `LookMemoryModel.reading` | Agent, step 1; memory: owner, 2026-12-22 (D253) |
| Inter, px sizes | SF Pro for words, SF Pro Rounded for numbers (`Theme.number`), `TypeScale` steps drawn at 90%; no Inter | Owner, D41 |
| Tile caption (fine print) 10, label 11, caption 12, row title 13 | Read as drawn sizes: 10 → `micro` (tile caption; drawn at the 10 pt floor), `caption` (10.8), `body` (11.7), `label` (12.6) | Owner, D41 |
| Ring value 20, tile value 28 | `title` (19.8), `figure` (25.2); the Disk's `hero` (37.8), where it fits, but `figure` over its coloured bar (D323) | Owner, D41, D258 |
| Strip label 11, tracked 0.04 em, upper case | `caption` | Owner, D41 |
| Low window | A tile never shrinks and the grid never reflows: it scrolls when the window is shorter than it | Owner, D52 |

The board names a `TypeScale` step for every text; it adds no font size. The owner chose option A on 2026-12-13: the
board looks like the Stitch renders to the eye, in the app's own fonts and steps.

### Interaction recipes

- **Popover** (quick look, six or fewer items): opens from its tile with an arrow, does not dim the board, Esc or a
  click outside closes it. CPU and Memory open below their tile.
  Built (step 3, inferred from the renders): 360 pt wide on the sheet's fill at 96%, 16 pt inset and 12 pt between parts; a
  header with the reading's glyph at `.icon(.medium)`, the size of its `lead` name (Type's `large` row means a
  title at `title` size; spec D157), its name, a quiet word (the chip, the pressure) and a round close button; the figure and
  its caption; one graphic (CPU's last hour as the cyan line with its two ends, then the load; Memory's three-part bar and its
  legend two to a line); `Top apps` in 32 pt rows (icon, name, Quit on hover, figure), the icon and the figure on the popover's content
  edges with the hover fill reaching 8 pt into its inset (D230); "Show all processes" in System Blue.
  It hangs centred under the tile pressed, which shows the selected ring meanwhile.
  The reason popover (spec D150, D151; render "TinySift — Board — Scan Failed") hangs under a failed or unavailable tile the same
  way: the tile's glyph at `.icon(.medium)` and its name at `lead` with the round close, no quiet `Scan failed` word (the tile says
  it); the state's own failure message in body text at the label ink, wrapping, never cut; then, at their own widths at the
  trailing edge, Smart Clean's gray `Review Last Scan` while its last figures stay on the board and the blue `Scan Again` (a scan)
  or `Try Again` (Applications' list, Login Items) (`BoardPopoverButton`). A retry another
  operation holds (`AppState.boardRetryHeld`) is off, in the quiet gray face, and its reason sits above it in `caption` words
  (`Wait for Clean to finish.`), never a press that closes the popover and changes nothing. A limit's has no
  button: its source is read on its own schedule (`BoardReasonPopoverView`; scenes `board-scan-failed`, `board-reason-worst`).
- **Sheet** (long lists, file previews): 85% of the window's height (the Result sheet hugs its content up to that; owner
  2026-12-16, spec D75), 760 pt wide, 22 pt top radius (D264), a grab handle, the board
  dimmed; Esc or a click on the dimmed board closes it (`BoardSheetFrame`, `BoardLayout.sheet*`). A sheet's title carries no symbol
  (spec D157) and is centred on the 28 pt line of its header's buttons, its caption under both (`BoardSheetHeading`, D229); a summary
  card's sides take the rows' 12 pt inset, and a group's heading inside a list starts on it (D229).
  Every sheet is dense, so its list shows as many rows as it can (owner, 2026-12-28, spec D298; `BoardLayout.sheet*`): 20 pt from the
  sheet's edge to its parts, 32 pt rows (owner, 2026-12-29, spec D352) that stand on each other as one block with the row radius at its ends and a 1 pt rim line
  between them ([`BoardRows`](macos/Sources/Tiny/BoardSheetRow.swift), `boardRowFace`), 8 pt between blocks. A row is one line: a 14 pt tick, a picture
  of at most 18 pt (a disk item's tile, 20 pt, spec D331; a file's, 30 by 22 pt: a photo, a video or a PDF shows itself, whole and in its own shape, any other file the icon
  Finder shows; `FilePictureView`, spec D333), the name at `body`, then what is said about it at `caption` in the same line. A name, a path or a fact cut off there is
  whole in the text's tooltip or the row's details; a sentence that asks for a decision is never cut and wraps under the name instead
  (`BoardRowSentence`, `reasonWraps`). A list that never grows is roomier (spec D330): the Startup disk sheet's groups and Scan Everything's tools
  stand 40 pt tall (`BoardLayout.sheetGroupRow`), name and size at `label`; what opens under a group is 32 pt. The Agents sheet keeps its own list: a rounded tile per repo, a warning under its name. The first-run guide
  shares the 28 pt buttons and the 20 pt inset. Lines inside an open row are 28 pt, with no room above or below where there is nothing else (Projects, Processes), a round button or a capsule in a row 20 pt, and a chevron has no fill at rest.
  A click anywhere on the line of a row that opens does what its chevron does, under a hand and the hover fill; its tick and its buttons keep their own click
  (owner, 2026-12-29, spec D351; `boardRowOpens`). The chevron stays the control for the keys and VoiceOver, with the name in a tool sheet.
  A level opens in place with a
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
  A header's caption starts with a capital, as a tile's does, and is absent where the sheet already says it (`Installed 41`, spec D365).
  The Review sheet (step 4, D29, D30; inferred from the render "Sift — Review Sheet" where the spec is silent): `Smart Clean`
  over `Scanned <age>`, the schedule's button (`Auto: Off`, `Auto: Weekly`: a calendar, the words, a chevron, opening
  the steps and `More in Settings…`; owner, 2026-12-22; none in a folder's Smart Clean), Scan Again (⌘R; Stop while a scan runs) and Close; one list of 32 pt rows, under `Ready to clean` and `Also found, not selected` once something is not ticked ahead (the tick box, the group's symbol, its name, then in one column down the list, 256 pt from
  the row's edge (`sheetNoteColumn`, spec D367), its catalogue pill in caption gray or `Can’t undo` in red and one quiet fact, the figure white when ticked and
  gray when not, `of <whole>` when partly ticked, a round chevron that opens the group's items inside its row); `Ready to clean` has no total beside it, since the
  figure over the list is that total; `TinySift can’t remove these for you`
  (a size and one action, no tick) and the groups with nothing to clean below them; a footer over a 1 pt rim with
  the tick box of every group (`Select all groups` to VoiceOver and in its tooltip), how many groups are ticked and the blue `Clean <figure>…` (`Clean…` for a selection that adds up to nothing,
  `Clean` while nothing is ticked and it is off; owner, 2026-12-17). After a relaunch the last scan's rows have no tick
  and the footer's button is Scan Again. The catalogue's sentence (spec D269) follows the pill in caption gray, cut at the row's end, only on a group the scan did not
  tick: what a tick means is a question there, and noise on the others, whose tooltip and VoiceOver keep it (spec D367). An app in use takes that line. An open group that needs a decision starts with
  **After cleaning:** in `label` gray. A tool sheet's last list after a relaunch
  ([`BoardKeptListView`](macos/Sources/Tiny/BoardKeptListView.swift)) has no ticks and gray sizes, dims to `Board.dimmed` while a scan
  runs over it, and Scan Again in its header is blue. A held control says why in the footer's words, in the split's place (spec D152):
  Clean's hold (`Large Files is scanning. Wait for it to finish.`), then Scan Again's lock; its tooltip stays. While a scan
  runs with nothing to list, the body is the tile's picture (spec D153): its words and count over the white bar of places
  checked, 320 pt wide (`BoardLayout.sheetScanBar`), and the footer reads `Wait for the scan to finish.` with no button
  (scene `board-review-held`). The first scan of Projects, Large Files, Duplicates and Browsers
  has one body instead: symbol, title, a `hero` figure, a quiet line, the bar where a total is known, and Stop, which the header then drops
  ([`BoardToolScanView`](macos/Sources/Tiny/BoardToolScanView.swift), spec D335). Smart Clean's scan has every group there instead, in the scan's order,
  28 pt a line: a dotted circle and dimmed name while it waits, a spinner on the `row` fill while it is checked, a still ring for one
  partly read, a check mark with its size (or `Nothing found`, `Checked`) once done, under `4.4 GB found so far`, the bar, the place and
  the count; Clean stays in the footer, off; under Reduce Motion the spinner is a still ring (spec D280; scene `board-review-scanning`).
  Scan Again keeps the last groups at the dimmed figure's opacity under a `Scanning again` line with its bar (spec D281; scene
  `board-review-rescanning`). While its Clean runs the sheet lists the groups in it on the same lines, each with its size and, at work,
  `5 of 12`, under the figure `of` the total; Stop is in the header and the footer has no button (spec D315; scene
  `board-review-cleaning`). The Startup disk sheet's status line adds a held Measure's reason
  after its own words (`Measured 2 days ago · Wait for Clean to finish.`), and its measuring body shows the walk's words and
  count over the same bar where core knows the volume's count, a small spinner beside the words where it does not (scenes
  `board-disk-held`, `board-disk-measuring`); the status line keeps `Not measured yet` through a first measurement.
  A scroll bar that takes room (macOS set to always show it) stands in a sheet's 20 pt inset, so the rows keep their width (`lookTableScroll`, `barInInset`).
  A group's level has one line between the crumb and the list (spec D300): what to do in `value`, a quiet
  `caption` line, then a round button per tool, on `toolLine` with a `toolLineRim` edge; macOS, which has no tool, says so in `caption`
  on a row's fill. An app's row adds `Uninstall…` beside its size with its hover actions (scenes `board-disk-applications`,
  `board-disk-group`, `board-disk-macos`).
  Around the list (spec D254 to D257; scenes `board-review*`): the header's caption is the scan's age alone. Under it, with no
  card and on the sheet's inset, the found figure in `cleanable` at `figure` with `found` in caption gray, a 10 pt bar (`sheetBar`, `barRadius`) in two parts,
  green for what is ticked of it and `free` gray for the rest, then one line: a green dot, `4.3 GB selected` in ink (`Nothing selected` in caption gray, no dot), and in
  caption gray only what that amount does not say (`tools free up to 83 MB more`, a share moved to the Trash; spec D367). The figure and the warnings scroll away with the groups, here and on the Browsers sheet's Clean
  segment (spec D267): only the header, the crumb, a run's result line, a failure's line and the footer stay, so no number of warnings squeezes a list.
  A scan the person stopped is said in the header's caption (`Scan stopped · scanned 16 minutes ago`), with no triangle.
  The footer counts groups (`2 of 3 groups, 1 in part`). What the scan could not read in full is
  one 32 pt row at the head of the list in the Stayed recipe, the triangle in the tick column, with one action and a round chevron; open, a
  1 pt rule and a 28 pt line per group (symbol, name, reason ending where the figures do) at
  the head of the list. A group TinySift cannot remove has a `lock` in the tick column, its group's symbol, its name with its
  sentence after it (under it where the two do not fit), its action, then its size in caption gray at the figures' right edge. The groups with nothing to clean are a grid of
  names (24 pt lines, columns of at least 200 pt, so three across) under one heading per reason; a group whose own line already says it
  needs an administrator is not in the grid.
  An open app is no warning: the list does not mention it, and Clean's confirmation has one line in `label` gray,
  `6 open apps skipped · 1.3 GB`, whose Show lists each app with its groups, size and `Quit…`; a scan that ticked nothing has that
  line under the list ([spec](docs/specs/2026-12-25-held-app-caches.md); scenes `board-review-open-apps*`, `board-review-held-only`).
  Xcode's build files, which Projects cleans, are one line under **Xcode & Simulators** in the second section, or last there when that group is ready to clean: a `folder`, the name, a caption
  (`Cleaned in Projects · not in the total`, or with no size `· not scanned yet`, or the first part
  alone when the last scan is over 7 days old or skipped them for a running Xcode), `Show`, which opens Projects, and the size in caption gray;
  no tick, and never in a total (scene `board-review-found-more`).
  A group's items open inside its row (track A, D79 to D81, D85; render "TinySift — Review Sheet — App Caches"), one group at a
  time, the chevron turned down: 28 pt items right under the group's line, with no rule between them, whose tick sits
  under the group's symbol and whose size ends where the group's figure does; the name in body white (gray when unticked), then one
  caption in the group's own column (files and folders, whose names are longer, 320 pt from the row's edge, `sheetFileNoteColumn`),
  orange when an app or a process holds the item. A cache of an app is called by the app, with its icon, never by its identifier; the
  whole path is the row's tooltip. Where every item goes the same way the group's line says it once (`deleted for good`), else each item
  says its own (`To Trash`), then how old it is (spec D367); `Always keep…` as a 20 pt round button and Show in Finder before the size on
  hover or keyboard focus; ten items, then `Show N more · <size>` in white with a chevron (D85), which lists the rest and ends in
  `Show fewer`. A group's items slide open below its line, or away, within `base` (at once under Reduce Motion). What was clicked
  stays under the pointer: opening a group below the open one fades that one's items out in place within `quick`, closes it while
  the list holds the clicked line where it was on screen, then only the new items open; `Show fewer` holds its line the same way (owner, 2026-12-17). A held or report-only item has no tick, and why follows the items in caption gray. The Trash lists its five
  largest with no tick, then the rest in one line. A child tile opens the sheet with its group open (D79).
  The tool sheets (track B, D90 to D94, D104 to D111; first built: Large Files, [`BoardLargeFilesSheet.swift`](macos/Sources/Tiny/BoardLargeFilesSheet.swift) on the shared blocks
  of [`BoardToolSheet.swift`](macos/Sources/Tiny/BoardToolSheet.swift)): the header's title over `<scope> · scanned <age>`, Scan Again (⌘R; Stop while a scan runs) and Close; a summary card with the figure, `<size> selected` and one bar; a row of chips
  (`All` with no count, only kinds that have files, the size floor's menu pinned last, wrapping rather than scrolling); one flat list of
  32 pt rows whose details open inside the row (one at a time); ten rows, then `Show N more · <size>`; the result line at the foot of the summary card under a hairline (spec D361; under the header where there is no card), its × only with no Undo; while a scan runs again
  (spec D291), the list dimmed and locked under a card with a spinner and `Scanning again · 41,203 checked`; a footer
  over a 1 pt rim with `N of M selected` and the blue button naming its size (scenes `board-large-files*`). Rows that belong to a
  row (a project's worktrees, [`BoardProjectsSheetView.swift`](macos/Sources/Tiny/BoardProjectsSheetView.swift)) show only while it is open, in its details after its folders:
  the five largest, then `Show N more`, one open at a time while their project stays open (D270). Their ticks share the folders' column under its symbol.
  A closed row's tick never takes what the row hides: its caption says what the tick takes and how many of the hidden rows are ticked
  (`node_modules only · 0 of 15 worktrees`), and a second kind of thing to remove gets its own footer button and its own confirmation; a row that
  cannot be ticked has a lock in the tick's place and says why on hover and keyboard focus; a row's state is gray words, no dot (D114; scenes `board-projects*`).
  Under an open project's folder that core leaves unticked, neither kept nor in use, the line that says why is in the value colour, not caption gray, so it reads before
  the lines that say how a folder comes back (owner, 2026-12-26; scene `board-projects-reasons`).
  A tool sheet whose rows have nothing to open draws no chevron and keeps its column; a row that cannot be ticked shows a lock, or
  nothing where it only informs, in the tick's place. A group of one kind of thing carries its symbol in the rows' picture column and
  what removing it means under its name. Once a removal that ends the list's use has run, the footer's one button is Scan Again
  (Docker, D117; [`BoardDockerSheet.swift`](macos/Sources/Tiny/BoardDockerSheet.swift); scenes `board-docker*`).
  A tool sheet with several lists puts a compact segmented control under its header, the app's one gray pick everywhere, chips included (spec D365), and ticks exist only under the segment that
  cleans; what the picked list needs (a filter, `Update All (18)…`) stands at the end of the same line; a running app's line carries the orange triangle and its Quit; a result line with no Undo has a × (Browsers,
  [`BoardBrowsersSheetView.swift`](macos/Sources/Tiny/BoardBrowsersSheetView.swift), scenes `board-browsers*`).
  A tool's review and its report take the sheet's place in the same frame, never a second sheet (D97): a round Back, the app's icon when
  there is one, the title, Close, and the confirm in the same rimmed footer; Close is refused while a move runs (Applications,
  [`BoardApplicationsReviews.swift`](macos/Sources/Tiny/BoardApplicationsReviews.swift), scenes `board-applications*`).
  The app list has four columns after the name: Kind, Last Used (`Today`, `6 days ago`, the date in the name's tooltip), Size, and Update at the right edge, so every
  `Update` stands under the last. A 6 pt green dot after the name says the app runs. Under the pointer or keyboard focus the row's actions stand over Kind and Last Used, in
  their place, so no room is kept empty for them and nothing moves (spec D365).
  On an app's row `Uninstall…` is red (about 3.5:1, the owner's choice on the picture) and `Update` is `actionText` blue (about 4.7:1), both on the gray button; an app that cannot be uninstalled has
  no `Uninstall…`, only its reason (spec D320). A Homebrew app that only Terminal removes keeps its button: the press puts the reason
  and `Copy Command` on the result line (spec D321).
  A tool sheet whose rows act one at a time and can be undone has a switch at the row's end and no tick, footer or confirmation: the
  header holds `Checked <age>`, the tool's own way out (System Settings with that app's icon) and Refresh (⌘R); over the lists stand, with no card, how many
  are on, a green dot with how many run, and one bar (`Board.running`, `diskShades[3]`, the free fill) with no legend, since the lists below say the
  same in words; the line under the header keeps Undo
  with no × until Refresh or the next switch. An item is called by its app, or by its program, never by its label, which with its path is the
  tooltip; when it starts and `Running` stand in columns of their own before the switch, a lock beside a switch it cannot use (Login Items, spec D242 to D247, D364, no render (D201);
  [`BoardLoginItemsSheetView.swift`](macos/Sources/Tiny/BoardLoginItemsSheetView.swift), scenes `board-login-items*`).
  The Processes sheet (D99, D218 to D227; [`BoardProcessesSheetView.swift`](macos/Sources/Tiny/BoardProcessesSheetView.swift)) is no tool sheet: the same frame, header and 32 pt rows, but a
  `CPU · Memory` switch, the lane and range across the width, one 8 pt Breakdown bar in solid tints, and a table whose rows end in a chevron and
  open a level in place (crumb `Processes › <name>`, [`BoardProcessesLevelView.swift`](macos/Sources/Tiny/BoardProcessesLevelView.swift)); a level's footer holds Force Quit on the destructive fill and Quit
  on the action blue, neither ending in `…` (scenes `board-processes*`).
  The Result sheet (track A, D39, D70 to D77, D83, D84; render "Sift — Result Sheet"): opens by itself when Smart Clean's run ends and
  hugs its content; `Cleanup complete` or `Cleanup stopped` over `Smart Clean · <age>` and Close; the run's figures on one baseline,
  the lead at `figure` and the rest at `title`, 1 pt rules between them (a run that freed something leads with it at `hero` over a bar of the
  disk: D297), freed green only when it leads, `moved to the Trash`, and Empty
  Trash (a row in the sheet's 5% under the facts, `One step left` over what still takes up space, with a blue `Empty Trash…`, or `The Trash also holds older items` with the older part in orange and a quiet `Review Trash…`, scene `board-result-older`; with Put Back on, a gray `Put Back…` before either, scene `board-result-put-back`, and on the Review sheet a row `In the Trash from past cleans` with the same button, scene `board-review-past-cleans`; on a tool's sheet the emptied Trash reads `7.4 GB freed` in green over Free now in the move's line, scene `board-large-files-emptied`); `Free now <x> · was <y>` in plain digits with a quiet `Show Disk` in Empty Trash's face (spec D155; the disk
  sheet takes its place, measures nothing, and while its measurement predates the clean reads `Measured before this clean` over
  Measure Again, D159) and Done's facts in caption gray and label ink; `Stayed` with one row per cause (a small
  orange line triangle, the sentence wrapping, its action, a round disclosure that opens the cause's paths inside the row: a 1 pt
  rule, then 28 pt lines largest first with the name, the folder as a caption after it cut in the middle and the size, Show in Finder
  on hover or keyboard focus, no tick, `Gone · <folder>` and no Show in Finder for a path gone since the run, a hovered line in
  `rowHover` in place of the row's 5%, and after ten `Show N more · <size>`; the parts between the header and Left to clean scroll once
  they pass the sheet's share; spec D156, scene `board-result-stayed-open`); the low space offer, a bell before `Tell me when free space drops below 20 GB` with a quiet `Turn On` and ✕,
  then a filled bell and `Change…`, or the orange triangle and `Open System Settings` (scenes `board-result-low-space*`), and in its absence the GitHub invite with a white star; then `Left to clean <figure> in N groups` and
  the blue Review over a 1 pt rim. While the run's report stands
  (spec D302; scene `board-review-after-clean`) the Review sheet's found figure gives way to what the clean freed, at
  `figure` in `cleanable` with Show Result at the right, and what is left is the line under it in caption gray (`1.1 GB still here`, spec D367). With nothing ticked
  the footer's one blue button is `Select 1.1 GB`, or `Done` when what is left is the person's call or nothing is.
  Folders the scan could not read get one tool-sheet warning line (`BoardToolNotice`) on both sheets, over the list on Review and over
  Left to clean on Result: `Some folders couldn’t be read.`, the groups by name, and `Allow Full Disk Access` while macOS does not
  grant it (release 0.17 T3; scenes `board-review-unread`, `board-result-unread`).
- **Onboarding cards** ([spec](docs/specs/2026-12-24-onboarding-and-tour.md); scenes `onboarding-*`): one 560 × 480 card at a time (`GuidedCardView`) in the strips' radius and shadow, centred over the board under
  `Board.guideScrim`. The picture fills the top 288 pt on an action blue fade into the card; under it, centred, the title at `title`, a line at `label`
  and a quieter promise in caption gray; at the foot the dots, one a card, the current one white and long, then the gray way out and the blue
  way on. The anonymous usage card (scene `onboarding-share`) lists what is sent and what never is in its picture, over a line saying that each Clean sends the space it freed either way, until turned off in Settings; its two buttons are
  Not Now and Share Anonymous Usage, and Return presses neither. The pictures are the app's own blocks over fixed figures that agree from card to card; a demo plays once and rests, and under
  Reduced Motion or in a scene render shows its last picture alone. Cards change by a fade. The board behind takes no key and no VoiceOver focus.
  It still needs the Motion review.
- **The first clean in the welcome** (same spec, Part C; behind `FirstCleanSwitch`; scenes `first-clean-*`): one 560 × 520 card (`FirstCleanCardView`)
  on the same dim, radius and shadow, which changes in place by a fade. A page leads with one centred thing, the title at `figure` or the amount at
  `display` in `cleanable`, over one line at `lead`; its one blue button is 280 × 40 pt at the foot with the quiet way out under it. The result's
  groups are 40 pt rows with their symbol, name and size, which open on their items; what Full Disk Access would add is one quiet line under them.
  The last page sets the Result sheet's disk bar under the freed amount and the low space offer under that.
- **Smart Clean's sheet before its first results** (same spec, D1; scenes
  `board-review-never`, `board-review-ask`): the body stands alone, with no footer: the broom, a title, a line, then
  Scan this Mac, or the Full Disk Access question's two buttons. A first scan lists its groups (spec D280).
- **Scan Everything** (spec D285 to D288; scenes `board-everything*`): the
  top bar's one blue button, gray once pressed. Its sheet lists the five tools as one block of 40 pt rows while they run (dotted circle, spinner, check mark
  with its size), then leads with the total at `hero` over two cards of one height: what Smart Clean has ticked, in the cleanable green
  (white when the person ticked some of it or some may not come back by itself) with the
  sheet's one blue button, and what to check, white, a 40 pt row a tool with a chevron. The left card names Smart Clean with its figure in one plain row, level with the first tool.
  Footnotes in caption gray say what the total counts once and why there may be more.
- **Confirmation**: the app's `ConfirmDialog`, centred over the dimmed board, never a popover, for anything that cannot
  be undone. Cancel is the default for Return and Escape; the destructive button is red and names the action.
- Never delete in one click on a tile. A destructive button names the size ("Clean 12.1 GB").
- **Edit Board** edits in place from the "…" menu, the rows staying where they stand (spec D262): the top bar shows Edit Board, Reset Board and Done; a tile gets "−"
  and drags within its own strip; rows reorder with their label's arrows; hidden tiles wait in a HIDDEN tray with "+";
  a right click offers Move Left, Move Right and Hide. An AGENTS limit tile and the
  Agents tile are editable (D122, D261); the tile that says no agent runs hides and comes back with it. Smart Clean has no
  "−", so Clean always keeps a way to scan (D58). A tile drags anywhere in its tab. Reset Board acts at once with no confirmation and turns into Undo Reset in
  the same place until Done (D57, D121). Tiles keep full opacity while editing; the approved render "Sift — Edit Board"
  dims them, and the spec wins (D120). The "−", "+" and arrow
  controls keep their small glyphs on a hit area of at least 20 pt.
- A control that appears on hover (a popover row's Quit, the Startup disk sheet's Show in Finder) also appears on keyboard focus and is offered as an
  accessibility action.

## Menu bar popover

The popover behind the status item is a small board, on for release (owner, 2026-12-14) ahead of the board window it borrows from ([`MenuBarBoardFrame`](macos/Sources/Tiny/MenuBarBoardFrame.swift),
[`MenuBarBoard`](macos/Sources/Tiny/MenuBarBoardModel.swift); spec [2026-12-14-menubar-board](docs/specs/2026-12-14-menubar-board.md),
layout B, built 2026-12-14). It uses the board's blocks, layers, colour roles and geometry ([Board](#board)),
which hold here in the released app.

- **Layout (owner, M10).** 470 pt wide: the header (the `TinySift` wordmark at `label`, the 220 pt search field, the boxed
  Settings gear), one strip with no label holding three rows (Smart Clean 4x; CPU 1x, Memory 1x, Disk 2x; the agents),
  a plain `Top apps` list (20 pt icon, the name, CPU and Memory right-aligned, 28 pt rows with a 5% white hover), and the
  footer. The strip sits 10 pt in from the popover's sides, so the tiles' edges are at 20 and 450 pt, and the header, the list
  and the footer keep those edges (inferred, review). Typed text puts the search's results in the strip's and the list's place
  at the same height.
- **Tiles.** The board's tiles and figures from the same derivations. Smart Clean has no bar (M17); it
  opens Review in the window, so before a scan it reads `No cleanup scan yet`. Disk is 2x with a
  10 × 5 grid of 4 pt dots, one per 2% used (inferred). The AGENTS row fits four units: two limits, or one and the Agents tile.
- **Refresh (owner, 2026-12-29, M32 to M35).** Smart Clean takes the board's blue while its
  scan has something ticked, and the board's gray Scan Again over a scan from before this launch. The AGENTS row shows two limits; a tool's sessions are a dot and two words at the end of its label's row (green
  with `N working`, an empty ring with `N idle`), and the reset is an arrow and a time at the end of the caption's line. A Top apps row
  under the pointer or keyboard focus shows a Quit pill at the end of the name's column, which gives up its room; it asks first.
- **A reading in warning (owner, M14).** Its value takes the warning or critical tone (`Severity.lookInk`), its size unit stays
  `Board.label`, and the severity's symbol in the tone follows its label: the line triangle for a warning, the filled octagon for
  critical (App colour; owner, 2026-12-17, replacing M14's filled triangle). Only the reading's own tile is marked: a hot Mac or
  a run-out warns in the footer alone. The board's own tiles use orange alone, by their own rule (spec D259).
- **Footer (owner, M13, M21, M22).** `Normal` with the green check (`Theme.Look.ok`): an exception to the board's rule that
  green marks only Smart Clean's total and the cleanable dot, for this footer only. A warning is the board's chip (6 pt dot and
  the words in the tone, on the tone's wash, no rim) in orange, or red when the worst warning is critical; the words are
  `PopoverStatePill`'s. `Open TinySift` is System Blue text ending on the tiles' right edge.
- **Alert toast (spec [menubar-toasts](docs/specs/2026-12-16-menubar-toasts.md)).** A small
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
- **Loops only while work is running.** A loop stops the moment the work it represents ends, and while its window is covered,
  minimized or closed ([`windowVisible`](macos/Sources/Tiny/Theme.swift)). The loading shapes' breath may run on there: it ends by itself
  within half a minute.
- **No bounce, overshoot, rotation or particles.** The one exception is a clean's flight, below. The Storage ring's bounce and the scan
  rings that turned went with their pages; the board says a scan runs with a moving figure or a system spinner.
- **A clean's flight (board).** The one use of particles, and the one motion past the 0.8 s limit: when a clean ends in front of the
  board, dots leave the cleaned tile once, blue to the Disk for what was deleted, white to the Trash for what was moved
  ([`BoardFlight`](macos/Sources/Tiny/BoardFlight.swift); the owner's call on 2026-12-26). The last lands at 1.5 s, and the Result sheet
  waits 2 s for it. The tiles they reach light up for a second, as they do when a sheet a clean ended under closes, and a figure that
  changes while its tile is lit rolls (`numericText`); nowhere else does a figure roll, but for the Result sheet's count below. A result line that comes in under an open sheet counts its size up within `slow`.
  A clean that ends while its window is covered, another app is in front or Settings shows keeps the flight, and the Result sheet behind it, until the
  person is back. A sheet a clean ends under fades out for the dots and comes back after them
  ([D360](docs/specs/2026-12-13-widget-board.md)). Reduced motion and snapshot renders show the final figures alone. It is on for release by the owner's call on
  2026-12-27, from a still render; the review below is still owed.
- **The board's small movements (spec D299).** A button changes shade over `quick` under the pointer and
  scales to 0.96 while pressed, a tile's rim fades over `quick`, a white bar glides to its new length over `base`, and a sheet's list fades in
  over `base` when its level changes ([`BoardMotion`](macos/Sources/Tiny/BoardMotion.swift)). The Result sheet's freed figure and the green part
  of its bar count up together, once per run, over `slow` after a 0.2 s wait
  ([`BoardResultPayoff`](macos/Sources/Tiny/BoardResultPayoff.swift)). Live readings, ticks and row hovers stay instant. Needs the review below.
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

An entry count or fade shows its final values from the first frame under reduced motion and in snapshot renders
(`playsEntryMotion` in [`Theme.swift`](macos/Sources/Tiny/Theme.swift)), and the spoken label always carries the final value.

A table's picked row is one block under its rows ([`LookPickFill`](macos/Sources/Tiny/LookTable.swift)). Picking another row
slides the block there within `quick`, and it stays on its row when the list reorders. It travels a whole row or more, past
`distance`: the one move that long, because it carries the pick the eye is already following (the owner's call on 2026-11-22).
Reduced motion moves it at once.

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
