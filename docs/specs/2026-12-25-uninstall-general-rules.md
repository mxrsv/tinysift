# Uninstall and Leftovers find more by what apps themselves say

Started: 2026-12-25 · Owner: maintainer · Extends [uninstall-leftovers-by-name](2026-12-22-uninstall-leftovers-by-name.md) (its D1 to D6 stand)

## Goal

Uninstall lists what an app keeps outside the nine paths named exactly with its bundle identifier, and Leftovers lists more of the apps
that are gone, under the name a person knows them by. Both stay with what an app, macOS or a widely used framework says about whose file
it is. No name is guessed and no app has a rule of its own.

- Demand evidence: the owner asked for every scan to find more, with rules taken from the code of many tools and meant for every user, not
  from what is on one Mac (2026-12-25). No outside user has asked.
- Pre-build test: done on 2026-12-25 against the `zap` paths of 3,416 Homebrew casks (17,648 paths), which people write by hand after
  looking at what an app leaves. The rules before this change reach about 48% of the paths, names an app declares 61%, its own identifier
  in the other places 68%, its parts 74%, all of it about 75%. These are shares of paths, not of bytes, and approximate: the test compared
  names, it installed nothing.
- Post-ship check: over the owner's next three uninstalls and one Leftovers move, nothing offered belonged to something still in use. One
  wrong item turns its rule into shown only.

## Decisions

The owner chose to build both parts as the mock of 2026-12-25 shows them, over building one of them or neither. Nothing merges before 0.17 is
released, and the owner decides when each switch is on for release.

| ID | Rule | How far it is trusted |
| --- | --- | --- |
| U1 | The app's own identifier in the other places macOS and apps write it: `Application Scripts`, `Logs`, `Cookies`, `Preferences/ByHost` and macOS's list of its recent documents. | The app's data, like the nine paths. |
| U2 | An identifier that extends the app's (`com.acme.Paint.Share`), in eleven places. | The app's when the bundle holds a helper or extension with that identifier, or for `Caches/<id>.ShipIt`, the updater's. Shown and locked when another installed app has it, itself or in a helper it carries, or when the next word names an edition (`beta`, `nightly`), which can be an app of its own. Otherwise, and always when the app's identifier is only two labels long, offered like a folder found by name: never ticked ahead, never removed by the CLI. |
| U3 | A launch agent with another name that runs a program inside the bundle. | Shown, never moved. |
| U4 | The folders the app's own files name: `CrProductDirName` (Chromium), `dataDirectoryName` in `product-info.json` (JetBrains), `updaterCacheDirName` in `app-update.yml` (electron-updater). | Like a folder found by name, the check that no other app claims it included. A folder that holds another listed one is offered in its place, or kept when that one is. |
| L1 | An app whose vendor still has something on the Mac is shown with that reason instead of being hidden. | Shown, never moved. |
| L2 | A launch job whose program is gone no longer counts as the app being installed. A program on a drive that is not connected, or behind a link, still does. | — |
| L3 | A folder with a plain name joins the one gone app its identifier names so: `Paint` and `com.acme.Paint`, `Notion` and `notion.id`, `Figma` and `com.figma.Desktop`, whose last word names only a kind of app. | Moves with its app, when nothing on the Mac goes by the name and no program is inside the folder. A name another gone app's identifier holds too joins none. Steam's folder never joins: it holds the games. |
| L4 | A folder in `Application Support` that nothing on the Mac goes by and no gone app explains, 10 MB or larger. | Shown, never moved. |
| L5 | A row is titled with the app's name when its container's record or its folder says it. | — |
| L6 | A gone app whose container has something in `Documents`, or anywhere a person would see it if the container were their home, or a document never saved, is shown with that reason: the person may have made it (added 2026-12-29 after the first look at a real list). | Shown, never moved. |

Everything in U1 to U4 applies only where names are looked up: always in `sift`, in the app while `NamedLeftoversSwitch` is on. L1 to L6
are part of the Leftovers list, on for release since 2026-12-27 (owner). **So `sift uninstall` changes for everyone with the next CLI
release**: choosing Move to Trash or Hard delete in its menu now also removes what U1 lists and, like `-y`, the updater's `Caches/<id>.ShipIt`. `sift`
sees only the top level of `/Applications`, so another app may carry the same helper unseen: every other part of U2 is listed there and
never removed (`NameSearch::Narrow`).

## Sources

Read for what the rule is, not copied: Homebrew Cask's `zap` stanzas (BSD-2-Clause) for which places matter; Chromium
(BSD-3-Clause) for `CrProductDirName`; electron-builder (MIT) for `updaterCacheDirName`; JetBrains' support page for its three folders. The
approximate name matching of PureMac (MIT) and Pearcleaner (Apache-2.0 with Commons Clause; no code taken) was left out on purpose: it would give
Claude Code's cache to Claude.

## Not verified

- `dataDirectoryName` and its place in the bundle come from general knowledge of the JetBrains tools, not from a file read on a Mac. If it is
  wrong the rule finds nothing.
- The key macOS writes the app's path under in a container's record is undocumented. If it changes, rows show the identifier.

## Out of scope

- Group Containers (apps share them), system `/Library`, hidden home folders, and anything one product alone would need.
- Moving what L1, L4 and L6 show.

## Acceptance checks

| ID | Check |
| --- | --- |
| AC1 | U1 to U4: [`family/tests.rs`](../../crates/tiny-core/src/uninstall/family/tests.rs) and [`named/tests.rs`](../../crates/tiny-core/src/uninstall/named/tests.rs). |
| AC2 | An app installed between the review and the run keeps the parts under its identifier (`an_app_installed_since_keeps_what_is_under_its_identifier`). |
| AC3 | L1 to L6: the tests of [`gone.rs`](../../crates/tiny-core/src/uninstall/gone.rs). What is only shown has no ID, so no call can move it (`a_gone_app_of_a_vendor_still_here_is_only_shown`). |
| AC4 | A folder whose name something takes during the run stays (`a_folder_whose_name_is_taken_during_the_run_stays`). |
| AC5 | On the owner's Mac, read-only: both lists are looked through row by row before either switch is on for release. Leftovers: done on 2026-12-29, twice. The first look found that one build Spotlight could not name locked the whole list, and that a gone app's documents would have been offered; both are fixed (L6). In the second, 74 of 107 rows could be ticked, none was ticked at the start, none belonged to an app found on the Mac, and 11 were only shown because of documents. What an app keeps as its own data in `Application Support`, a history or a database say, is still offered with the rest, and the sheet says that settings and data go too. The uninstall review is not done yet. |
