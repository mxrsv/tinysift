//! Symlink-safe filesystem helpers.
//!
//! Uninstall's `dir_size` follows symlinks via `is_dir()` — we explicitly do
//! NOT do that here. Every metadata read uses `symlink_metadata`, walks never
//! descend into symlinked directories, and removal never calls
//! `fs::remove_dir_all`.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Condvar, Mutex, MutexGuard};
use std::thread::{Scope, ScopedJoinHandle};
use std::time::{Duration, SystemTime};

use serde::{Deserialize, Serialize};

use super::freed_size::FreedBytes;
use super::large_files::discovery::is_dataless;
use super::list_folder::{list_folder, Buffer, Entry, SeenFile};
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
/// A folder kept only in iCloud is left out, as listing it would download it,
/// and so is one on another volume (a disk or a share mounted in the home).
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
    let device = fs::symlink_metadata(dir).map(|meta| meta.dev()).ok();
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
            Ok(kind) if kind.is_dir() => match fs::symlink_metadata(entry.path()) {
                Ok(meta) if is_dataless(&meta) || Some(meta.dev()) != device => continue,
                meta => meta.map(|m| m.file_type()),
            },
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

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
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

/// A fingerprint without its device number, which a restart may change: what
/// [`put_back`](super::put_back) keeps on disk beside the volume's UUID.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct StoredFingerprint {
    inode: u64,
    kind: FileKind,
    contents: Option<(u64, Option<StoredTime>)>,
}

/// Whole seconds since 1970, rounded down, and the nanoseconds after them. serde's own
/// `SystemTime` refuses a date before 1970, which old archives do hold.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct StoredTime(i64, u32);

impl StoredTime {
    pub(crate) fn of(time: SystemTime) -> Self {
        match time.duration_since(SystemTime::UNIX_EPOCH) {
            Ok(after) => Self(after.as_secs() as i64, after.subsec_nanos()),
            Err(error) => {
                let before = error.duration();
                match (-(before.as_secs() as i64), before.subsec_nanos()) {
                    (seconds, 0) => Self(seconds, 0),
                    (seconds, nanos) => Self(seconds - 1, 1_000_000_000 - nanos),
                }
            }
        }
    }

    fn time(self) -> Option<SystemTime> {
        let whole = Duration::from_secs(self.0.unsigned_abs());
        let second = match self.0 < 0 {
            true => SystemTime::UNIX_EPOCH.checked_sub(whole),
            false => SystemTime::UNIX_EPOCH.checked_add(whole),
        }?;
        second.checked_add(Duration::from_nanos(self.1.into()))
    }
}

impl StoredFingerprint {
    pub(crate) fn on_device(&self, device: u64) -> PathFingerprint {
        PathFingerprint {
            device,
            inode: self.inode,
            kind: self.kind,
            contents: self
                .contents
                .map(|(length, changed)| (length, changed.and_then(StoredTime::time))),
        }
    }
}

impl PathFingerprint {
    pub(crate) fn stored(&self) -> StoredFingerprint {
        StoredFingerprint {
            inode: self.inode,
            kind: self.kind,
            contents: self
                .contents
                .map(|(length, changed)| (length, changed.map(StoredTime::of))),
        }
    }

    /// A regular file, whose length and mtime this fingerprint also holds.
    pub fn is_file(&self) -> bool {
        self.kind == FileKind::File
    }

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
        |total, _, file| *total = total.saturating_add(file.allocated),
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

/// Sizes `paths` on the calling thread and the free [`Helper`] threads, and
/// folds each one's findings into `ctx` in the order of `paths`.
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
        |(freed, newest), path, file| {
            freed.add_file(path, file);
            *newest = (*newest).max(Some(file.mtime));
        },
        |(freed, newest), (more, later)| {
            freed.merge(more);
            *newest = (*newest).max(later);
        },
    );
    (finish_freed(root, ctx, freed), newest)
}

/// Threads that may still join the ones that ask for sizes, over every scan at
/// once. Three beside the caller: eight threads were no faster than four on an
/// M4 Pro (82,000 files).
static HELPERS: AtomicUsize = AtomicUsize::new(3);

