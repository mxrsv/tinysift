# Uninstalling apps

`sift uninstall` removes an app from `/Applications` together with the data it left in your
`~/Library`. It shows what it found and asks before removing anything. It needs macOS.

```bash
sift uninstall                       # pick apps from a list
sift uninstall AltTab                # one app by name
sift uninstall AltTab --dry-run      # report only
sift uninstall AltTab --shallow      # only the .app
sift uninstall AltTab --leftovers-only   # only the ~/Library data, keep the app
sift uninstall AltTab -y             # no menu, Move to Trash now
```

## Picking apps

Without a name you get every app in `/Applications`, with its size and when you last opened
it. `--sort` orders the list: `last-used` (default, least recently used first), `size` or
`name`.

## What is listed

The `.app` bundle, plus these exact entries for the app's bundle identifier, all under
`~/Library`: `Application Support/<id>`, `Caches/<id>`, `Containers/<id>`, `HTTPStorages/<id>`,
`WebKit/<id>`, `Preferences/<id>.plist`, `Saved Application State/<id>.savedState`,
`HTTPStorages/<id>.binarycookies`, `LaunchAgents/<id>.plist`, `Application Scripts/<id>`, `Logs/<id>`,
`Cookies/<id>.binarycookies`, `Preferences/ByHost/<id>.<this Mac>.plist` and macOS's list of the app's recent documents. What the
app's helpers and extensions keep under identifiers of their own, `<id>.<anything>`, is listed as well. Folders in `Application Support`,
`Caches` and `Logs` that carry the app's own name, or that its files name, are listed too, and never removed.

The report labels every line:

- `app` — the `.app` bundle.
- `cache` — `Caches/<id>`, and `Caches/<id>.ShipIt`, its updater's; the app rebuilds them.
- `data` — every other exact entry above (settings, app data, cookies, saved state, LaunchAgents).
- `name-match` — a folder directly inside `Application Support`, `Caches` or `Logs` whose whole name is
  the name the app declares for itself (letter case aside), such as `Application Support/Claude`.
  Many apps keep most of their data there. So is a folder the app's own files name, such as `Google/Chrome` for Chrome, and an entry
  named `<id>.<anything>`: a helper's or an extension's, which another app may carry too. It is **never removed** by `sift`, with or without `-y` or
  `--hard`: a name proves less than an identifier, and the menu has one answer for everything. Look
  inside before you delete one yourself: a command-line tool can use the same name, and so can an app
  outside the top level of `/Applications`, which `sift` does not read.
- `report-only` — shown with a reason but **never removed**: LaunchAgents named
  `<id>.<suffix>.plist`, Group Containers named `<id>`, `group.<id>`, `<anything>.<id>`,
  `<id>.<anything>` or containing `.<id>.` (they are shared between apps), LaunchAgents that run a
  program inside the app, and every exact
  entry when another installed app has the same bundle identifier or `/Applications` could not
  be listed. Names that merely start with or contain the identifier without a `.` boundary
  (`<id>Helper`) are not listed. A `name-match` folder becomes `report-only` when another installed
  app at the top level of `/Applications` uses the name or the identifier too, when the word after `<id>.` names another edition (`beta`, `nightly`), when macOS or several apps share it, when
  it also holds the games Steam installed, or when two folders differ only by case.
- `uncertain` — shown with a reason but **never removed**: the entry, or its parent folder, is
  a symbolic link rather than a real file or folder.

Other folders that only resemble the app's name, top-level dot folders and system `/Library` are
never looked at. How a name is matched is in
[`named.rs`](../../crates/tiny-core/src/uninstall/named.rs), and what belongs to the app's parts in
[`family.rs`](../../crates/tiny-core/src/uninstall/family.rs). The subtotal counts only what the run can remove: with `-y` it leaves out `data` entries.

If `sift` cannot read the app's bundle identifier, or it is not a valid reverse-DNS name
(at least two dot-separated parts of letters, digits and `-`, with no `/` or `..`), it lists
only the `.app`, because guessing by name could hit folders that belong to macOS. Leftovers are
looked up under your account's home folder from the user database, not the `HOME` variable.

## Choosing an action

After the report:

- **Move to Trash (recoverable)** — the default.
- **Dry-run (no changes)**.
- **Hard delete (NOT recoverable)** — asks you to confirm once more. `--hard` preselects it.
- **Cancel**.

Choosing Move to Trash or Hard delete in the menu removes the app and all `cache` and `data`
entries. `name-match`, `report-only` and `uncertain` entries are never removed by any action.

`-y` skips the menu and moves to the Trash, but only the app and `cache` entries: `data`
entries are kept and the output says how many. Run without `-y` to remove them. **`-y --hard`
deletes the app and the `cache` entries permanently with no confirmation at all** — unlike
`sift clean`, no environment variable is required.

## What is refused

- Apps that are part of macOS, such as Safari: a `com.apple.` bundle identifier on an app that macOS protects, that lives in
  `/System` or that is a copy of one, or a known name when the identifier cannot be read. Apple's apps from the App Store, such as Xcode and Pages, are removed like any other app.
- Homebrew casks, recognised only when `/opt/homebrew/Caskroom/<app name>` exists, or
  `/usr/local/Caskroom/<app name>` beside a `/usr/local/bin/brew` (Homebrew's place on Intel), with
  the name in lower case and spaces as hyphens. Use `brew uninstall --cask <name>`, or pass
  `--force` to remove them with `sift` anyway. A cask installed under another prefix or
  another name is not recognised and is removed like any other app. A development build of the app
  uninstalls casks itself ([contract](../internals/clean.md#an-app-homebrew-installed)); `sift` does not.

If any selected app is refused, `sift` stops after the report and removes nothing.

If one app fails partway, the others still run and `sift` lists the failure at the end; the
failed app may be partly removed.

## Execution checks

The CLI [freezes the plan](../../crates/tiny/src/render/uninstall.rs) before the consent prompt.
Both Trash and permanent deletion use the [checked executor](../../crates/tiny-core/src/uninstall/checked.rs):
it rechecks the app's running state, each item's identity and real parent directories, and the
saved Always keep rules immediately before acting. Unknown running state, changed identity
or uncertain protection refuses the action. The saved-rule lease stays held through each
app's run; changed or unreadable rules stop the remaining items.

A bundle that could not be removed leaves its leftovers untouched. An app replacement also
invalidates a leftovers-only plan. These guards do not change which data `-y` consents to remove;
see [consent and execution](../../crates/tiny-core/src/uninstall.rs).
