use crate::{
    clean::freed_size::{sharing_of, Sharing},
    error::{Error, Result},
    progress::{report, ProgressCallback},
};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::{
    cmp::Reverse,
    collections::HashSet,
    fs, io,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Mutex,
    },
    time::SystemTime,
};

/// Most children a node keeps; the rest are summarized in `omitted_*`.
const MAX_CHILDREN: usize = 100;
/// Directories shallower than this (below the scan root's children) keep children; drill down by rescanning.
const RETAIN_DEPTH: usize = 1;
const MAX_DEPTH: usize = 64;
const MAX_SKIPPED: usize = 200;
/// Walk threads. Measured on a 3.1M-file tree: 4 threads match 12 in wall time at under half the kernel CPU.
const WALK_THREADS: usize = 4;
/// Nested work stealing stacks stolen directory walks on top of waiting ones, so workers get more than the default.
const WALK_STACK_BYTES: usize = 16 * 1024 * 1024;
/// On macOS the data volume is also reachable through firmlinks under `/`, with the same `st_dev`.
const DATA_VOLUME: &str = "/System/Volumes/Data";

/// One file or folder. `bytes` is the space it takes on disk (the blocks
/// allocated, not the length: a sparse disk image or a file not downloaded
/// yet counts what it holds), and always covers the whole subtree that could
/// be read, including children that are not retained in `children`. Blocks
/// that APFS clones share count once per scan (see [`Shared::file_bytes`]).
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpaceNode {
    pub name: String,
    pub path: String,
    pub bytes: u64,
    pub age_seconds: u64,
    pub is_directory: bool,
    pub children: Vec<SpaceNode>,
    /// Entries counted in `bytes` but left out of `children` (depth or size limit).
    pub omitted_count: u64,
    pub omitted_bytes: u64,
    /// Something at or below could not be read, so `bytes` is a lower bound.
    pub unreadable: bool,
    /// This folder, or one below it, was not walked because it is deeper than the depth limit,
    /// so `bytes` is a lower bound. Unlike `unreadable`, nothing failed.
    pub depth_limited: bool,
}
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpaceReport {
    pub root: SpaceNode,
    pub files_scanned: u64,
    /// First paths that could not be read; `skipped_count` is the full total.
    pub skipped_paths: Vec<String>,
    pub skipped_count: u64,
    /// Folders not walked because of the depth limit (see `depth_limited`).
    pub depth_limited_count: u64,
    /// Mount points on other volumes that were not entered; their bytes are not counted.
    pub other_volume_count: u64,
    /// Some size is a lower bound (see `unreadable` and `depth_limited`).
    pub incomplete: bool,
    /// Stopped early; the tree is partial and must not be presented as a result.
    pub cancelled: bool,
}

/// Reject symlinked ancestors as well as symlink roots: a safe leaf check alone is insufficient.
pub fn validate_path(path: &Path) -> Result<()> {
    if !path.is_absolute()
        || path
            .components()
            .any(|c| matches!(c, std::path::Component::ParentDir))
    {
        return Err(Error::InvalidInput(
            "Use an absolute path without '..'.".into(),
        ));
    }
    for ancestor in path.ancestors() {
        if fs::symlink_metadata(ancestor)?.file_type().is_symlink() {
            return Err(Error::InvalidInput(format!(
                "Symlinked path is not allowed: {}",
                ancestor.display()
            )));
        }
    }
    Ok(())
}

