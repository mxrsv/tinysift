//! Symlink-safe filesystem helpers.
//!
//! Uninstall's `dir_size` follows symlinks via `is_dir()` — we explicitly do
//! NOT do that here. Every metadata read uses `symlink_metadata`, walks never
//! descend into symlinked directories, and removal never calls
//! `fs::remove_dir_all`.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::OnceLock;
use std::time::SystemTime;

use super::freed_size::FreedBytes;
use super::scan_context::{ScanContext, ScanFindings};

mod remove_tree;

#[cfg(test)]
pub(crate) use remove_tree::changed as entry_changed;
pub use remove_tree::{is_entry_changed, EntryFailure, FileIdentity, TreeRemoval};

/// Yields every entry under `root` without descending into symlinks. Symlink
/// entries themselves are yielded (so callers can remove them), but their
/// targets are not walked.
///
/// The walker silently skips entries whose metadata cannot be read; cleanup
/// continues on a best-effort basis.
#[cfg(test)]
pub fn walk_no_follow(root: &Path) -> Vec<PathBuf> {
    let mut out: Vec<PathBuf> = Vec::new();
    let meta = match fs::symlink_metadata(root) {
        Ok(m) => m,
        Err(_) => return out,
    };
    out.push(root.to_path_buf());
    if meta.file_type().is_dir() && !meta.file_type().is_symlink() {
        walk_inner(root, &mut out);
    }
    out
}

#[cfg(test)]
fn walk_inner(dir: &Path, out: &mut Vec<PathBuf>) {
    let entries = match fs::read_dir(dir) {
        Ok(it) => it,
        Err(_) => return,
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let meta = match fs::symlink_metadata(&path) {
            Ok(m) => m,
            Err(_) => continue,
        };
        out.push(path.clone());
        let ft = meta.file_type();
        if ft.is_dir() && !ft.is_symlink() {
            walk_inner(&path, out);
        }
    }
}

