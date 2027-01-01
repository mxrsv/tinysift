# Login items

`sift login-items` lists everything that starts on its own: apps that open at login, launch agents,
launch daemons and other apps' background helpers. For each it shows the app that owns it, whether
it runs now and how it starts. It only reads; it never turns anything off and never asks for an
administrator password.

```bash
sift login-items           # two sections: Open at login, In the background
sift login-items --json    # the same list as JSON
```

## What it reads

- The Open at Login list of your session (the apps System Settings shows under Open at Login).
- `~/Library/LaunchAgents`, `/Library/LaunchAgents` and `/Library/LaunchDaemons`.
- Helpers inside installed apps (`Contents/Library/LaunchAgents`, `LaunchDaemons`, `LoginItems`) that
  launchd knows about.
- launchd's own view: one `launchctl print` of your session, one of the system domain, and
  `launchctl print-disabled` for what is switched off. That last list also keeps a name for every helper an app ever switched on,
  after the app is gone. Such a name is listed only while launchd has it loaded, or the app it belongs to is installed or running
  ([rule](../../crates/tiny-core/src/login_items/discover.rs)).

Apple's own items are left out: anything whose program lives under `/System`, `/usr/libexec` or
`/usr/sbin` or is signed by Apple. An item named `com.apple.…` whose program Apple did not sign is
listed, marked `not signed by Apple`. An item whose signature could not be read, because macOS keeps the
terminal out of its folder or the check took too long, is marked `not checked`. An agent run by a shell, Python, Node, Ruby, Perl or
`osascript` is judged by the script it runs, not by the interpreter.

It does not run `sfltool`, which can ask for an administrator password, so what System Settings'
own Login Items switches say is not read.

## Reading the list

- **OWNER** is the app the item belongs to: the app its program sits in, else an app its plist names,
  else an app signed by the same developer. `(gone)` or `app is gone` means an app was named and no
  app with that name or bundle ID is installed. `-` means nothing names an app.
  An app goes by its bundle's file name; where that has no capital letter and no space (`lghub`), by
  the display name, else the bundle name, inside the app (English localization first), when one reads
  better
  ([`app_name`](../../crates/tiny-core/src/login_items/owner.rs)). A gone app has only its file name.
- **NOW** shows the process ID when it is running.
- **STARTS** is `at login`, `always on` (launchd restarts it), `scheduled`, `on demand`, or `off`
  when it is switched off.
- **SWITCH** says who can turn it off: `yes` (the desktop app can, without a password), `admin only`
  (a launch daemon or an agent outside your session), `System Settings` (another app's background
  item), or `can't read` (its plist is a symbolic link, malformed or not readable; it is still listed).

TinySift's own Open at Login setting (Settings › General) is made through macOS's login item service,
not the Open at Login list, so it does not appear here; the desktop app's Login Items sheet lists it while it
is on or waits for your approval ([desktop guide](desktop.md#the-board)).

## JSON output

`--json` prints `{ "items": [...], "openAtLoginAvailable": bool, "warnings": [...] }` with camelCase
keys ([`LoginItem`](../../crates/tiny-core/src/login_items/mod.rs)). Per item:

| Key | Meaning |
| --- | --- |
| `id` | Stable key: `gui:` or `system:` plus the plist path, `gui-override:<label>`, `login:<app path>`, or `login-name:<name>` |
| `kind` | `openAtLogin`, `launchAgent`, `launchDaemon`, `loginHelper`, `launchdOverride` |
| `location` | `userLaunchAgents`, `launchAgents`, `launchDaemons`, `appBundle`, `loginItemsList`, `launchdOverride` |
| `domain` | `gui` (your session), `system`, or `session` (the Open at Login list) |
| `name`, `label` | The launchd label (or the app's name, or an unreadable plist's file name) |
| `plistPath`, `program`, `arguments`, `appPath` | Where it is and what it runs; `null` when not known |
| `owner` | `{ state: installed \| gone \| unknown, name, bundleId, appPath }` |
| `start` | `atLogin`, `alwaysOn`, `scheduled`, `onDemand` |
| `keepAlive` | launchd restarts it whenever it stops |
| `enabled`, `loaded`, `pid` | Switched on; loaded by launchd; running process, or `null` |
| `control` | `switchable`, `admin`, `systemSettings`, `unreadable` |
| `unreadable` | Why the plist could not be read, or `null` |
| `notAppleSigned` | A `com.apple.…` label whose program Apple did not sign |
| `signatureChecked` | The signature check judged it; `false` when macOS kept its file closed or the check did not finish |
| `runsAppExecutable` | Its program is its app's own executable: turning it off leaves it running until you quit the app |
| `turnedOffByTinysift`, `turnedBackOn` | The desktop app turned it off and it is still off; or something turned it on again since |
| `isTinysift` | One of TinySift's own items |

`openAtLoginAvailable` is `false` when macOS did not return the Open at Login list; `warnings` names
anything else that could not be read.