/// Scans `root` into a depth-limited size tree. Stops early once `cancel` is set.
///
/// A regular file with several hard links counts once per scan, and so do the blocks a family of
/// APFS clones shares: the first member met takes them, the others are listed at 0. Other volumes
/// are not entered (see [`is_other_volume`]).
pub fn scan(
    root: &Path,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> Result<SpaceReport> {
    scan_with(root, cancel, progress, MAX_DEPTH, WALK_THREADS)
}

/// `scan` whose root keeps every entry directly in it, largest first, instead of the largest
/// `MAX_CHILDREN`: for a caller that ranks the folders alone, which many large files would push out.
pub fn scan_every_entry(root: &Path, cancel: Option<&AtomicBool>) -> Result<SpaceReport> {
    let keep_all = |node: &mut SpaceNode| sort_by_size(node);
    scan_keeping(
        root,
        cancel,
        None,
        MAX_DEPTH,
        WALK_THREADS,
        sharing_of,
        keep_all,
    )
}

/// `scan` with its limits as arguments.
fn scan_with(
    root: &Path,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
    max_depth: usize,
    threads: usize,
) -> Result<SpaceReport> {
    scan_sharing(root, cancel, progress, max_depth, threads, sharing_of)
}

/// `scan_with` with how a file's blocks are shared; tests replace it.
fn scan_sharing(
    root: &Path,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
    max_depth: usize,
    threads: usize,
    sharing: fn(&Path) -> Sharing,
) -> Result<SpaceReport> {
    scan_keeping(root, cancel, progress, max_depth, threads, sharing, trim)
}

/// Runs the scan on its own `threads`-wide pool, so it never occupies Rayon's global pool.
/// `keep` picks which of the root's own entries stay listed.
fn scan_keeping(
    root: &Path,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
    max_depth: usize,
    threads: usize,
    sharing: fn(&Path) -> Sharing,
    keep: fn(&mut SpaceNode),
) -> Result<SpaceReport> {
    validate_path(root)?;
    let root_meta = fs::symlink_metadata(root)?;
    if !root_meta.is_dir() {
        return Err(Error::InvalidInput("Choose a directory to scan.".into()));
    }
    let counter = AtomicU64::new(0);
    let links = Mutex::new(HashSet::new());
    let families = Mutex::new(HashSet::new());
    let shared = Shared {
        counter: &counter,
        cancel,
        links: &links,
        families: &families,
        sharing,
        root,
        root_dev: device(&root_meta),
        max_depth,
    };
    let mut top = Walker::new(shared);
    let mut entries: Vec<PathBuf> = Vec::new();
    for entry in fs::read_dir(root)? {
        if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
            break;
        }
        match entry {
            Ok(entry) => entries.push(entry.path()),
            Err(_) => top.skip(root),
        }
    }
    report(
        progress,
        "space-lens",
        0,
        Some(entries.len() as u64),
        "Reading directory sizes",
    );
    // Every directory fans its subdirectories out over the pool. Recursion is bounded and never
    // follows symlinks.
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(threads)
        .stack_size(WALK_STACK_BYTES)
        .thread_name(|index| format!("space-lens-{index}"))
        .build()
        .map_err(|err| Error::Operation(format!("Could not start the scan workers: {err}")))?;
    let done = AtomicU64::new(0);
    let results: Vec<_> = pool.install(|| {
        entries
            .par_iter()
            .map(|path| {
                let mut walker = Walker::new(shared);
                let visit = walker.walk(path, 0);
                if !walker.cancelled() {
                    report(
                        progress,
                        "space-lens",
                        done.fetch_add(1, Ordering::Relaxed) + 1,
                        Some(entries.len() as u64),
                        &path.display().to_string(),
                    );
                }
                (visit, walker)
            })
            .collect()
    });
    let mut root_node = new_node(root, &root_meta);
    root_node.age_seconds = 0;
    for (visit, walker) in results {
        match visit {
            Visit::Node(child) => absorb(&mut root_node, child, true),
            Visit::Summary(_) | Visit::Ignored => {}
            Visit::Failed => root_node.unreadable = true,
        }
        top.merge(walker);
    }
    root_node.unreadable |= top.skipped_count > 0;
    keep(&mut root_node);
    Ok(SpaceReport {
        incomplete: root_node.unreadable || root_node.depth_limited || top.incomplete,
        root: root_node,
        files_scanned: counter.load(Ordering::Relaxed),
        skipped_paths: top.skipped,
        skipped_count: top.skipped_count,
        depth_limited_count: top.depth_limited_count,
        other_volume_count: top.other_volume_count,
        cancelled: cancel.is_some_and(|flag| flag.load(Ordering::Acquire)),
    })
}

