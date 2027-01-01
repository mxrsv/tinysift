# Review rules

What a code review of this repository flags, and how hard. The project rules are in [AGENTS.md](AGENTS.md) and
[DESIGN.md](DESIGN.md). When a review is needed and who runs it: [review guide](docs/operations/review.md).

For this app a failure is one of two things: **it removes something the user did not agree to**, or **it says something
that is not true** (a size, a "clean", a "done").

## How to report

- Hunt for bugs first, then apply the sections below that match the diff. A section with nothing to match stays silent.
- Every finding names `file:line`, the input or state that triggers it, the wrong result, and why the existing guards miss
  it. No trigger, no finding.
- **important**: a reachable bug, or a rule marked important here. **nit**: the rest, at most 3 per review.
- **pre-existing**: a bug the diff did not add or make worse. List it apart; it does not hold up the pull request.
- Name the class of the bug and every place in the diff that shares it, in one finding.
- Start the report with the count: `2 important, 1 nit`, or `Nothing to fix`. End with what could not be checked by reading.
- A trade-off the docs state is not a bug. If no maintainer approval is written beside it, list it as a question for the
  maintainer.
- Skip lock files and generated files (`docs/app-metadata.json`, `macos/Generated/`), and what a script under
  [Checks](AGENTS.md#checks) already refuses before a merge. No nits on prose; a wrong command, path or contract in a doc
  is a finding.

## Removing and changing the user's things

Applies when the diff touches clean, uninstall, duplicates, large files, browsers, Docker, worktrees, Trash, process quit or
login items, in Rust or Swift. All important:

- What is removed is not exactly what was ticked and confirmed: an unticked item inside a ticked folder, a tick that changes
  while the preview loads, a confirmation that outlives its preview.
- The figure on a control is not what its click takes.
- A discovered path reaches deletion without the checks repeated right before acting (fingerprint, home volume, root), or
  through a symlink, or by a raw deletion call instead of the routes in the [clean contract](docs/internals/clean.md).
- A failed, refused or cancelled step falls through to a harsher one: Trash to permanent, one item to its whole folder.
- A category starts ticked, or drops its Review risk, without evidence that all of its content comes back by itself. A folder
  named "cache" is not evidence.
- An action in Swift that skips the FFI session, the shared `ActionState` or the in-flight marker. App-row Quit is
  Swift-owned by design ([native rules](AGENTS.md#native-macos-rules)).
- A name or path spliced into a shell, AppleScript or administrator command.
- A test that can reach real user data.

## Telling the truth

Applies when the diff changes a scan, a reading, a figure or a state the user reads.

- important: a folder that could not be read shown as empty, clean or 0 bytes.
- important: a run that stopped, failed or was partial shown as done, or an Undo offered after its backup is gone.
- important: two figures for the same thing on one screen that come from different measurements.
- important: copy that promises more than the code does, such as calling a move to the Trash recoverable.

## State shared between screens

Applies when the diff changes a model, a `CleanState`, an actor or background work.

- important: a result that arrives after the user cancelled, left or started again, and still overwrites the newer state.
- important: a fix or an update wired to a view (`onChange`, `onAppear`) that must also happen while that view is closed.
- important: one screen changes data and another keeps showing the old copy.
- nit: a reading that ticks every second is read outside the view that shows it, so its neighbours redraw too. important when
  the extra CPU is measured.

## macOS interface

Applies when the diff changes a SwiftUI view or text the user reads.

- important: an animation with no reduced-motion path, or one that repeats while the app is idle.
- important: a popover or detail panel that does not close on an outside click and on Escape. A sheet or a confirm dialog
  closes on Escape only.
- important: a new feature that is on for release without the pull request saying the maintainer agreed.
- important: something `scripts/test-native.sh` rejects. Native checks run before a release or when asked for, so a review is often the
  first look: read its `FAIL:` rules against the diff.
- nit: a control with no hover or disabled state.

## Fixes

Applies when the title starts with `fix`.

- important: the change hides the symptom and leaves the cause, or leaves the same bug in a sibling path.
- important: the added test passes on the code before the fix.