/// Walks `root` symlink-safe, calling `visit` for every directory entry.
/// `visit` returns whether to descend into that directory (ignored for
/// non-dir entries). Unreadable entries are skipped and recorded in `ctx`
/// under `root`; the walk stops early once `ctx` is cancelled. `root` is
/// recorded as a discovery root.
///
/// Used by providers that need conditional descent (e.g. node_modules: stop
/// recursing once a `node_modules` dir is found, so we don't flag nested
/// transitive `node_modules`).
pub fn walk_with<F>(root: &Path, ctx: &ScanContext<'_>, mut visit: F)
where
    F: FnMut(&Path, &fs::Metadata) -> bool,
{
    let meta = match fs::symlink_metadata(root) {
        Ok(m) => m,
        Err(e) => return ctx.note_unreadable(root, &e),
    };
    if meta.file_type().is_symlink() {
        return;
    }
    if !meta.file_type().is_dir() {
        return;
    }
    ctx.add_root(root);
    let descend_root = visit(root, &meta);
    if descend_root {
        walk_with_inner(root, root, ctx, &mut visit);
    }
}

fn walk_with_inner<F>(walk_root: &Path, dir: &Path, ctx: &ScanContext<'_>, visit: &mut F)
where
    F: FnMut(&Path, &fs::Metadata) -> bool,
{
    for (path, meta) in read_entries(walk_root, dir, ctx) {
        if ctx.is_cancelled() {
            return;
        }
        let ft = meta.file_type();
        if ft.is_symlink() {
            continue;
        }
        let descend = visit(&path, &meta);
        if ft.is_dir() && descend {
            walk_with_inner(walk_root, &path, ctx, visit);
        }
    }
}

/// Lists `dir`'s immediate children with their `symlink_metadata`. Read
/// failures are recorded in `ctx` under `walk_root` instead of being dropped.
pub(crate) fn read_entries(
    walk_root: &Path,
    dir: &Path,
    ctx: &ScanContext<'_>,
) -> Vec<(PathBuf, fs::Metadata)> {
    let entries = match fs::read_dir(dir) {
        Ok(it) => it,
        Err(e) => {
            ctx.note_unreadable(walk_root, &e);
            return Vec::new();
        }
    };
    let mut out = Vec::new();
    for entry in entries {
        let path = match entry {
            Ok(entry) => entry.path(),
            Err(e) => {
                ctx.note_unreadable(walk_root, &e);
                continue;
            }
        };
        match fs::symlink_metadata(&path) {
            Ok(meta) => out.push((path, meta)),
            Err(e) => ctx.note_unreadable(walk_root, &e),
        }
    }
    out
}

/// Lists `dir`'s immediate children with their kind, for a walk that only
/// goes into folders. Files and symlinks keep the kind the directory entry
/// records (`d_type`), so the walk skips one `lstat` per file and, on a cold
/// cache, the disk read behind it; the standard library reads an entry that
/// records no kind with `lstat`, so a symlink is never taken for its target.
/// A folder is still read with `lstat`: in a folder that can be listed but
/// not entered, its entries name folders that cannot be reached, and those
/// are recorded in `ctx` under `walk_root` and left out. Unlike
/// `read_entries`, the files of such a folder are not counted unreadable.
pub(crate) fn read_kinds(
    walk_root: &Path,
    dir: &Path,
    ctx: &ScanContext<'_>,
) -> Vec<(PathBuf, fs::FileType)> {
    let entries = match fs::read_dir(dir) {
        Ok(it) => it,
        Err(e) => {
            ctx.note_unreadable(walk_root, &e);
            return Vec::new();
        }
    };
    let mut out = Vec::new();
    for entry in entries {
        let entry = match entry {
            Ok(entry) => entry,
            Err(e) => {
                ctx.note_unreadable(walk_root, &e);
                continue;
            }
        };
        let kind = match entry.file_type() {
            Ok(kind) if kind.is_dir() => fs::symlink_metadata(entry.path()).map(|m| m.file_type()),
            other => other,
        };
        match kind {
            Ok(kind) => out.push((entry.path(), kind)),
            Err(e) => ctx.note_unreadable(walk_root, &e),
        }
    }
    out
}

/// Immediate children of `root`, recorded as a discovery root. A missing
/// `root` yields nothing; an unreadable one is recorded in `ctx`.
pub fn list_children(root: &Path, ctx: &ScanContext<'_>) -> Vec<PathBuf> {
    let children: Vec<PathBuf> = read_entries(root, root, ctx)
        .into_iter()
        .map(|(path, _)| path)
        .collect();
    if is_dir_safe(root) {
        ctx.add_root(root);
    }
    children
}

/// Identity of a discovered path, compared again right before acting on it.
/// Device + inode catch replacement; length and mtime catch an edited file.
/// A directory's contents are not hashed: caches churn, and every cache
/// preview would otherwise go stale before the user confirms it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PathFingerprint {
    device: u64,
    inode: u64,
    kind: FileKind,
    /// Length and mtime, for regular files only.
    contents: Option<(u64, Option<SystemTime>)>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum FileKind {
    File,
    Dir,
    Symlink,
    Other,
}

impl PathFingerprint {
    pub fn of(meta: &fs::Metadata) -> Self {
        let ft = meta.file_type();
        let kind = if ft.is_symlink() {
            FileKind::Symlink
        } else if ft.is_dir() {
            FileKind::Dir
        } else if ft.is_file() {
            FileKind::File
        } else {
            FileKind::Other
        };
        Self {
            device: meta.dev(),
            inode: meta.ino(),
            kind,
            contents: (kind == FileKind::File).then(|| (meta.len(), meta.modified().ok())),
        }
    }
}

impl PathFingerprint {
    /// The device and inode, which a removal pins its root to.
    pub fn identity(&self) -> FileIdentity {
        FileIdentity {
            device: self.device,
            inode: self.inode,
        }
    }

    /// `of`, plus a directory's mtime, which changes when an entry is added
    /// or removed. Emptying the Trash removes whatever it holds then, so it
    /// must still hold what discovery measured.
    pub fn of_listing(meta: &fs::Metadata) -> Self {
        let mut fingerprint = Self::of(meta);
        if fingerprint.kind == FileKind::Dir {
            fingerprint.contents = Some((0, meta.modified().ok()));
        }
        fingerprint
    }
}

/// Fingerprint of `path` itself, never of a symlink's target.
pub fn fingerprint(path: &Path) -> std::io::Result<PathFingerprint> {
    fs::symlink_metadata(path).map(|meta| PathFingerprint::of(&meta))
}

/// True iff `path` is a real directory (not a symlink). Replacement for
/// `Path::is_dir()` which silently follows symlinks — providers must never
/// trust a symlinked target.
pub fn is_dir_safe(path: &Path) -> bool {
    fs::symlink_metadata(path)
        .map(|m| m.file_type().is_dir())
        .unwrap_or(false)
}

/// Sums the space every file under `root` takes on disk (allocated blocks,
/// not the length, so a sparse disk image counts what it holds), never
/// following symlinks. Returns 0 if `root` does not exist. Uninstall's
/// measure; cleanup sizes use `dir_size_checked`, which also knows clones.
pub fn dir_size_safe(root: &Path) -> u64 {
    fold_files(
        root,
        &ScanContext::unchecked(),
        || 0u64,
        |total, _, meta| *total = total.saturating_add(crate::space_lens::allocated(meta)),
        |total, more| *total = total.saturating_add(more),
    )
}

/// The bytes deleting `root` would free, by the [rule](super::freed_size),
/// never following symlinks. Returns 0 if `root` does not exist. Entries
/// that cannot be read are recorded in `ctx` under `root`, so the size is
/// known to be a lower bound. When the volume cannot tell which blocks other
/// files share, `root` is recorded as an upper bound. The walk stops early
/// once `ctx` is cancelled.
pub fn dir_size_checked(root: &Path, ctx: &ScanContext<'_>) -> u64 {
    freed_size(root, ctx, FreedBytes::default)
}

/// Sizes `paths` on a shared 4-thread pool (kept separate from Rayon's global
/// pool) and folds each worker's findings into `ctx` in deterministic order.
pub(crate) fn size_all_checked(paths: &[&Path], ctx: &ScanContext<'_>) -> Vec<u64> {
    size_all_with(paths, ctx, dir_size_checked)
}

/// `size_all_checked`, with the newest modification time (Unix seconds) of
/// any file the walk counted: `None` when it counted none. A floor of the
/// folder's last change, as the size is a floor when entries are unreadable.
pub(crate) fn size_all_newest_checked(
    paths: &[&Path],
    ctx: &ScanContext<'_>,
) -> Vec<(u64, Option<i64>)> {
    size_all_with(paths, ctx, dir_size_newest_checked)
}

/// `dir_size_checked`, with the newest modification time of the files it counted.
pub(crate) fn dir_size_newest_checked(root: &Path, ctx: &ScanContext<'_>) -> (u64, Option<i64>) {
    let (freed, newest) = fold_files(
        root,
        ctx,
        || (FreedBytes::default(), None::<i64>),
        |(freed, newest), path, meta| {
            freed.add_file(path, meta);
            *newest = (*newest).max(Some(meta.mtime()));
        },
        |(freed, newest), (more, later)| {
            freed.merge(more);
            *newest = (*newest).max(later);
        },
    );
    (finish_freed(root, ctx, freed), newest)
}

/// The threads that size a list of items, and the folders inside each.
static ITEMS_POOL: SizingPool = SizingPool::new();
/// The threads that size one folder on its own. Apart from `ITEMS_POOL`, so
/// neither kind of scan waits, deaf to its own cancel, behind the other's.
static FOLDER_POOL: SizingPool = SizingPool::new();
/// Set while a walk uses `FOLDER_POOL`.
static FOLDER_POOL_TAKEN: AtomicBool = AtomicBool::new(false);

/// Four threads, started at first use and kept separate from Rayon's global
/// pool. Eight were no faster on an M4 Pro (82,000 files). A walk nests stack
/// frames per folder level and a waiting thread takes on other folders, hence
/// the large (lazily used) stacks.
struct SizingPool(OnceLock<Option<rayon::ThreadPool>>);

impl SizingPool {
    const fn new() -> Self {
        Self(OnceLock::new())
    }

    /// `None` when the threads could not be started.
    fn get(&self) -> Option<&rayon::ThreadPool> {
        self.0
            .get_or_init(|| {
                rayon::ThreadPoolBuilder::new()
                    .num_threads(4)
                    .stack_size(16 * 1024 * 1024)
                    .thread_name(|i| format!("tiny-clean-size-{i}"))
                    .build()
                    .ok()
            })
            .as_ref()
    }
}

/// `FOLDER_POOL`, held by one walk until dropped.
struct FolderPool(&'static rayon::ThreadPool);

impl FolderPool {
    /// `None` while another walk has it.
    fn take() -> Option<Self> {
        let pool = FOLDER_POOL.get()?;
        let taken = FOLDER_POOL_TAKEN.swap(true, Ordering::AcqRel);
        // Lazily: a `Self` made and dropped here would free the other walk's.
        (!taken).then(|| Self(pool))
    }
}

impl Drop for FolderPool {
    fn drop(&mut self) {
        FOLDER_POOL_TAKEN.store(false, Ordering::Release);
    }
}

fn size_all_with<T: Send>(
    paths: &[&Path],
    ctx: &ScanContext<'_>,
    measure: fn(&Path, &ScanContext<'_>) -> T,
) -> Vec<T> {
    use rayon::prelude::*;

    if paths.len() <= 1 {
        return paths.iter().map(|path| measure(path, ctx)).collect();
    }
    let cancel = ctx.cancel_flag();
    let size_one = |path: &Path| {
        let worker = ScanContext::worker(cancel);
        let measured = measure(path, &worker);
        (measured, worker.take_findings())
    };
    let sized: Vec<(T, crate::clean::scan_context::ScanFindings)> = match ITEMS_POOL.get() {
        Some(pool) => pool.install(|| paths.par_iter().map(|path| size_one(path)).collect()),
        None => paths.iter().map(|path| size_one(path)).collect(),
    };
    sized
        .into_iter()
        .map(|(measured, findings)| {
            ctx.absorb(findings);
            measured
        })
        .collect()
}

fn freed_size(root: &Path, ctx: &ScanContext<'_>, start: impl Fn() -> FreedBytes + Sync) -> u64 {
    let freed = fold_files(root, ctx, start, FreedBytes::add_file, FreedBytes::merge);
    finish_freed(root, ctx, freed)
}

/// Records what `freed` learned about `root` in `ctx` and returns its bytes.
pub(crate) fn finish_freed(root: &Path, ctx: &ScanContext<'_>, freed: FreedBytes) -> u64 {
    let (bytes, upper_bound, shared) = freed.finish_shared();
    if upper_bound {
        ctx.note_size_upper_bound(root);
    }
    if !shared.is_empty() {
        ctx.note_shared_blocks(root, shared);
    }
    bytes
}

/// The serial walk `fold_files` must agree with, kept as the tests' reference.
#[cfg(test)]
fn walk_files(root: &Path, ctx: &ScanContext<'_>, file: &mut dyn FnMut(&Path, &fs::Metadata)) {
    let meta = match fs::symlink_metadata(root) {
        Ok(m) => m,
        Err(e) => return ctx.note_unreadable(root, &e),
    };
    let ft = meta.file_type();
    if ft.is_symlink() {
        return;
    }
    if ft.is_file() {
        file(root, &meta);
    } else if ft.is_dir() {
        visit_files(root, root, meta.dev(), ctx, file);
    }
}

#[cfg(test)]
fn visit_files(
    walk_root: &Path,
    dir: &Path,
    device: u64,
    ctx: &ScanContext<'_>,
    file: &mut dyn FnMut(&Path, &fs::Metadata),
) {
    for (path, meta) in read_entries(walk_root, dir, ctx) {
        if ctx.is_cancelled() {
            return;
        }
        let ft = meta.file_type();
        if ft.is_symlink() {
            continue;
        }
        if ft.is_file() {
            file(&path, &meta);
        } else if ft.is_dir() && meta.dev() == device {
            visit_files(walk_root, &path, device, ctx, file);
        }
    }
}

/// Gives `file` `root` itself or every regular file under it on `root`'s
/// device. A folder on another device (a volume mounted inside `root`) is not
/// entered, as the app's and uninstall's deletion
/// (`remove_recursive_one_device`) never enters one, so no size counts bytes
/// they leave; a mount point shows the mounted volume's device to `lstat`.
/// The CLI's `--hard` (`remove_recursive_safe`) does not stop there yet.
///
/// Folders are read side by side on the sizing threads, or one by one on the
/// calling thread while another walk has those. Each folder's files go
/// to an accumulator of its own made by `start`, and `merge` joins them, so
/// `merge` must give the same result in any order. What cannot be read is
/// recorded in `ctx` under `root`, as one serial walk would record it. Once
/// `ctx` is cancelled the result covers only part of `root`.
pub(crate) fn fold_files<A: Send>(
    root: &Path,
    ctx: &ScanContext<'_>,
    start: impl Fn() -> A + Sync,
    file: impl Fn(&mut A, &Path, &fs::Metadata) + Sync,
    merge: impl Fn(&mut A, A) + Sync,
) -> A {
    let mut all = start();
    let meta = match fs::symlink_metadata(root) {
        Ok(m) => m,
        Err(e) => {
            ctx.note_unreadable(root, &e);
            return all;
        }
    };
    let ft = meta.file_type();
    if ft.is_file() {
        file(&mut all, root, &meta);
    } else if ft.is_dir() {
        let walk = FoldWalk {
            root,
            device: meta.dev(),
            cancel: ctx.cancel_flag(),
            start,
            file,
            merge,
        };
        let on_items_pool = ITEMS_POOL
            .get()
            .is_some_and(|pool| pool.current_thread_index().is_some());
        let (found, findings) = if on_items_pool {
            // `size_all_with` is sizing this item.
            walk.side_by_side(root)
        } else if let Some(pool) = FolderPool::take() {
            pool.0.install(|| walk.side_by_side(root))
        } else {
            walk.one_by_one()
        };
        ctx.absorb(findings);
        return found;
    }
    all
}

struct FoldWalk<'a, S, F, M> {
    root: &'a Path,
    /// Only folders on this device are entered.
    device: u64,
    cancel: Option<&'a AtomicBool>,
    start: S,
    file: F,
    merge: M,
}

impl<S, F, M> FoldWalk<'_, S, F, M> {
    /// The whole walk on the calling thread. It keeps its own list of folders
    /// to read: the app calls from threads with small stacks, which a deep
    /// tree would overflow.
    fn one_by_one<A>(&self) -> (A, ScanFindings)
    where
        S: Fn() -> A,
        F: Fn(&mut A, &Path, &fs::Metadata),
    {
        let ctx = ScanContext::worker(self.cancel);
        let mut found = (self.start)();
        let mut folders = vec![self.root.to_path_buf()];
        while let Some(dir) = folders.pop() {
            let deeper = self.read(&dir, &ctx, &mut found);
            folders.extend(deeper.into_iter().rev());
        }
        (found, ctx.take_findings())
    }

    /// Gives `file` the files in `dir` itself and returns the folders to
    /// enter, in the listing's order: none once cancelled.
    fn read<A>(&self, dir: &Path, ctx: &ScanContext<'_>, found: &mut A) -> Vec<PathBuf>
    where
        F: Fn(&mut A, &Path, &fs::Metadata),
    {
        let mut folders = Vec::new();
        if ctx.is_cancelled() {
            return folders;
        }
        for (path, meta) in read_entries(self.root, dir, ctx) {
            if ctx.is_cancelled() {
                return Vec::new();
            }
            let ft = meta.file_type();
            if ft.is_file() {
                (self.file)(found, &path, &meta);
            } else if ft.is_dir() && meta.dev() == self.device {
                folders.push(path);
            }
        }
        folders
    }

    /// The files under `dir`, its folders shared out on the current pool.
    fn side_by_side<A: Send>(&self, dir: &Path) -> (A, ScanFindings)
    where
        S: Fn() -> A + Sync,
        F: Fn(&mut A, &Path, &fs::Metadata) + Sync,
        M: Fn(&mut A, A) + Sync,
    {
        use rayon::prelude::*;

        let ctx = ScanContext::worker(self.cancel);
        let mut found = (self.start)();
        let folders = self.read(dir, &ctx, &mut found);
        let mut findings = ctx.take_findings();
        // Collected in the listing's order, so the first error stays the same.
        let deeper: Vec<_> = folders
            .par_iter()
            .map(|path| self.side_by_side(path))
            .collect();
        for (more, theirs) in deeper {
            (self.merge)(&mut found, more);
            findings.absorb(theirs);
        }
        (found, findings)
    }
}

/// Recursively removes `root`, never following symlinks. Files and symlink
/// entries are unlinked relative to pinned directory descriptors; ancestors
/// must be real directories. Refuses observed replacement or read failures.
pub fn remove_recursive_safe(root: &Path) -> std::io::Result<()> {
    remove_tree::remove(root, false)
}

/// `remove_recursive_safe` that also never enters a directory on another
/// device than `root` (a volume mounted inside it). Such a directory stays,
/// so removing `root` fails instead of reaching into another volume.
pub fn remove_recursive_one_device(root: &Path) -> std::io::Result<()> {
    remove_tree::remove(root, true)
}

/// `remove_recursive_one_device`, best effort: an entry that fails stays
/// (every guard still applies to it) and the rest of `root` is removed.
/// Clean's permanent deletion only; uninstall and the CLI stop at the first
/// failure.
/// `identity`, when given, must still be the file at `root`, checked on the
/// descriptor the removal starts from, so a root replaced after the last
/// check is refused whole.
pub fn remove_recursive_one_device_each(
    root: &Path,
    identity: Option<FileIdentity>,
) -> TreeRemoval {
    remove_tree::remove_each(root, true, identity)
}

/// Permanent deletion, a seam so tests can make it fail.
pub trait Delete: Send + Sync {
    /// Deletes `path` and everything in it for good, stopping at the first
    /// failure. On `Err`, part of it may already be gone.
    fn delete(&self, path: &Path) -> std::io::Result<()>;

    /// Deletes `path` for good, going on past entries that fail, starting
    /// only from the file `identity` names when given, and counts what it
    /// freed (`TreeRemoval::freed`). A route that cannot go on past an entry
    /// reports its one failure at `path`; one that cannot pin the root
    /// ignores `identity`, and one that cannot count reports 0 freed (tests'
    /// fakes).
    fn delete_each(&self, path: &Path, identity: Option<FileIdentity>) -> TreeRemoval {
        let _ = identity;
        match self.delete(path) {
            Ok(()) => TreeRemoval::default(),
            Err(error) => TreeRemoval::failed_at(path, error),
        }
    }
}

/// The real route: `remove_recursive_one_device`, and its best-effort form.
pub struct SafeDelete;

impl Delete for SafeDelete {
    fn delete(&self, path: &Path) -> std::io::Result<()> {
        remove_recursive_one_device(path)
    }

    fn delete_each(&self, path: &Path, identity: Option<FileIdentity>) -> TreeRemoval {
        remove_recursive_one_device_each(path, identity)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::File;
    use std::io::Write;

    fn tempdir(label: &str) -> PathBuf {
        let mut base = std::env::temp_dir();
        let unique = format!(
            "tiny-clean-test-{}-{}",
            label,
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        );
        base.push(unique);
        fs::create_dir_all(&base).unwrap();
        fs::canonicalize(base).unwrap()
    }

    fn write_file(p: &Path, bytes: &[u8]) {
        let mut f = File::create(p).unwrap();
        f.write_all(bytes).unwrap();
    }

    /// What `file` takes on disk, as `stat` reports its blocks.
    fn on_disk(file: &Path) -> u64 {
        crate::space_lens::allocated(&fs::symlink_metadata(file).unwrap())
    }

    #[test]
    fn dir_size_counts_files_recursively() {
        let dir = tempdir("size");
        write_file(&dir.join("a"), b"hello");
        fs::create_dir(dir.join("sub")).unwrap();
        write_file(&dir.join("sub/b"), b"worldworld");
        let (a, b) = (on_disk(&dir.join("a")), on_disk(&dir.join("sub/b")));
        assert!(a > 0 && b > 0);
        assert_eq!(dir_size_safe(&dir), a + b);
        let _ = remove_recursive_safe(&dir);
    }

    /// The side-by-side walk sees what the serial one sees: every file once,
    /// links to nothing, no other device, and the same findings.
    #[test]
    fn the_parallel_walk_finds_what_the_serial_walk_finds() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempdir("fold");
        for a in 0..12 {
            for b in 0..6 {
                let deep = dir.join(format!("{a}/{b}/deep"));
                fs::create_dir_all(&deep).unwrap();
                write_file(&deep.join("file"), &vec![1u8; 5000 * (a + b + 1)]);
                write_file(&dir.join(format!("{a}/{b}-beside")), b"x");
            }
            // One inode with a link in every folder: complete only once merged.
            let link = dir.join(format!("{a}/link"));
            match a {
                0 => write_file(&link, &[2u8; 9000]),
                _ => fs::hard_link(dir.join("0/link"), link).unwrap(),
            }
        }
        std::os::unix::fs::symlink(&dir, dir.join("3/loop")).unwrap();
        let locked = dir.join("5/2");
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o000)).unwrap();

        let serial_ctx = ScanContext::unchecked();
        let mut serial = Vec::new();
        let mut freed = FreedBytes::default();
        walk_files(&dir, &serial_ctx, &mut |path, meta| {
            serial.push(path.to_path_buf());
            freed.add_file(path, meta);
        });
        let bytes = finish_freed(&dir, &serial_ctx, freed);

        // On a sizing thread, so another test's walk cannot make this serial.
        let (mut seen, size, findings) = ITEMS_POOL.get().unwrap().install(|| {
            let seen = fold_files(
                &dir,
                &ScanContext::unchecked(),
                Vec::new,
                |seen: &mut Vec<PathBuf>, path, _| seen.push(path.to_path_buf()),
                |seen, more| seen.extend(more),
            );
            let ctx = ScanContext::unchecked();
            (seen, dir_size_checked(&dir, &ctx), ctx.take_findings())
        });
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o755)).unwrap();

        serial.sort();
        seen.sort();
        assert_eq!(seen, serial);
        assert_eq!(size, bytes);
        assert_eq!(findings, serial_ctx.take_findings());
        let _ = remove_recursive_safe(&dir);
    }

    /// A folder on another device than the walk's (a volume mounted inside
    /// it) is not entered, as `remove_recursive_one_device` never enters
    /// one. Mounting needs root, so the walk is told another device: every
    /// subfolder then reads as a mount, and only the files beside them count.
    #[test]
    fn the_size_walk_never_enters_another_device() {
        let dir = tempdir("one-device");
        write_file(&dir.join("a"), b"hello");
        fs::create_dir_all(dir.join("mounted/deeper")).unwrap();
        write_file(&dir.join("mounted/b"), b"world");
        write_file(&dir.join("mounted/deeper/c"), b"again");
        let walk = |device| {
            let walk = FoldWalk {
                root: &dir,
                device,
                cancel: None,
                start: Vec::new,
                file: |seen: &mut Vec<PathBuf>, path: &Path, _: &fs::Metadata| {
                    seen.push(path.strip_prefix(&dir).unwrap().to_path_buf())
                },
                merge: |seen: &mut Vec<PathBuf>, more| seen.extend(more),
            };
            let mut seen = walk.side_by_side(&dir).0;
            seen.sort();
            seen
        };
        let device = fs::symlink_metadata(&dir).unwrap().dev();
        let all = ["a", "mounted/b", "mounted/deeper/c"].map(PathBuf::from);
        assert_eq!(walk(device), all);
        assert_eq!(walk(device + 1), [PathBuf::from("a")]);
        assert_eq!(
            dir_size_safe(&dir),
            all.iter().map(|rel| on_disk(&dir.join(rel))).sum::<u64>(),
            "one device: the walk counts everything"
        );
        let _ = remove_recursive_safe(&dir);
    }

    /// An unreadable folder is recorded only when the walk tries to read it.
    #[test]
    fn a_walk_reads_no_folder_after_a_cancel() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempdir("fold-cancel");
        fs::set_permissions(&dir, fs::Permissions::from_mode(0o000)).unwrap();
        let cancel = AtomicBool::new(false);
        let unreadable = || {
            let ctx = ScanContext::worker(Some(&cancel));
            assert_eq!(dir_size_checked(&dir, &ctx), 0);
            ctx.take_findings().unreadable.len()
        };
        let before = unreadable();
        cancel.store(true, Ordering::Release);
        let after = unreadable();
        fs::set_permissions(&dir, fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!((before, after), (1, 0));
        let _ = remove_recursive_safe(&dir);
    }

    /// The walk used while another has the threads: same files, same order of
    /// errors, all on the calling thread, however deep the tree and small the
    /// thread's stack (a GCD worker has 512 KB).
    #[test]
    fn the_walk_on_the_calling_thread_matches_and_survives_a_deep_tree() {
        let dir = tempdir("fold-alone");
        let mut deep = dir.clone();
        for _ in 0..350 {
            deep.push("d");
        }
        fs::create_dir_all(&deep).unwrap();
        for folder in [&dir, &dir.join("d/d"), &deep] {
            write_file(&folder.join("file"), b"hello");
        }
        let mut serial = Vec::new();
        walk_files(&dir, &ScanContext::unchecked(), &mut |path, _| {
            serial.push(path.to_path_buf())
        });
        let root = dir.clone();
        let alone = std::thread::Builder::new()
            .stack_size(128 * 1024)
            .spawn(move || {
                let walk = FoldWalk {
                    device: fs::symlink_metadata(&root).unwrap().dev(),
                    root: &root,
                    cancel: None,
                    start: Vec::new,
                    file: |seen: &mut Vec<PathBuf>, path: &Path, _: &fs::Metadata| {
                        seen.push(path.to_path_buf())
                    },
                    merge: (),
                };
                walk.one_by_one().0
            });
        let mut alone = alone.unwrap().join().unwrap();
        serial.sort();
        alone.sort();
        assert_eq!(alone, serial);
        let _ = remove_recursive_safe(&dir);
    }

    /// Queued behind another scan's walk, a small one could neither start
    /// nor be cancelled until that one ended.
    #[test]
    fn a_walk_never_waits_for_another_walks_threads() {
        let dir = tempdir("fold-busy");
        write_file(&dir.join("file"), b"hello");
        let walk = || {
            fold_files(
                &dir,
                &ScanContext::unchecked(),
                || None,
                |thread, _, _| *thread = Some(std::thread::current().id()),
                |thread, more| *thread = thread.or(more),
            )
        };
        let own = Some(std::thread::current().id());
        // Another test's walk may have the threads for a moment.
        let held = loop {
            match FolderPool::take() {
                Some(held) => break held,
                None => std::thread::yield_now(),
            }
        };
        for _ in 0..3 {
            assert_eq!(walk(), own, "the threads stay taken");
        }
        drop(held);
        let on_the_threads = (0..1000).any(|_| {
            std::thread::yield_now();
            walk() != own
        });
        assert!(on_the_threads, "free again once the other walk ended");
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn dir_size_is_the_space_taken_not_the_length() {
        let dir = tempdir("size-sparse");
        let length = 64 * 1024 * 1024;
        File::create(dir.join("disk.raw"))
            .unwrap()
            .set_len(length)
            .unwrap();
        assert!(
            dir_size_safe(&dir) < length,
            "a sparse image is not its length"
        );
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn dir_size_zero_for_missing_path() {
        assert_eq!(dir_size_safe(Path::new("/tmp/__tiny_clean_missing__")), 0);
    }

    #[test]
    fn remove_safe_does_not_follow_symlinks() {
        let outside = tempdir("outside");
        write_file(&outside.join("keep"), b"keep me");

        let inside = tempdir("inside");
        write_file(&inside.join("file"), b"x");
        let link = inside.join("link-to-outside");
        std::os::unix::fs::symlink(&outside, &link).unwrap();

        assert!(outside.exists());
        assert!(link.exists());

        remove_recursive_safe(&inside).unwrap();

        assert!(!inside.exists());
        assert!(outside.exists(), "symlink target must NOT be deleted");
        assert!(outside.join("keep").exists());

        let _ = remove_recursive_safe(&outside);
    }

    #[test]
    fn permanent_deletion_removes_the_tree_and_never_follows_symlinks() {
        let outside = tempdir("delete-outside");
        write_file(&outside.join("keep"), b"keep me");
        let item = tempdir("delete-item");
        fs::create_dir(item.join("sub")).unwrap();
        write_file(&item.join("sub/file"), b"x");
        std::os::unix::fs::symlink(&outside, item.join("sub/link")).unwrap();

        SafeDelete.delete(&item).unwrap();

        assert!(fs::symlink_metadata(&item).is_err(), "the item is gone");
        assert!(outside.join("keep").exists(), "the link target stays");
        let _ = remove_recursive_safe(&outside);
    }

    #[test]
    fn permanent_deletion_refuses_symlinked_ancestors() {
        let holder = tempfile::tempdir().unwrap();
        let holder = fs::canonicalize(holder.path()).unwrap();
        let outside = holder.join("outside");
        fs::create_dir_all(outside.join("item")).unwrap();
        fs::write(outside.join("item/precious"), b"keep").unwrap();
        let alias = holder.join("alias");
        std::os::unix::fs::symlink(&outside, &alias).unwrap();

        let result = SafeDelete.delete(&alias.join("item"));
        assert!(result.is_err(), "a symlinked ancestor must refuse deletion");
        assert_eq!(fs::read(outside.join("item/precious")).unwrap(), b"keep");
    }

    #[test]
    fn dir_size_does_not_follow_symlinks() {
        let outside = tempdir("size-outside");
        write_file(&outside.join("big"), &vec![0u8; 1024]);

        let inside = tempdir("size-inside");
        write_file(&inside.join("small"), b"hi");
        let link = inside.join("link");
        std::os::unix::fs::symlink(&outside, &link).unwrap();

        assert_eq!(dir_size_safe(&inside), on_disk(&inside.join("small")));

        let _ = remove_recursive_safe(&inside);
        let _ = remove_recursive_safe(&outside);
    }

    #[test]
    fn checked_size_records_denied_reads_as_a_lower_bound() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempdir("denied");
        write_file(&dir.join("a"), b"hello"); // 5
        let locked = dir.join("locked");
        fs::create_dir(&locked).unwrap();
        write_file(&locked.join("secret"), b"0123456789");
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o000)).unwrap();

        let ctx = ScanContext::unchecked();
        let size = dir_size_checked(&dir, &ctx);
        fs::set_permissions(&locked, fs::Permissions::from_mode(0o755)).unwrap();

        assert_eq!(
            size,
            allocated(&dir.join("a")),
            "unreadable subtree is not counted"
        );
        let findings = ctx.take_findings();
        let note = &findings.unreadable[&dir];
        assert_eq!(note.entries, 1);
        assert!(note.first_error.to_lowercase().contains("permission"));
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn checked_size_of_unreadable_root_is_unavailable_not_zero() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempdir("denied-root");
        write_file(&dir.join("a"), b"hello");
        fs::set_permissions(&dir, fs::Permissions::from_mode(0o000)).unwrap();

        let ctx = ScanContext::unchecked();
        let size = dir_size_checked(&dir, &ctx);
        fs::set_permissions(&dir, fs::Permissions::from_mode(0o755)).unwrap();

        assert_eq!(size, 0);
        assert!(
            ctx.take_findings().unreadable.contains_key(&dir),
            "a size of 0 must be flagged as not measured"
        );
        let _ = remove_recursive_safe(&dir);
    }

    fn allocated(path: &Path) -> u64 {
        fs::symlink_metadata(path).unwrap().blocks() * 512
    }

    #[cfg(target_os = "macos")]
    fn clone_file(from: &Path, to: &Path) {
        use std::ffi::CString;
        use std::os::unix::ffi::OsStrExt;
        let from = CString::new(from.as_os_str().as_bytes()).unwrap();
        let to = CString::new(to.as_os_str().as_bytes()).unwrap();
        // SAFETY: both arguments are valid NUL-terminated paths.
        let rc = unsafe { libc::clonefile(from.as_ptr(), to.as_ptr(), 0) };
        assert_eq!(rc, 0, "clonefile: {}", std::io::Error::last_os_error());
    }

    #[test]
    fn checked_size_counts_allocated_blocks_not_length() {
        let dir = tempdir("allocated");
        write_file(&dir.join("a"), b"hello");
        fs::create_dir(dir.join("sub")).unwrap();
        write_file(&dir.join("sub/b"), &[7u8; 10_000]);
        let expected = allocated(&dir.join("a")) + allocated(&dir.join("sub/b"));
        assert_eq!(dir_size_checked(&dir, &ScanContext::unchecked()), expected);
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn checked_size_counts_a_hard_link_once_and_only_when_every_link_is_inside() {
        let dir = tempdir("links");
        let item = dir.join("item");
        fs::create_dir(&item).unwrap();
        write_file(&item.join("a"), &[7u8; 50_000]);
        fs::hard_link(item.join("a"), item.join("b")).unwrap();
        let ctx = ScanContext::unchecked();
        let once = allocated(&item.join("a"));
        assert_eq!(dir_size_checked(&item, &ctx), once, "both links inside");

        fs::hard_link(item.join("a"), dir.join("outside")).unwrap();
        assert_eq!(
            dir_size_checked(&item, &ctx),
            0,
            "a link outside keeps the data"
        );
        assert_eq!(
            dir_size_checked(&item.join("a"), &ctx),
            0,
            "single-file item"
        );
        assert_eq!(
            dir_size_checked(&dir, &ctx),
            once,
            "every link inside the parent"
        );
        let _ = remove_recursive_safe(&dir);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn checked_size_counts_a_clone_family_once_and_only_when_it_is_all_inside() {
        let dir = tempdir("clones");
        let item = dir.join("item");
        fs::create_dir(&item).unwrap();
        write_file(&item.join("original"), &[7u8; 300_000]);
        clone_file(&item.join("original"), &item.join("copy"));
        let ctx = ScanContext::unchecked();
        let once = allocated(&item.join("original"));
        assert_eq!(dir_size_checked(&item, &ctx), once, "family inside");

        clone_file(&item.join("original"), &dir.join("outside"));
        assert_eq!(
            dir_size_checked(&item, &ctx),
            0,
            "a clone outside keeps the blocks"
        );
        assert_eq!(
            dir_size_checked(&item.join("copy"), &ctx),
            0,
            "single-file item"
        );
        assert_eq!(
            dir_size_checked(&dir, &ctx),
            once,
            "whole family inside the parent"
        );
        assert!(
            ctx.take_findings().size_upper_bound.is_empty(),
            "APFS answered"
        );
        let _ = remove_recursive_safe(&dir);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn a_clone_family_split_between_two_items_counts_once_in_their_union() {
        use super::super::freed_size::union_bytes;
        let dir = tempdir("split-clones");
        for item in ["a", "b"] {
            fs::create_dir(dir.join(item)).unwrap();
        }
        write_file(&dir.join("a/original"), &[7u8; 300_000]);
        clone_file(&dir.join("a/original"), &dir.join("b/copy"));
        let ctx = ScanContext::unchecked();
        assert_eq!(dir_size_checked(&dir.join("a"), &ctx), 0);
        assert_eq!(dir_size_checked(&dir.join("b"), &ctx), 0);
        let shared = ctx.take_findings().shared;
        let once = allocated(&dir.join("a/original"));
        assert_eq!(union_bytes([&shared[&dir.join("a")]]), (0, false));
        assert_eq!(union_bytes(shared.values()), (once, false));
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn checked_size_the_volume_cannot_explain_is_an_upper_bound() {
        use super::super::freed_size::Sharing;
        let dir = tempdir("upper-bound");
        write_file(&dir.join("a"), &[7u8; 10_000]);
        let ctx = ScanContext::unchecked();
        let size = freed_size(&dir, &ctx, || FreedBytes::with_query(|_| Sharing::Unknown));
        assert_eq!(size, allocated(&dir.join("a")));
        let findings = ctx.take_findings();
        assert!(findings.size_upper_bound.contains(&dir));
        assert!(findings.unreadable.is_empty());

        let size = freed_size(&dir, &ctx, || FreedBytes::with_query(|_| Sharing::Unshared));
        assert_eq!(size, allocated(&dir.join("a")));
        assert!(ctx.take_findings().size_upper_bound.is_empty());
        let _ = remove_recursive_safe(&dir);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn checked_size_needs_every_link_of_every_clone_inside() {
        let dir = tempdir("linked-clone");
        let item = dir.join("item");
        fs::create_dir(&item).unwrap();
        write_file(&item.join("original"), &[7u8; 300_000]);
        clone_file(&item.join("original"), &item.join("copy"));
        fs::hard_link(item.join("copy"), dir.join("outside")).unwrap();
        let ctx = ScanContext::unchecked();
        assert_eq!(
            dir_size_checked(&item, &ctx),
            0,
            "the outside link keeps a clone"
        );

        fs::hard_link(item.join("copy"), item.join("inside")).unwrap();
        fs::remove_file(dir.join("outside")).unwrap();
        let once = allocated(&item.join("original"));
        assert_eq!(dir_size_checked(&item, &ctx), once);
        let _ = remove_recursive_safe(&dir);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn checked_size_counts_only_the_unshared_blocks_of_an_edited_clone() {
        use std::io::{Seek, SeekFrom};
        let dir = tempdir("edited-clone");
        let item = dir.join("item");
        fs::create_dir(&item).unwrap();
        write_file(&dir.join("original"), &[7u8; 1 << 20]);
        clone_file(&dir.join("original"), &item.join("edited"));
        let mut file = fs::OpenOptions::new()
            .write(true)
            .open(item.join("edited"))
            .unwrap();
        file.seek(SeekFrom::Start(500_000)).unwrap();
        file.write_all(b"edited").unwrap();
        file.sync_all().unwrap();
        drop(file);

        let size = dir_size_checked(&item, &ScanContext::unchecked());
        assert!(size > 0, "the rewritten block is private");
        assert!(size < allocated(&item.join("edited")), "{size}");
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn walk_stops_when_cancelled_mid_walk() {
        use crate::clean::process::test_support::MockChecker;
        use std::sync::atomic::{AtomicBool, Ordering};
        let dir = tempdir("cancel");
        for i in 0..20 {
            fs::create_dir(dir.join(format!("d{i}"))).unwrap();
        }
        let flag = AtomicBool::new(false);
        let probe = MockChecker::none();
        let ctx = ScanContext::new(Some(&flag), &probe);
        let mut visited = 0;
        walk_with(&dir, &ctx, |_, _| {
            visited += 1;
            if visited == 3 {
                flag.store(true, Ordering::Release);
            }
            true
        });
        assert_eq!(visited, 3, "no entry is visited after cancellation");
        assert!(ctx.take_findings().roots.contains(&dir));
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn list_children_records_root_and_missing_root_is_silent() {
        let dir = tempdir("list");
        write_file(&dir.join("a"), b"a");
        let ctx = ScanContext::unchecked();
        assert_eq!(list_children(&dir, &ctx), vec![dir.join("a")]);
        assert!(list_children(&dir.join("missing"), &ctx).is_empty());
        let findings = ctx.take_findings();
        assert!(findings.roots.contains(&dir));
        assert!(findings.unreadable.is_empty());
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn fingerprint_detects_replacement_and_edits_but_not_dir_churn() {
        let dir = tempdir("fingerprint");
        let file = dir.join("f");
        write_file(&file, b"one");
        let before = fingerprint(&file).unwrap();
        assert_eq!(fingerprint(&file).unwrap(), before);
        write_file(&file, b"longer contents");
        assert_ne!(fingerprint(&file).unwrap(), before, "edited file");

        let sub = dir.join("sub");
        fs::create_dir(&sub).unwrap();
        let dir_before = fingerprint(&sub).unwrap();
        write_file(&sub.join("new"), b"x");
        assert_eq!(fingerprint(&sub).unwrap(), dir_before, "cache churn");
        // Created while `sub` still exists, so the inode cannot be reused.
        let moved = dir.join("other");
        fs::create_dir(&moved).unwrap();
        fs::remove_file(sub.join("new")).unwrap();
        fs::remove_dir(&sub).unwrap();
        fs::rename(&moved, &sub).unwrap();
        assert_ne!(fingerprint(&sub).unwrap(), dir_before, "replaced dir");

        let link = dir.join("link");
        std::os::unix::fs::symlink(&sub, &link).unwrap();
        assert_ne!(fingerprint(&link).unwrap(), fingerprint(&sub).unwrap());
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn walk_no_follow_skips_symlink_targets() {
        let outside = tempdir("walk-outside");
        write_file(&outside.join("hidden"), b"x");

        let inside = tempdir("walk-inside");
        write_file(&inside.join("a"), b"a");
        let link = inside.join("link");
        std::os::unix::fs::symlink(&outside, &link).unwrap();

        let walked = walk_no_follow(&inside);
        let names: Vec<String> = walked
            .iter()
            .map(|p| {
                p.file_name()
                    .map(|s| s.to_string_lossy().into_owned())
                    .unwrap_or_default()
            })
            .collect();
        assert!(names.iter().any(|n| n == "a"));
        assert!(names.iter().any(|n| n == "link"));
        assert!(!names.iter().any(|n| n == "hidden"));

        let _ = remove_recursive_safe(&inside);
        let _ = remove_recursive_safe(&outside);
    }
}