enum Visit {
    Node(SpaceNode),
    /// Totals for an entry below `RETAIN_DEPTH` that the parent folds into `omitted_*`.
    Summary(Summary),
    /// Symlink or special file: intentionally not counted.
    Ignored,
    /// Metadata could not be read: the parent's size is a lower bound.
    Failed,
}

#[derive(Default, Clone, Copy)]
struct Summary {
    bytes: u64,
    unreadable: bool,
    depth_limited: bool,
}

impl Summary {
    fn absorb(&mut self, other: Summary) {
        self.bytes = self.bytes.saturating_add(other.bytes);
        self.unreadable |= other.unreadable;
        self.depth_limited |= other.depth_limited;
    }
}

/// Read-only state shared by every parallel branch of one scan.
#[derive(Clone, Copy)]
struct Shared<'a> {
    counter: &'a AtomicU64,
    cancel: Option<&'a AtomicBool>,
    /// `(dev, ino)` of multi-link files already counted in this scan.
    links: &'a Mutex<HashSet<(u64, u64)>>,
    /// `(dev, clone ID)` of APFS clone families whose blocks are already counted in this scan.
    families: &'a Mutex<HashSet<(u64, u64)>>,
    sharing: fn(&Path) -> Sharing,
    root: &'a Path,
    root_dev: u64,
    max_depth: usize,
}

impl Shared<'_> {
    /// The bytes the file at `path` adds to this scan, by the rule the disk breakdown uses: a full
    /// clone counts its blocks for the first member of its family met and 0 for the rest, a partly
    /// shared file counts what is its own, and anything else its allocated blocks. A family with
    /// members outside the scan still counts here, because this folder does hold those blocks.
    fn file_bytes(&self, path: &Path, meta: &fs::Metadata) -> u64 {
        let allocated = allocated(meta);
        if allocated == 0 {
            // Nothing to share, so the volume need not be asked.
            return 0;
        }
        match (self.sharing)(path) {
            Sharing::Clone { id, .. } => {
                let mut seen = self.families.lock().unwrap_or_else(|e| e.into_inner());
                if seen.insert((device(meta), id)) {
                    allocated
                } else {
                    0
                }
            }
            Sharing::Partial { private } => private.min(allocated),
            Sharing::Unshared | Sharing::Unknown => allocated,
        }
    }
}

/// Walks one subtree and tallies what it met; the tallies of parallel subtrees are merged in order.
struct Walker<'a> {
    shared: Shared<'a>,
    skipped: Vec<String>,
    skipped_count: u64,
    depth_limited_count: u64,
    other_volume_count: u64,
    incomplete: bool,
}

impl<'a> Walker<'a> {
    fn new(shared: Shared<'a>) -> Self {
        Self {
            shared,
            skipped: Vec::new(),
            skipped_count: 0,
            depth_limited_count: 0,
            other_volume_count: 0,
            incomplete: false,
        }
    }

    fn merge(&mut self, other: Walker<'_>) {
        self.skipped_count += other.skipped_count;
        let room = MAX_SKIPPED.saturating_sub(self.skipped.len());
        self.skipped.extend(other.skipped.into_iter().take(room));
        self.depth_limited_count += other.depth_limited_count;
        self.other_volume_count += other.other_volume_count;
        self.incomplete |= other.incomplete;
    }

    fn cancelled(&self) -> bool {
        self.shared
            .cancel
            .is_some_and(|flag| flag.load(Ordering::Acquire))
    }

    fn skip(&mut self, path: &Path) {
        self.incomplete = true;
        self.skipped_count += 1;
        if self.skipped.len() < MAX_SKIPPED {
            self.skipped.push(path.display().to_string());
        }
    }