/// Leave to run one helping thread, given back when dropped.
struct Helper;

impl Helper {
    fn take() -> Option<Self> {
        let mut free = HELPERS.load(Ordering::Acquire);
        while free > 0 {
            let taken =
                HELPERS.compare_exchange_weak(free, free - 1, Ordering::AcqRel, Ordering::Acquire);
            match taken {
                Ok(_) => return Some(Self),
                Err(now) => free = now,
            }
        }
        None
    }

    /// Runs `work` beside the caller; `None` when every helper is busy or the
    /// thread could not start, and the caller goes on alone.
    fn start<'scope, T: Send + 'scope>(
        scope: &'scope Scope<'scope, '_>,
        work: impl FnOnce() -> T + Send + 'scope,
    ) -> Option<ScopedJoinHandle<'scope, T>> {
        let helper = Self::take()?;
        std::thread::Builder::new()
            .name("tiny-clean-size".into())
            .spawn_scoped(scope, move || {
                let _helper = helper;
                work()
            })
            .ok()
    }
}

impl Drop for Helper {
    fn drop(&mut self) {
        HELPERS.fetch_add(1, Ordering::AcqRel);
    }
}

fn joined<T>(helper: ScopedJoinHandle<'_, T>) -> T {
    helper
        .join()
        .unwrap_or_else(|panic| std::panic::resume_unwind(panic))
}

