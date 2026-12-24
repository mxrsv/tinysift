# Reviewing a pull request

> For maintainers and agents. What to flag is in [REVIEW.md](../../REVIEW.md); this page says how much review a change needs.

Review costs time and usage, so a change gets the least that covers its risk. The level comes from **what the code
touches**, never from the number of lines or who wrote it. One line in a deletion path is High.

## Pick the level

Read the final diff and take the first row that matches. A pull request with parts at different levels takes the highest.

| Level | The change | Review | Who merges |
| --- | --- | --- | --- |
| **High** | touches a [high-risk area](#high-risk-areas) | find, check, then try to break it | the maintainer |
| **Medium** | a feature, a visible interface change, a new dependency, or behavior that no other row covers | find, then check | the maintainer |
| **Light** | a bug fix with a confirmed cause, a regression test and no interface change; a script or tool that never ships; agent rules, agent permissions and hooks | one reviewer, one pass | the agent, when the checks pass |
| **None** | other docs, tests only, a wording change, a small cleanup with the same behavior | none; the [checks](../../AGENTS.md#map) are enough | the agent, when the checks pass; the maintainer for wording the user sees |

- Unsure between two rows: take the higher one and say so.
- "The checks pass" means that every check the diff can break ran on the final commit and passed. One that was not run, was
  skipped or was cancelled has not passed, and the merge waits for the maintainer. So a change under `macos/` waits while its
  report says `native checks: not run`.
- Agent rules, agent permissions and hooks are never None, however small the edit: `AGENTS.md`, `CLAUDE.md`, `REVIEW.md`, this
  page, `.claude/` and `.githooks/`. They need no approval from the maintainer, but one fresh agent that did not write the
  change reads the final diff and asks what it now lets through (maintainer, 2026-12-24).
- A test that runs a real cleanup, quit or uninstall route is not "tests only": it is High.
- Dependency updates: a patch or minor bump with passing checks is Light; a major one is Medium. The maintainer merges both.
- The maintainer can raise or lower the level of any pull request.

### High-risk areas

| Area | Where |
| --- | --- |
| Deleting, moving or trashing | `crates/tiny-core/src/clean/`, `uninstall*`, `browsers*`, `docker*`, `worktrees*`, `cask*`, and their files in `crates/tiny-ffi/src/` and `crates/tiny/src/render/`; the guard `scripts/check-deletion-calls.py` and `scripts/deletion-call-sites.txt` |
| Consent and selection | `crates/tiny-ffi/src/session.rs`, `CleanConsentGuard.swift`, `CleanState.swift`, `ScheduledScan.swift`, any default tick |
| Quitting processes and changing login items | `processes*` and `login_items*` actions, `AppQuit.swift`, `ProcessActions.swift`, `InFlightMarker.swift` |
| macOS permissions and administrator rights | `Tiny.entitlements`, `Permission*.swift`, `elevated_delete*`, `runner*` |
| Money, accounts and stored data | payment, license, sign-in, and the format of anything saved on the user's Mac |
| Shipping | `scripts/release*`, `scripts/build-native-app.sh`, `scripts/package-dmg.sh`, `AppUpdater.swift`, `Updates.plist`, `.github/workflows/` |

The folder is a hint, the behavior decides: a read-only listing or a layout change in one of these files is not High, and a
deletion added anywhere else is.

## Run it

1. **Freeze.** Commit, run the checks the diff can break, and write down the commit. A review covers that commit only.
2. **Find.** Start a fresh, read-only agent that did not write the code. Give it the diff range, the pull request's intent and
   [REVIEW.md](../../REVIEW.md); do not give it your own opinion of the change.
3. **Check** (Medium and High). A second fresh agent gets the findings and tries to disprove each one against the code. Keep
   what it confirms. What it cannot settle is reported as unconfirmed, not dropped.
4. **Break** (High). A fresh agent follows each action from the click or the command to its effect and looks for a wrong
   target, stale consent, a partial failure, a cancel, two runs at once, and a refused permission. It reads code and runs
   existing tests; it never runs a real cleanup. It can run beside step 2, and its findings go through step 3.
5. **Fix together.** Fix every confirmed important finding in scope, run the checks once, then push once. Answer a finding you
   do not fix with a reason. Pre-existing bugs become their own task.
6. **Look again**, only when step 5 changed the diff: one fresh agent gets the fix diff and the earlier findings, not the whole
   pull request.

Stop after **three rounds** in total. If important findings remain, stop fixing and ask the maintainer: the approach is
probably wrong.

## Record it

Fill the `Review` part of the [pull request template](../../.github/pull_request_template.md): the level and why, the commit
reviewed, rounds, what was found and fixed, and what nobody checked. A later commit that changes the pull request's
own diff, rules and docs included, makes the record stale: review that diff, then update the commit. A merge of `main` without
conflicts does not.

No record, no merge: an agent neither merges nor asks for a merge before this part is filled for the final commit, unless
the maintainer, told that it is not reviewed, decides to merge ([rule](../../AGENTS.md#map)).

For Medium and High, also send the maintainer a short summary in plain words: what changes for the user, what could go wrong,
what was checked, what was not, and what to try.