    /// The metadata of a file or folder to count, or how the visit ends: a
    /// cancelled walk, a failed read, a symlink or another kind of entry.
    #[inline]
    fn admit(&mut self, path: &Path) -> std::result::Result<fs::Metadata, Visit> {
        if self.cancelled() {
            return Err(Visit::Ignored);
        }
        let meta = match fs::symlink_metadata(path) {
            Ok(meta) => meta,
            Err(err) => return Err(self.stat_failed(path, &err)),
        };
        if meta.file_type().is_symlink() || !(meta.is_file() || meta.is_dir()) {
            return Err(Visit::Ignored);
        }
        if path.file_name().is_none() {
            return Err(Visit::Ignored);
        }
        Ok(meta)
    }

    fn walk(&mut self, path: &Path, depth: usize) -> Visit {
        if depth > RETAIN_DEPTH {
            return self.walk_summary(path, depth);
        }
        let meta = match self.admit(path) {
            Ok(meta) => meta,
            Err(visit) => return visit,
        };
        if meta.is_file() {
            return self.walk_file(path, &meta);
        }
        if is_other_volume(self.shared.root, self.shared.root_dev, path, device(&meta)) {
            self.other_volume_count += 1;
            return Visit::Ignored;
        }
        self.walk_dir(path, &meta, depth)
    }

    /// Lightweight walk for entries deeper than `RETAIN_DEPTH`: avoids allocating
    /// `SpaceNode` (`name`, `path`) and calling `SystemTime::now()` for entries
    /// whose metadata is immediately discarded.
    fn walk_summary(&mut self, path: &Path, depth: usize) -> Visit {
        let meta = match self.admit(path) {
            Ok(meta) => meta,
            Err(visit) => return visit,
        };
        if meta.is_file() {
            if let Some(id) = shared_link_id(&meta) {
                let mut seen = self.shared.links.lock().unwrap_or_else(|e| e.into_inner());
                if !seen.insert(id) {
                    return Visit::Ignored;
                }
            }
            self.shared.counter.fetch_add(1, Ordering::Relaxed);
            return Visit::Summary(Summary {
                bytes: self.shared.file_bytes(path, &meta),
                unreadable: false,
                depth_limited: false,
            });
        }
        if is_other_volume(self.shared.root, self.shared.root_dev, path, device(&meta)) {
            self.other_volume_count += 1;
            return Visit::Ignored;
        }
        self.walk_dir_summary(path, depth)
    }

    fn walk_dir_summary(&mut self, path: &Path, depth: usize) -> Visit {
        let mut summary = Summary::default();
        if depth >= self.shared.max_depth {
            summary.depth_limited = true;
            self.depth_limited_count += 1;
            self.incomplete = true;
            return Visit::Summary(summary);
        }
        let entries = match fs::read_dir(path) {
            Ok(entries) => entries,
            Err(_) => {
                summary.unreadable = true;
                self.skip(path);
                return Visit::Summary(summary);
            }
        };
        let mut subdirs: Vec<PathBuf> = Vec::new();
        for entry in entries {
            if self.cancelled() {
                break;
            }
            let Ok(entry) = entry else {
                summary.unreadable = true;
                self.skip(path);
                continue;
            };
            if entry.file_type().is_ok_and(|kind| kind.is_dir()) {
                subdirs.push(entry.path());
                continue;
            }
            match self.walk_summary(&entry.path(), depth + 1) {
                Visit::Summary(child) => summary.absorb(child),
                Visit::Failed => summary.unreadable = true,
                Visit::Ignored | Visit::Node(_) => {}
            }
        }
        if self.cancelled() {
            return Visit::Summary(summary);
        }
        match subdirs.len() {
            0 => {}
            1 => match self.walk_summary(&subdirs[0], depth + 1) {
                Visit::Summary(child) => summary.absorb(child),
                Visit::Failed => summary.unreadable = true,
                Visit::Ignored | Visit::Node(_) => {}
            },
            _ => {
                let shared = self.shared;
                let results: Vec<_> = subdirs
                    .par_iter()
                    .map(|dir| {
                        let mut walker = Walker::new(shared);
                        let visit = walker.walk_summary(dir, depth + 1);
                        (visit, walker)
                    })
                    .collect();
                for (visit, walker) in results {
                    match visit {
                        Visit::Summary(child) => summary.absorb(child),
                        Visit::Failed => summary.unreadable = true,
                        Visit::Ignored | Visit::Node(_) => {}
                    }
                    self.merge(walker);
                }
            }
        }
        Visit::Summary(summary)
    }