/// `size_all_checked` with another `measure` of each path.
pub(crate) fn size_all_with<T: Send>(
    paths: &[&Path],
    ctx: &ScanContext<'_>,
    measure: fn(&Path, &ScanContext<'_>) -> T,
) -> Vec<T> {
    let cancel = ctx.cancel_flag();
    let next = AtomicUsize::new(0);
    // Sizes the paths nobody took yet, calling `before` ahead of each.
    let size_rest = |before: &mut dyn FnMut()| {
        let mut sized = Vec::new();
        loop {
            before();
            let index = next.fetch_add(1, Ordering::Relaxed);
            let Some(path) = paths.get(index) else {
                return sized;
            };
            let worker = ScanContext::worker(cancel);
            let measured = measure(path, &worker);
            sized.push((index, measured, worker.take_findings()));
        }
    };
    let mut sized = std::thread::scope(|scope| {
        let mut helpers = Vec::new();
        let mut sized = size_rest(&mut || {
            // One path stays for this thread; helpers join as they come free.
            while next.load(Ordering::Relaxed) + 1 < paths.len() {
                match Helper::start(scope, || size_rest(&mut || ())) {
                    Some(helper) => helpers.push(helper),
                    None => break,
                }
            }
        });
        sized.extend(helpers.into_iter().flat_map(joined));
        sized
    });
    sized.sort_by_key(|(index, ..)| *index);
    sized
        .into_iter()
        .map(|(_, measured, findings)| {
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
/// entered, as no deletion (`remove_recursive_one_device`,
/// `remove_recursive_one_device_each`) enters one, so no size counts bytes
/// they leave; a mount point shows the mounted volume's device to `lstat`.
///
/// Folders are read by the calling thread and, once enough of them wait, by
/// free [`Helper`] threads. Each thread's files go to an accumulator of its
/// own made by `start`, and `merge` joins them, so `merge` must give the same
/// result in any order. What cannot be read is recorded in `ctx` under `root`,
/// as one serial walk would record it. Once `ctx` is cancelled the result
/// covers only part of `root`.
pub(crate) fn fold_files<A: Send>(
    root: &Path,
    ctx: &ScanContext<'_>,
    start: impl Fn() -> A + Sync,
    file: impl Fn(&mut A, &Path, &SeenFile) + Sync,
    merge: impl Fn(&mut A, A),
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
        file(&mut all, root, &SeenFile::from(&meta));
    } else if ft.is_dir() {
        let walk = FoldWalk {
            root,
            device: meta.dev(),
            cancel: ctx.cancel_flag(),
            start,
            file,
        };
        let (found, findings) = walk.run(merge);
        ctx.absorb(findings);
        return found;
    }
    all
}

/// How many folders must wait before another thread is worth its start.
const FOLDERS_WORTH_A_HELPER: usize = 8;

struct FoldWalk<'a, S, F> {
    root: &'a Path,
    /// Only folders on this device are entered.
    device: u64,
    cancel: Option<&'a AtomicBool>,
    start: S,
    file: F,
}

/// What a walk recorded at each folder that has findings, by its place.
type Noted = Vec<(Vec<u32>, ScanFindings)>;

impl<S, F> FoldWalk<'_, S, F> {
    /// The walk keeps its own list of folders to read, never a stack frame per
    /// folder: the app calls from threads with small stacks, and a thread that
    /// takes on other folders while it waits (as Rayon's do) nests a frame for
    /// each, without a bound.
    fn run<A: Send>(&self, merge: impl Fn(&mut A, A)) -> (A, ScanFindings)
    where
        S: Fn() -> A + Sync,
        F: Fn(&mut A, &Path, &SeenFile) + Sync,
    {
        let folders = Folders::from(self.root);
        let (found, mut noted) = std::thread::scope(|scope| {
            let mut helpers = Vec::new();
            let (mut found, mut noted) = self.read_waiting(&folders, &mut |waiting| {
                if waiting >= FOLDERS_WORTH_A_HELPER {
                    helpers.extend(Helper::start(scope, || {
                        self.read_waiting(&folders, &mut |_| ())
                    }));
                }
            });
            for (more, theirs) in helpers.into_iter().map(joined) {
                merge(&mut found, more);
                noted.extend(theirs);
            }
            (found, noted)
        });
        // In the listings' order, so the first error stays the same.
        noted.sort_by(|(a, _), (b, _)| a.cmp(b));
        let mut findings = ScanFindings::default();
        for (_, theirs) in noted {
            findings.absorb(theirs);
        }
        (found, findings)
    }

    /// Reads folders until none waits and none is being read. `before` hears
    /// how many wait each time one is taken.
    fn read_waiting<A>(&self, folders: &Folders, before: &mut dyn FnMut(usize)) -> (A, Noted)
    where
        S: Fn() -> A,
        F: Fn(&mut A, &Path, &SeenFile),
    {
        let mut found = (self.start)();
        let mut noted = Noted::new();
        let mut buffer = Buffer::default();
        while let Some((mut reading, waiting)) = folders.next() {
            before(waiting);
            let ctx = ScanContext::worker(self.cancel);
            let deeper = self.read(&reading.folder.path, &ctx, &mut buffer, &mut found);
            reading.found(deeper);
            let findings = ctx.take_findings();
            if findings != ScanFindings::default() {
                noted.push((reading.folder.place.clone(), findings));
            }
        }
        (found, noted)
    }

    /// Gives `file` the files in `dir` itself and returns the folders to
    /// enter, in the listing's order: none once cancelled.
    fn read<A>(
        &self,
        dir: &Path,
        ctx: &ScanContext<'_>,
        buffer: &mut Buffer,
        found: &mut A,
    ) -> Vec<PathBuf>
    where
        F: Fn(&mut A, &Path, &SeenFile),
    {
        let mut folders = Vec::new();
        if ctx.is_cancelled() {
            return folders;
        }
        for (path, entry) in list_folder(self.root, dir, self.device, ctx, buffer) {
            if ctx.is_cancelled() {
                return Vec::new();
            }
            match entry {
                Entry::File(file) => (self.file)(found, &path, &file),
                Entry::Folder { dev } if dev == self.device => folders.push(path),
                Entry::Folder { .. } | Entry::Other => {}
            }
        }
        folders
    }
}

struct Folder {
    path: PathBuf,
    /// Its index in its parent's listing, after its parent's place.
    place: Vec<u32>,
}

/// The folders of one walk that its threads share.
struct Folders {
    state: Mutex<FoldersState>,
    changed: Condvar,
}

struct FoldersState {
    waiting: Vec<Folder>,
    /// How many are being read, each of which may add more.
    reading: usize,
}

impl Folders {
    fn from(root: &Path) -> Self {
        Self {
            state: Mutex::new(FoldersState {
                waiting: vec![Folder {
                    path: root.to_path_buf(),
                    place: Vec::new(),
                }],
                reading: 0,
            }),
            changed: Condvar::new(),
        }
    }

    fn state(&self) -> MutexGuard<'_, FoldersState> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// The next folder and how many still wait, once there is one; `None`
    /// when the walk is over.
    fn next(&self) -> Option<(Reading<'_>, usize)> {
        let mut state = self.state();
        loop {
            if let Some(folder) = state.waiting.pop() {
                state.reading += 1;
                let reading = Reading {
                    folders: self,
                    folder,
                    deeper: Vec::new(),
                };
                return Some((reading, state.waiting.len()));
            }
            if state.reading == 0 {
                return None;
            }
            state = self.changed.wait(state).unwrap_or_else(|e| e.into_inner());
        }
    }
}

/// A folder being read. Dropping it hands over the folders found in it, also
/// when the read panicked, so no other thread waits for it forever.
struct Reading<'a> {
    folders: &'a Folders,
    folder: Folder,
    deeper: Vec<Folder>,
}

