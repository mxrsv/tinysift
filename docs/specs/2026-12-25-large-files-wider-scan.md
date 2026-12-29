# Large Files: list what the scan passes over, and say what is left out

## Goal

Large Files shows every large file the user can decide about, and says plainly which places it does not look in.
The rules come from reading how other cleanup tools scan, not from the contents of one Mac.

## Scope

The Large Files scan, its FFI records, and the board's Large Files sheet.

## Out of scope

Duplicates (it shares the walk and keeps skipping git projects), Smart Clean, Projects, the CLI, preselecting anything.

## Decisions

The owner approved all five changes on 2026-12-25 from a mock.

| ID | Decision | Requirement | Check |
| --- | --- | --- | --- |
| LW1 | Search git projects | Enter a folder with a `.git`. Never enter `.git` itself. List a large file only when git does not track it, with the words `<Kind> in project <name> · git has no copy`. A file git tracks is not listed, as a copy either. A project git cannot answer for lists nothing and is named in the left-out panel. The linked worktrees of a found project are searched too, also inside a hidden folder, unless Smart Clean lists that folder. | `wide_tests.rs` |
| LW2 | No hidden age rule | "Other large files" lists a file whatever its age. The sheet has an age filter beside the size filter, `Any age` by default. | `wide_tests.rs`, `LargeFilesWiderTests.swift` |
| LW3 | Skip a build folder on evidence | `build`, `dist`, `vendor`, `target`, `Pods`, `venv`, `env` and `DerivedData` are skipped only when a project file beside them, or a marker inside, says a tool made them. Where Smart Clean looks for projects, a folder it proves to be build output is skipped too, whatever its name. `node_modules` and `__pycache__` are always skipped. | `build_folders.rs` tests |
| LW4 | A package is one row | A document of a known kind that macOS shows as one item (a Logic project) is one row, with its kind and newest change. Any other package is listed only: it may be a library its app is using. Photos, Music, TV, iMovie and Final Cut libraries are listed only, never moved from here. A package moves only while it holds what the scan saw. | `wide_tests.rs`, `move_run` tests |
| LW5 | Say what is left out | The list ends with `Some places are left out. See what and why`, which opens a panel naming each place and the reason. The Virtual machines chip shows its size. | `LargeFilesWiderTests.swift` |
| LW6 | A faster walk | Folders are read on several threads. What is listed does not depend on the order. | existing walk tests |

Unchanged: the 100 MB floor, nothing ticked in advance, private bytes as the size, iCloud placeholders left out,
`~/Library` and hidden folders left out (AI models in hidden folders are still listed).

## Release switch

On for release since 2026-12-28 (the owner chose it after 0.17.3): `DevFlag.largeFilesWider` is deleted, and the app always asks core for
the wider rules. Core keeps the plain rules for `large_files_scan` and `large_files_scan_in`, and Duplicates' walk never uses the wider ones.

LW4 was narrowed with it. Reading inside a Photos, Music or TV library without Full Disk Access makes macOS ask the person in the middle of
a scan, so core lists those three only when the app says it has that access (`FfiLargeFilesScanOptions::media_libraries`); otherwise the
left-out panel names them. Final Cut Pro's and iMovie's libraries are plain folders and are always listed. That macOS asks is taken from
Apple's documented protection of those libraries; no prompt was provoked on a Mac.

## Inferred

- "Git has no copy" means the file is not in the index. An older commit may still hold a version of it.
- The age filter compares the change date the row shows, and applies to every group.