    /// A vanished entry is not an error; anything else makes the parent a lower bound.
    fn stat_failed(&mut self, path: &Path, err: &io::Error) -> Visit {
        if err.kind() == io::ErrorKind::NotFound {
            return Visit::Ignored;
        }
        self.skip(path);
        Visit::Failed
    }

    fn walk_file(&mut self, path: &Path, meta: &fs::Metadata) -> Visit {
        if let Some(id) = shared_link_id(meta) {
            let mut seen = self.shared.links.lock().unwrap_or_else(|e| e.into_inner());
            if !seen.insert(id) {
                return Visit::Ignored;
            }
        }
        let mut node = new_node(path, meta);
        self.shared.counter.fetch_add(1, Ordering::Relaxed);
        node.bytes = self.shared.file_bytes(path, meta);
        Visit::Node(node)
    }

    fn walk_dir(&mut self, path: &Path, meta: &fs::Metadata, depth: usize) -> Visit {
        let mut node = new_node(path, meta);
        if depth >= self.shared.max_depth {
            node.depth_limited = true;
            self.depth_limited_count += 1;
            self.incomplete = true;
            return Visit::Node(node);
        }
        match fs::read_dir(path) {
            Ok(entries) => self.walk_entries(&mut node, path, entries, depth),
            Err(_) => self.mark_unreadable(&mut node, path),
        }
        trim(&mut node);
        Visit::Node(node)
    }

    fn walk_entries(
        &mut self,
        node: &mut SpaceNode,
        path: &Path,
        entries: impl Iterator<Item = io::Result<fs::DirEntry>>,
        depth: usize,
    ) {
        // Files are counted as they are read, so a flat directory of millions of files streams
        // through `trim` instead of piling up as nodes. Subdirectories wait and are walked in
        // parallel: work stealing keeps the pool busy however lopsided the tree is.
        let mut subdirs: Vec<PathBuf> = Vec::new();
        for entry in entries {
            // Do not drain a large directory or construct paths after cancellation.
            if self.cancelled() {
                break;
            }
            let Ok(entry) = entry else {
                self.mark_unreadable(node, path);
                continue;
            };
            if entry.file_type().is_ok_and(|kind| kind.is_dir()) {
                subdirs.push(entry.path());
                continue;
            }
            let visit = self.walk(&entry.path(), depth + 1);
            take(node, visit, depth);
        }
        if self.cancelled() {
            return;
        }
        match subdirs.len() {
            0 => {}
            1 => {
                let visit = self.walk(&subdirs[0], depth + 1);
                take(node, visit, depth);
            }
            _ => {
                let shared = self.shared;
                // An indexed collect keeps the listing order, so results do not depend on which thread wins.
                let results: Vec<_> = subdirs
                    .par_iter()
                    .map(|dir| {
                        let mut walker = Walker::new(shared);
                        let visit = walker.walk(dir, depth + 1);
                        (visit, walker)
                    })
                    .collect();
                for (visit, walker) in results {
                    take(node, visit, depth);
                    self.merge(walker);
                }
            }
        }
    }

    /// Records a lower-bound size and lists the path as skipped.
    fn mark_unreadable(&mut self, node: &mut SpaceNode, path: &Path) {
        node.unreadable = true;
        self.skip(path);
    }
}