impl Reading<'_> {
    fn found(&mut self, deeper: Vec<PathBuf>) {
        let place = &self.folder.place;
        let folder = |(index, path)| Folder {
            path,
            place: place.iter().copied().chain([index]).collect(),
        };
        self.deeper = (0..).zip(deeper).map(folder).collect();
    }
}

impl Drop for Reading<'_> {
    fn drop(&mut self) {
        let mut state = self.folders.state();
        // The last one is taken first.
        state.waiting.extend(self.deeper.drain(..).rev());
        state.reading -= 1;
        drop(state);
        self.folders.changed.notify_all();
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
/// Clean's permanent deletion only, in the app and `sift clean`; uninstall
/// stops at the first failure.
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
            freed.add_file(path, &meta.into());
        });
        let bytes = finish_freed(&dir, &serial_ctx, freed);

        let mut seen = fold_files(
            &dir,
            &ScanContext::unchecked(),
            Vec::new,
            |seen: &mut Vec<PathBuf>, path, _| seen.push(path.to_path_buf()),
            |seen, more| seen.extend(more),
        );
        let ctx = ScanContext::unchecked();
        let size = dir_size_checked(&dir, &ctx);
        let findings = ctx.take_findings();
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
                file: |seen: &mut Vec<PathBuf>, path: &Path, _: &SeenFile| {
                    seen.push(path.strip_prefix(&dir).unwrap().to_path_buf())
                },
            };
            let mut seen = walk.run(|seen, more| seen.extend(more)).0;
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

    /// No thread stacks one folder's read on another's: a walk that did
    /// overflowed 16 MB on a large folder. Each file notes where its thread's
    /// stack is, and one thread's places stay close together, at every depth.
    #[test]
    fn a_walk_keeps_the_same_stack_depth_however_many_folders() {
        let dir = tempdir("fold-depth");
        for a in 0..20 {
            for b in 0..20 {
                for c in 0..5 {
                    let folder = dir.join(format!("{a}/{b}/{c}"));
                    fs::create_dir_all(&folder).unwrap();
                    write_file(&folder.join("file"), b"x");
                }
                write_file(&dir.join(format!("{a}/{b}/file")), b"x");
            }
            write_file(&dir.join(format!("{a}/file")), b"x");
        }
        type Depths = std::collections::HashMap<std::thread::ThreadId, (usize, usize)>;
        let widen = |depths: &mut Depths, thread, (low, high)| {
            let (lowest, highest) = depths.entry(thread).or_insert((low, high));
            *lowest = low.min(*lowest);
            *highest = high.max(*highest);
        };
        for _ in 0..5 {
            let depths = fold_files(
                &dir,
                &ScanContext::unchecked(),
                Depths::new,
                |depths, _, _| {
                    let here = 0u8;
                    let at = std::hint::black_box(&raw const here) as usize;
                    widen(depths, std::thread::current().id(), (at, at));
                },
                |depths, more| {
                    for (thread, range) in more {
                        widen(depths, thread, range);
                    }
                },
            );
            let spread = depths.values().map(|(low, high)| high - low).max();
            assert!(spread.unwrap() < 4096, "{depths:?}");
        }
        let _ = remove_recursive_safe(&dir);
    }

    /// The calling thread needs no more stack for a deep tree or for many
    /// folders (a GCD worker has 512 KB).
    #[test]
    fn a_walk_on_a_small_stack_survives_a_deep_and_wide_tree() {
        let dir = tempdir("fold-stack");
        for a in 0..40 {
            for b in 0..40 {
                fs::create_dir_all(dir.join(format!("wide/{a}/{b}"))).unwrap();
            }
        }
        let mut deep = dir.clone();
        for _ in 0..200 {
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
                fold_files(
                    &root,
                    &ScanContext::unchecked(),
                    Vec::new,
                    |seen: &mut Vec<PathBuf>, path, _| seen.push(path.to_path_buf()),
                    |seen, more| seen.extend(more),
                )
            });
        let mut alone = alone.unwrap().join().unwrap();
        serial.sort();
        alone.sort();
        assert_eq!(alone, serial);
        let _ = remove_recursive_safe(&dir);
    }

    /// The threads that read `dir`'s files.
    fn readers(dir: &Path) -> std::collections::HashSet<std::thread::ThreadId> {
        fold_files(
            dir,
            &ScanContext::unchecked(),
            Default::default,
            |threads: &mut std::collections::HashSet<_>, _, _| {
                std::thread::sleep(std::time::Duration::from_micros(200));
                threads.insert(std::thread::current().id());
            },
            |threads, more| threads.extend(more),
        )
    }

    /// While another scan has every helper, a walk still starts at once on its
    /// own thread, and it gets help again once they are given back.
    #[test]
    fn a_walk_never_waits_for_a_busy_helper() {
        let dir = tempdir("fold-busy");
        for folder in 0..64 {
            fs::create_dir(dir.join(folder.to_string())).unwrap();
            write_file(&dir.join(format!("{folder}/file")), b"hello");
        }
        let alone = [std::thread::current().id()].into();
        // Other tests' walks have helpers for a moment.
        let mut held = Vec::new();
        while held.len() < 3 {
            match Helper::take() {
                Some(helper) => held.push(helper),
                None => std::thread::yield_now(),
            }
        }
        assert!(Helper::take().is_none(), "three helpers over all scans");
        for _ in 0..3 {
            assert_eq!(readers(&dir), alone);
        }
        drop(held);
        assert!((0..1000).any(|_| readers(&dir).len() > 1), "helped again");
        let _ = remove_recursive_safe(&dir);
    }

    /// A panic in one thread's read ends the walk instead of leaving the
    /// others waiting for the folder it had.
    #[test]
    fn a_panic_in_a_walk_reaches_the_caller() {
        let dir = tempdir("fold-panic");
        for folder in 0..64 {
            fs::create_dir(dir.join(folder.to_string())).unwrap();
            write_file(&dir.join(format!("{folder}/file")), b"hello");
        }
        let walked = std::panic::catch_unwind(|| {
            fold_files(
                &dir,
                &ScanContext::unchecked(),
                || (),
                |_, path, _| assert!(!path.ends_with("40/file"), "the test's panic"),
                |_, _| (),
            )
        });
        assert!(walked.is_err());
        let _ = remove_recursive_safe(&dir);
    }

    #[test]
    fn a_list_is_sized_in_its_order_with_and_without_helpers() {
        let dir = tempdir("list-order");
        let paths: Vec<PathBuf> = (0..50).map(|i| dir.join(i.to_string())).collect();
        for (i, path) in paths.iter().enumerate() {
            fs::create_dir(path).unwrap();
            write_file(&path.join("file"), &vec![1u8; 4096 * (i + 1)]);
        }
        let paths: Vec<&Path> = paths.iter().map(PathBuf::as_path).collect();
        let ctx = ScanContext::unchecked();
        let one_by_one: Vec<u64> = paths.iter().map(|p| dir_size_checked(p, &ctx)).collect();
        assert_eq!(size_all_checked(&paths, &ctx), one_by_one);
        assert_eq!(size_all_checked(&paths[..1], &ctx), one_by_one[..1]);
        assert!(size_all_checked(&[], &ctx).is_empty());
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
