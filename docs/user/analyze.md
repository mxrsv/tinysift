# Seeing what takes the space

`sift analyze` measures one folder and lists what is in it, largest first. It never deletes,
moves or changes anything. In the desktop app, the Disk sheet opens a folder's own level
([desktop guide](desktop.md#the-board)). For single large or old files, see [Scanning files](scan.md).

```bash
sift analyze                        # your home folder
sift analyze ~/Documents            # another folder
sift analyze ./target --limit 5     # only the 5 largest items
sift analyze ~/Library --json       # machine-readable
```

## Reading the list

The first line is the folder and its total. Each line below is one file or folder directly in
it, with its size and its share of the total. To look inside a folder, run `sift analyze` on it.
`--limit` sets how many items are listed (default 20, at most 100); the rest are one
`smaller items` line.

Sizes are the space taken on disk, so a sparse disk image or a file not downloaded from iCloud
counts what it holds. Symbolic links are not followed, a file with several hard links counts
once, and folders on other volumes are not counted. APFS clones, the copies Finder makes with
Duplicate, share their space: it counts once, for one of them, and the others read 0. A clone edited
since counts only what is its own
([walk](../../crates/tiny-core/src/space_lens.rs)).

## When a folder cannot be read

macOS protects some folders in your home. The command still finishes: a size with something
unread below it is printed as `≥ 12.40 GB`, meaning at least that much.

A path that is missing, is not a folder, cannot be opened, contains `..` or passes through a
symbolic link (such as `/tmp` on macOS) fails the command with nothing on stdout.

## JSON output

`--json` prints one object on stdout ([renderer](../../crates/tiny/src/render/analyze.rs)):

- `path`, `bytes`: the folder and its total.
- `items`: each with `name`, `path`, `bytes`, `is_directory`, `unreadable`, `depth_limited`.
- `omitted_count`, `omitted_bytes`: what is counted in `bytes` but not listed in `items`.
  `omitted_incomplete` is true when `omitted_bytes` may be a lower bound.
- `incomplete`: some size is a lower bound.
- `unreadable_count` and `unreadable_paths` (the first 200), `depth_limited_count`,
  `other_volume_count`, `files_scanned`.