fn new_node(path: &Path, meta: &fs::Metadata) -> SpaceNode {
    SpaceNode {
        name: path
            .file_name()
            .map(|s| s.to_string_lossy().into_owned())
            .unwrap_or_else(|| path.display().to_string()),
        path: path.display().to_string(),
        bytes: 0,
        age_seconds: meta
            .modified()
            .ok()
            .and_then(|t| SystemTime::now().duration_since(t).ok())
            .map(|d| d.as_secs())
            .unwrap_or(0),
        is_directory: meta.is_dir(),
        children: Vec::new(),
        omitted_count: 0,
        omitted_bytes: 0,
        unreadable: false,
        depth_limited: false,
    }
}

/// True for a directory on another volume than the scan root. The device check alone is not
/// enough for `/`: on macOS `/System/Volumes/Data` has the same device, so it is named explicitly.
fn is_other_volume(root: &Path, root_dev: u64, path: &Path, dev: u64) -> bool {
    // Any root that reaches the data volume is an ancestor of it (`/`, `/System`, ...).
    let data = Path::new(DATA_VOLUME);
    dev != root_dev || (path == data && root != data)
}

/// `(dev, ino)` of a regular file with more than one hard link; `None` when it needs no dedup.
#[cfg(unix)]
fn shared_link_id(meta: &fs::Metadata) -> Option<(u64, u64)> {
    use std::os::unix::fs::MetadataExt;
    (meta.nlink() > 1).then(|| (meta.dev(), meta.ino()))
}

#[cfg(not(unix))]
fn shared_link_id(_: &fs::Metadata) -> Option<(u64, u64)> {
    None
}

#[cfg(unix)]
fn device(meta: &fs::Metadata) -> u64 {
    use std::os::unix::fs::MetadataExt;
    meta.dev()
}

#[cfg(not(unix))]
fn device(_: &fs::Metadata) -> u64 {
    0
}

/// The space a file takes on disk: its allocated blocks, not its length.
#[cfg(unix)]
pub(crate) fn allocated(meta: &fs::Metadata) -> u64 {
    use std::os::unix::fs::MetadataExt;
    meta.blocks().saturating_mul(512)
}

#[cfg(not(unix))]
pub(crate) fn allocated(meta: &fs::Metadata) -> u64 {
    meta.len()
}

/// Folds one child's outcome into `node` (a directory at `depth`), trimming once it holds twice the cap.
fn take(node: &mut SpaceNode, visit: Visit, depth: usize) {
    match visit {
        Visit::Node(child) => {
            absorb(node, child, depth < RETAIN_DEPTH);
            if node.children.len() >= MAX_CHILDREN * 2 {
                trim(node);
            }
        }
        Visit::Summary(child) => {
            node.bytes = node.bytes.saturating_add(child.bytes);
            node.unreadable |= child.unreadable;
            node.depth_limited |= child.depth_limited;
            node.omitted_count += 1;
            node.omitted_bytes = node.omitted_bytes.saturating_add(child.bytes);
        }
        Visit::Failed => node.unreadable = true,
        Visit::Ignored => {}
    }
}

/// Adds `child` to `node`'s totals; keeps it as a child only when `retain`, else records it as omitted.
fn absorb(node: &mut SpaceNode, child: SpaceNode, retain: bool) {
    node.bytes = node.bytes.saturating_add(child.bytes);
    node.unreadable |= child.unreadable;
    node.depth_limited |= child.depth_limited;
    if retain {
        node.children.push(child);
    } else {
        node.omitted_count += 1;
        node.omitted_bytes = node.omitted_bytes.saturating_add(child.bytes);
    }
}

fn sort_by_size(node: &mut SpaceNode) {
    node.children.sort_by_key(|child| Reverse(child.bytes));
}

/// Keeps the largest `MAX_CHILDREN` children and moves the rest into the omitted summary.
fn trim(node: &mut SpaceNode) {
    sort_by_size(node);
    if node.children.len() > MAX_CHILDREN {
        for child in node.children.drain(MAX_CHILDREN..) {
            node.omitted_count += 1;
            node.omitted_bytes = node.omitted_bytes.saturating_add(child.bytes);
        }
    }
}

#[cfg(test)]
mod tests;
