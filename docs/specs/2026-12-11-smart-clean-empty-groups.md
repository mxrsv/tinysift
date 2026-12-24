# Smart Clean: groups with nothing to clean stay listed

## Decisions

- Smart Clean's results list every scanned group, not only the groups with something found: a group with nothing to clean is
  drawn dimmed and cannot be ticked or opened. This replaces "empty cards are not drawn" (HC34). (Owner, 2026-12-11.)
- The dimmed groups sit under the groups found, all of them visible at once, each with its reason; they are not folded into one
  line. (Owner, 2026-12-11.) On the board's Smart Clean sheet the reason moves to a heading over a grid of names, all still
  visible (owner, 2026-12-22, [widget-board](2026-12-13-widget-board.md) D256; behind `SmartCleanSummarySwitch`).
- It is on for release with no development switch: it changes a released screen. (Owner, 2026-12-11.)
- Groups another page owns stay out: build output on the Projects page, and Docker. (Owner, 2026-12-11.)

## Inferred, not decided

- The reason sits under the group's name, where a found group names what was found, not in the Size column: the row keeps the
  table's two-line height and the reason is never cut in the narrow table.
- The dimmed groups keep the catalogue's order; a sort or a tick never moves them.
- The reasons: `Nothing found`, `Cleaned` (a run took all of it), `Nothing to clean` (something is there that no tick takes),
  `Needs an administrator`, `Quit <app> to scan`, `Could not be read`, `Scan failed`.
- A group the scan has no result for is not listed (a folder's scan reads build output only).
- The hero's `N of M categories`, tick-all, the footer and every figure still count the groups found only.
- The line under the table that names the groups an open app held back, with its Quit and Scan again, stays.
- When a scan finds nothing at all the page is unchanged: the table, and so the dimmed groups, is not drawn.

## Status

Built on `feat/smart-clean-empty-rows`: [`SmartCleanEmptyCard`](../../macos/Sources/Tiny/SmartCleanCards.swift),
[`LookSmartCleanEmptyRow`](../../macos/Sources/Tiny/LookSmartCleanResults.swift), checked by `emptyGroupsAreListedWithWhy` in
[`SmartCleanCardsTests`](../../macos/Tests/TinyTests/SmartCleanCardsTests.swift).
