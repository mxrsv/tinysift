//! Groups 3 and 4 of Large Files (GR1, LV-L6), with the group 1 and group 5
//! items the same walk meets: one read-only walk of the user's home,
//! metadata only, nothing hashed. A file of a kind group 3 holds (video,
//! audio, disk image, archive, database dump, AI model) is "May be your
//! only copy"; any other file that has not changed for 90 days is "Other large
//! files"; neither when Smart Clean's Old Downloads already lists it (LV-L5).
//! Both groups list from `Limits::only_copy_min_bytes` / `other_min_bytes`
//! (100 MB by default, the size filter's choice, never under the scan floor).
//!
//! What the walk never enters or lists (NL1, LV-L5): anything outside the
//! home (symlinks are not followed), `~/Library` (its app data is read only
//! through [`super::elsewhere`] and the known locations of [`super::owned`]),
//! hidden file names, and in a hidden folder anything but an AI model
//! (LV-L5, amended 2026-12-11; some hidden folders are never entered, see
//! `HIDDEN_FOLDERS_SKIPPED` and `SMART_CLEAN_HIDDEN_FOLDERS`), app bundles, packages (what macOS calls
//! one, plus a fixed list for those whose app is not installed) and package
//! libraries, another volume's mount point, Smart Clean's build-output
//! folder names, a folder with a `.git` inside (a git work tree), and an
//! iCloud placeholder. A virtual machine or disk image bundle whose format
//! marker is inside, and a VirtualBox machine folder, are not entered
//! either: each becomes one group 5 item.
//!
//! With `HomeWalk::repos` set the wider rules apply (spec
//! 2026-12-25-large-files-wider-scan): git projects and their linked
//! worktrees are searched for what git does not track, a build folder is
//! skipped only on evidence, "Other large files" has no age rule, a document
//! package is one row, and media libraries become group 5 items.
//!
//! The existing CLI walker (`scan::walker`) did not fit: it collects every
//! file of a root into memory, stops at a depth of 12, aborts the whole walk
//! on one unreadable folder and has no cancellation or progress.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::ffi::OsString;
use std::fs::{self, Metadata};
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime};

use rayon::prelude::*;

use crate::clean::checked_execute::ancestors_are_real_dirs;
use crate::clean::fs_safe::PathFingerprint;
use crate::clean::left_out::LeftOutFolders;
use crate::clean::no_download::NoDownloads;
use crate::clean::private_size::private_allocated_bytes;
use crate::clean::providers::{ai_models, ollama_models};
use crate::options::CleanOptions;
use crate::progress::{report, ProgressCallback};
use crate::scan::ignore::IgnoreRules;

use super::archive_beside::{extracted_beside, is_checked_archive, places_beside, unpacked_beside};
use super::build_folders::is_build_output;
use super::copies::{find_pairs, CopyOf, VideoEntry, COPY_MIN_BYTES};
use super::last_used::LastUsed;
use super::lens::Lens;
use super::owned::{
    asks_before_reading, media_library, owner_of_folder, unknown_package, virtualbox_vm, OwnedItem,
};
use super::package_dir::is_package;
use super::packages::{document_kind, holds_only, is_no_document, stamp, Unstamped};
use super::repos::{linked_worktrees, RepoFiles};
use super::row_words::{
    days_between, idle_days, in_hidden_folder, in_project_reason, is_model_file, kind_of,
    only_copy_kind, only_copy_reason, other_reason,
};
use super::same_content::{compare, CompareContents, ExactCopy};
use super::video_facts::read_video_facts;
use super::where_from::downloaded_from;
use super::{FreesNothing, Group, LargeFile};

/// 100 MB, decimal: nothing smaller is listed by any group (LV-L5).
pub const SCAN_FLOOR_BYTES: u64 = 100_000_000;
/// The size filter's choices for groups 3 and 4 (LV-L5): 100 MB, 500 MB, 1 GB.
pub const SIZE_FILTER_BYTES: [u64; 3] = [SCAN_FLOOR_BYTES, 500_000_000, 1_000_000_000];
/// Groups 3 and 4 list from the scan floor unless the filter says otherwise
/// (GR3, amended 2026-12-11).
pub const DEFAULT_SIZE_FILTER_BYTES: u64 = SCAN_FLOOR_BYTES;
/// Judged on private bytes like every threshold here.
pub const OTHER_MIN_BYTES: u64 = DEFAULT_SIZE_FILTER_BYTES;
/// A cloud app's local copy is listed in group 5 from 500 MB, whatever the
/// size filter.
pub const CLOUD_MIN_BYTES: u64 = 500_000_000;
/// "Only copy" has no threshold of its own in the spec: it takes group 4's.
pub const ONLY_COPY_MIN_BYTES: u64 = OTHER_MIN_BYTES;
const SECONDS_PER_DAY: u64 = 86_400;

/// Not changed for this many days (GR1 group 4).
pub const OTHER_MIN_AGE_DAYS: u64 = 90;
/// What makes a file a video.
pub const VIDEO_EXTENSIONS: &[&str] = &["mp4", "mov", "mkv", "m4v", "avi", "webm"];
/// How many entries pass between two progress reports.
const PROGRESS_EVERY: u64 = 2_000;
/// Threads that read folders. On an Apple M4 Pro eight were no faster than
/// four at walking folders.
const WALK_THREADS: usize = 4;
/// Folders read before what they gave is merged: enough to keep every thread
/// busy, few enough that a cancelled walk ends soon.
const FOLDERS_AT_ONCE: usize = 256;
/// `SF_DATALESS` in `st_flags`: the file's bytes are in iCloud, not on disk.
const SF_DATALESS: u32 = 0x4000_0000;

/// Folder names Smart Clean owns as build output or dependency caches
/// (`scan::walker`'s own list plus two Xcode/CocoaPods ones), by name alone;
/// the wider rules judge them with [`super::build_folders`] instead.
const BUILD_OUTPUT_NAMES: &[&str] = &[
    "node_modules",
    "vendor",
    "target",
    "build",
    "dist",
    "__pycache__",
    "venv",
    "DerivedData",
    "Pods",
];

/// A folder with one of these extensions is one thing, not a folder of files.
const OPAQUE_EXTENSIONS: &[&str] = &[
    // App bundles and their relatives.
    "app",
    "appex",
    "framework",
    "plugin",
    "xpc",
    // Package libraries (Photos, Music, TV, Final Cut, iMovie).
    "photoslibrary",
    "photolibrary",
    "aplibrary",
    "migratedphotolibrary",
    "musiclibrary",
    "tvlibrary",
    "fcpbundle",
    "imovielibrary",
    "theater",
    // Virtual machines and disk bundles an app manages: one group 5 item
    // when their marker is inside (`owned`), never entered either way.
    "utm",
    "vmwarevm",
    "pvm",
    "sparsebundle",
];

/// Home-relative folders that are another app's library (Music's media, the
/// TV app's media). `Library` itself is skipped by name at the home level.
const HOME_LIBRARY_FOLDERS: &[&str] = &["Library", "Music/Music", "Movies/TV"];

/// Hidden folder names never entered, at any depth, even for AI models: the
/// Trash and a git store (no file there is the user's to move from here),
/// Colima (a known location [`super::owned`] reads), the hidden build output
/// Smart Clean's build-folders category lists, and package managers,
/// language version managers, toolchains, virtual environments and editors'
/// extensions, which Smart Clean's caches cover or whose many small files
/// hold no model and only slow the walk (`.cursor` alone held 78,000 entries
/// on a developer's Mac).
const HIDDEN_FOLDERS_SKIPPED: &[&str] = &[
    ".Trash",
    ".git",
    ".colima",
    ".next",
    ".turbo",
    ".nuxt",
    ".svelte-kit",
    ".build",
    ".angular",
    ".astro",
    ".cpcache",
    ".cxx",
    ".dart_tool",
    ".docusaurus",
    ".godot",
    ".mypy_cache",
    ".nox",
    ".output",
    ".parcel-cache",
    ".pytest_cache",
    ".ruff_cache",
    ".stack-work",
    ".terraform",
    ".tox",
    ".vite",
    ".zig-cache",
    ".vscode",
    ".vscode-insiders",
    ".vscode-oss",
    ".cursor",
    ".windsurf",
    ".kiro",
    ".trae",
    ".antigravity",
    ".positron",
    ".venv",
    ".npm",
    ".bun",
    ".nvm",
    ".rustup",
    ".cargo",
    ".pyenv",
    ".rbenv",
    ".volta",
    ".fnm",
    ".asdf",
    ".sdkman",
    ".julia",
    ".platformio",
    ".konan",
    ".yarn",
    ".pnpm-store",
    ".gradle",
    ".m2",
    ".android",
    ".bundle",
    ".composer",
    ".nuget",
    ".pub-cache",
    ".terraform.d",
    ".oh-my-zsh",
];

/// Home-relative hidden folders a Smart Clean category lists (LV-L5 (3)),
/// beside the names above: the model stores (Hugging Face, LM Studio,
/// Ollama), uv's, Puppeteer's, Codex runtimes' and NuGet's caches, and the
/// agents' releases, sessions, logs and worktrees; and mise's installs, which
/// hold no model and only slow the walk. Nothing checks this list
/// against `providers/`: a new category over a hidden home folder adds its
/// folder here, or Large Files lists that folder's models as well.
const SMART_CLEAN_HIDDEN_FOLDERS: &[&str] = &[
    ai_models::HUGGING_FACE_HUB,
    ai_models::LM_STUDIO_MODELS,
    ollama_models::MODELS,
    ".cache/uv",
    ".cache/puppeteer",
    ".cache/codex-runtimes",
    ".local/share/mise",
    ".local/share/NuGet",
    ".local/share/claude/versions",
    ".local/share/cursor-agent/versions",
    ".copilot/pkg",
    ".claude/projects",
    ".claude/sessions",
    ".claude/debug",
    ".claude/shell-snapshots",
    ".claude/worktrees",
    ".cursor/worktrees",
    ".codex/packages",
    ".codex/sessions",
    ".codex/worktrees",
    ".superset/worktrees",
    ".t3/worktrees",
];

/// The numbers a scan judges by, injectable so tests need no 500 MB files.
#[derive(Debug, Clone, Copy)]
pub struct Limits {
    pub copy_min_bytes: u64,
    pub only_copy_min_bytes: u64,
    pub other_min_bytes: u64,
    pub other_min_age_days: u64,
    /// Smart Clean's Old Downloads lists every file directly in
    /// `~/Downloads` unused for more than this many days; such a file is
    /// that category's, not group 4's (LV-L5). `None` claims nothing.
    pub old_downloads_days: Option<u64>,
    /// A group 5 item an app owns that frees less is not listed: the floor.
    pub owned_min_bytes: u64,
    /// A cloud app's local copy is listed in group 5 from this size
    /// (`CLOUD_MIN_BYTES`); the size filter does not change it.
    pub cloud_min_bytes: u64,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            copy_min_bytes: COPY_MIN_BYTES,
            only_copy_min_bytes: ONLY_COPY_MIN_BYTES,
            other_min_bytes: OTHER_MIN_BYTES,
            other_min_age_days: OTHER_MIN_AGE_DAYS,
            // The days the app's Smart Clean scans with.
            old_downloads_days: Some(CleanOptions::default().idle_days),
            owned_min_bytes: SCAN_FLOOR_BYTES,
            cloud_min_bytes: CLOUD_MIN_BYTES,
        }
    }
}

impl Limits {
    /// The defaults with groups 3 and 4 listing from `min_bytes` (the size
    /// filter); `None` under the scan floor.
    pub fn with_size_filter(min_bytes: u64) -> Option<Self> {
        (min_bytes >= SCAN_FLOOR_BYTES).then(|| Self {
            only_copy_min_bytes: min_bytes,
            other_min_bytes: min_bytes,
            ..Self::default()
        })
    }
}

/// Everything one home walk needs besides cancellation and progress.
pub struct HomeWalk<'a> {
    pub home: &'a Path,
    pub limits: Limits,
    pub last_used: &'a dyn LastUsed,
    /// "Today" for ages, so tests fix it.
    pub now: SystemTime,
    /// Files another group already claimed (installers), left out here.
    pub claimed: &'a HashSet<PathBuf>,
    /// Set for the wider rules (spec 2026-12-25-large-files-wider-scan):
    /// git projects are searched and this says what git tracks in them, a
    /// build folder needs evidence, a document package is one row, and
    /// `Limits::other_min_age_days` is not used. `None` keeps the rules
    /// without them.
    pub repos: Option<&'a dyn RepoFiles>,
    /// Folders nothing is listed in.
    pub left_out: &'a LeftOutFolders,
    /// With `repos`: list the Photos, Music and TV libraries too. macOS asks
    /// the person before an app without Full Disk Access reads one, so the
    /// app sets it only with that access; `false` never looks inside one.
    pub media_libraries: bool,
    /// Set to read large files of one length and say which are identical:
    /// Copies then holds any file with an identical one that stays, and
    /// `Group::NoCopyFound` what nothing matched. `None` reads only videos of
    /// one name in folders beside each other.
    pub compare: Option<CompareContents<'a>>,
}

#[derive(Debug, Clone, Default)]
pub struct HomeScan {
    /// Groups 3 and 4 together, largest first by what each frees.
    pub files: Vec<LargeFile>,
    /// Folders that exist but could not be listed.
    pub unreadable: Vec<PathBuf>,
    /// Files looked at, for the timing report.
    pub visited: u64,
    /// Files of the size a group lists whose blocks are all shared (FN1).
    pub frees_nothing: Vec<FreesNothing>,
    /// Virtual machines and disk image bundles the walk met (group 5).
    pub owned: Vec<OwnedItem>,
    /// Git projects that hold large files git could not answer for: none of
    /// those files is listed (LW1).
    pub unchecked_projects: Vec<PathBuf>,
}

/// Reads only: folder listings and file metadata, plus `last_used` for a
/// file that already passed every other test. A cancelled walk returns what
/// it had; the caller checks the flag.
pub fn scan_home(
    walk: &HomeWalk<'_>,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> HomeScan {
    // A home that cannot be read has no device; every listing then fails alike.
    let device = fs::metadata(walk.home).map_or(0, |meta| meta.dev());
    scan_home_on(walk, device, cancel, progress)
}

/// `scan_home` on the volume `device`: a folder on another one (a mounted
/// disk or share inside the home) is left alone (NL1). Split so a test can
/// name a device without mounting one.
pub(super) fn scan_home_on(
    walk: &HomeWalk<'_>,
    device: u64,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> HomeScan {
    let mut scan = HomeScan::default();
    let mut seen_inodes: HashSet<(u64, u64)> = HashSet::new();
    let min_bytes = walk
        .limits
        .only_copy_min_bytes
        .min(walk.limits.other_min_bytes);
    // Videos big enough to be half of a Copies pair (CP1), and archives
    // big enough to be a Copies row (LV-L6).
    let mut videos: Vec<VideoEntry> = Vec::new();
    let mut archives: Vec<PathBuf> = Vec::new();
    let mut files = Vec::new();
    let mut frees_nothing = Vec::new();
    let mut in_projects = InProjects::default();
    let mut comparable: Vec<(PathBuf, Metadata)> = Vec::new();
    // Every `.zip`, small or not: a large file can come out of a small one.
    let mut zips: Vec<PathBuf> = Vec::new();
    let walked = walk_home_files(
        &HomeWalker {
            home: walk.home,
            start: walk.home,
            device,
            ignore: None,
            models_in_hidden: true,
            wide: walk.repos.is_some(),
            left_out: walk.left_out,
            media_libraries: walk.media_libraries,
        },
        cancel,
        progress,
        &mut |found| {
            let (path, meta) = (found.path.as_path(), &found.meta);
            if allocated(meta) >= walk.limits.copy_min_bytes.min(min_bytes) {
                in_projects.note(found);
            }
            // By length: a sparse or compressed copy holds the same bytes.
            if walk.compare.is_some() && meta.len() >= walk.limits.copy_min_bytes.min(min_bytes) {
                comparable.push((path.to_path_buf(), meta.clone()));
            }
            if walk.compare.is_some() && is_checked_archive(path) {
                zips.push(path.to_path_buf());
            }
            if allocated(meta) >= walk.limits.copy_min_bytes {
                if is_video(path) {
                    videos.push(VideoEntry {
                        path: path.to_path_buf(),
                        bytes: meta.len(),
                        fingerprint: PathFingerprint::of(meta),
                    });
                } else if is_checked_archive(path) && !walk.claimed.contains(path) {
                    archives.push(path.to_path_buf());
                }
            }
            if allocated(meta) < min_bytes {
                return;
            }
            files.extend(candidate(found, walk, &mut seen_inodes, &mut frees_nothing));
        },
    );
    scan.files = files;
    scan.frees_nothing = frees_nothing;
    scan.unreadable = walked.unreadable;
    scan.visited = walked.visited;
    scan.owned = walked.owned;
    if walked.cancelled {
        return scan;
    }
    for found in &walked.packages {
        match package_row(found, walk, cancel) {
            Ok(Some(row)) => {
                in_projects.note(found);
                scan.files.push(row);
            }
            Err(Unstamped::Unreadable) => scan.unreadable.push(found.path.clone()),
            Ok(None) | Err(_) => {}
        }
    }
    let mut kept_out = HashSet::new();
    if let Some(repos) = walk.repos {
        let unchecked;
        (kept_out, unchecked) = in_projects.judge(repos, walk.home, cancel);
        scan.files.retain(|f| !kept_out.contains(&f.path));
        scan.frees_nothing.retain(|f| !kept_out.contains(&f.path));
        videos.retain(|v| !kept_out.contains(&v.path));
        archives.retain(|a| !kept_out.contains(a));
        scan.unchecked_projects = unchecked;
    }
    let mut alone = match walk.compare {
        None => {
            add_copies(&mut scan, &videos, walk.limits.copy_min_bytes, cancel);
            HashSet::new()
        }
        Some(asked) => {
            let may_go = |path: &Path| {
                !walk.claimed.contains(path)
                    && !kept_out.contains(path)
                    && !in_hidden_folder(path, walk.home)
                    && asked.within.is_none_or(|folder| path.starts_with(folder))
                    && private_allocated_bytes(path)
                        .is_ok_and(|frees| frees.bytes >= walk.limits.copy_min_bytes.max(1))
            };
            let compared = compare(
                comparable,
                walk.home,
                &may_go,
                walk.claimed,
                &walked.in_icloud,
                cancel,
                progress,
            );
            let compared = compared.unwrap_or_default();
            add_exact_copies(&mut scan, compared.copies, &mut archives);
            compared.alone
        }
    };
    add_archive_copies(&mut scan, &archives, walk.limits.copy_min_bytes, cancel);
    leave_out_unpacked(&mut alone, &zips, cancel);
    for file in &mut scan.files {
        if matches!(file.group, Group::OnlyCopy | Group::OtherLarge) && alone.contains(&file.path) {
            file.group = Group::NoCopyFound;
        }
    }
    scan.files
        .sort_by(|a, b| b.frees.bytes.cmp(&a.frees.bytes).then(a.path.cmp(&b.path)));
    report(progress, "scan", scan.visited, None, "Done");
    scan
}

/// Where one walk of the home goes, shared by Large Files and Duplicates.
pub(crate) struct HomeWalker<'a> {
    /// The trusted home: its `Library`, `Music/Music` and `Movies/TV` are
    /// never entered, and it may hold dotfiles and a `.git` of its own.
    pub home: &'a Path,
    /// The folder the walk lists: the home, or one folder inside it.
    pub start: &'a Path,
    /// The volume walked; a folder on another one is left alone (NL1).
    pub device: u64,
    /// `.tinyignore` rules, when the caller honours them.
    pub ignore: Option<&'a IgnoreRules>,
    /// Enter hidden folders and hand over the AI models in them, nothing
    /// else (LV-L5, amended 2026-12-11). Large Files sets it; Duplicates
    /// leaves hidden folders alone.
    pub models_in_hidden: bool,
    /// The wider rules (LW1, LW3, LW4): enter git projects and their linked
    /// worktrees, skip a build folder only on evidence, report document
    /// packages and media libraries. Duplicates leaves it off.
    pub wide: bool,
    /// Folders never entered nor listed.
    pub left_out: &'a LeftOutFolders,
    /// With `wide`: report the media libraries macOS guards
    /// (`HomeWalk::media_libraries`).
    pub media_libraries: bool,
}

/// What a walk met besides the files it handed over.
#[derive(Debug, Default)]
pub(crate) struct WalkOutcome {
    /// Folders that exist but could not be listed.
    pub unreadable: Vec<PathBuf>,
    /// Entries looked at, for progress and timing.
    pub visited: u64,
    /// Virtual machines, disk image bundles and (`wide`) media libraries
    /// met, never entered (group 5).
    pub owned: Vec<OwnedItem>,
    /// Document packages met, never entered (`wide`).
    pub packages: Vec<Found>,
    /// The lengths of files whose bytes are only in iCloud, not handed over.
    pub in_icloud: Vec<u64>,
    /// The walk stopped at the cancel flag; what it handed over is partial.
    pub cancelled: bool,
}

/// One file or package the walk may list.
#[derive(Debug, Clone)]
pub(crate) struct Found {
    pub path: PathBuf,
    pub meta: Metadata,
    /// The git project it lies in; never set without `HomeWalker::wide`.
    pub repo: Option<Arc<Path>>,
}

/// One folder still to read.
struct Pending {
    dir: PathBuf,
    /// It is or lies inside a hidden folder: only AI models count there.
    in_hidden: bool,
    repo: Option<Arc<Path>>,
}

/// What reading one folder gave; merged by the one thread that owns the walk.
#[derive(Default)]
struct FolderRead {
    unreadable: bool,
    visited: u64,
    owned: Vec<OwnedItem>,
    packages: Vec<Found>,
    in_icloud: Vec<u64>,
    files: Vec<Found>,
    folders: Vec<Pending>,
    /// Device and inode, when the folder is the root of a git project: git
    /// may name a worktree by another spelling than the folder has now.
    repo_root: Option<(u64, u64)>,
    /// The project's linked worktrees, to be searched as well.
    worktrees: Vec<PathBuf>,
    cancelled: bool,
    /// Items an app owns whose folder macOS or its permissions keep closed.
    closed: Vec<PathBuf>,
}

impl FolderRead {
    /// An item nobody can look into has no size, and would go unsaid.
    fn push_owned(&mut self, item: OwnedItem) {
        match fs::read_dir(&item.path) {
            Err(error) if error.kind() == std::io::ErrorKind::PermissionDenied => {
                self.closed.push(item.path);
            }
            _ => self.owned.push(item),
        }
    }
}

/// The read-only walk behind Large Files and Duplicates: every regular,
/// non-placeholder file it may list goes to `on_file` with its metadata,
/// and nothing it never enters or lists (NL1) does. Inside a hidden folder
/// (`models_in_hidden`) only an AI model goes to `on_file` (one that frees
/// nothing still becomes a group 5 row, as any file does), no app-owned item
/// is reported and an unreadable folder is not: a file that is not a model is
/// passed by its name, before its metadata is read, so the extra folders cost
/// little. Iterative, with no
/// depth cap; an unreadable folder is recorded and skipped; the cancel
/// flag is read per entry; progress is reported about every `PROGRESS_EVERY`
/// entries. Folders are read `FOLDERS_AT_ONCE` at a time on `WALK_THREADS`
/// threads; `on_file` runs on the calling thread only, in an order that does
/// not depend on which thread finished first.
pub(crate) fn walk_home_files(
    walker: &HomeWalker<'_>,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
    on_file: &mut dyn FnMut(&Found),
) -> WalkOutcome {
    let mut outcome = WalkOutcome::default();
    if walker.left_out.covers(walker.start) {
        return outcome;
    }
    // Listing a folder must not download it from iCloud, and the policy that
    // stops it holds per thread. Without a pool the calling thread reads.
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(WALK_THREADS)
        .thread_name(|i| format!("tiny-home-walk-{i}"))
        .start_handler(|_| {
            if let Some(policy) = NoDownloads::on_this_thread() {
                policy.for_good();
            }
        })
        .build()
        .ok();
    let read_all = |batch: Vec<Pending>| -> Vec<(PathBuf, FolderRead)> {
        let read = |folder: Pending| {
            let read = read_folder(walker, &folder, cancel);
            (folder.dir, read)
        };
        match &pool {
            Some(pool) => pool.install(|| batch.into_par_iter().map(read).collect()),
            None => {
                let _no_downloads = NoDownloads::on_this_thread();
                batch.into_iter().map(read).collect()
            }
        }
    };
    // A worktree can be met twice: where it lies, and from its project.
    let mut repos: HashSet<(u64, u64)> = HashSet::new();
    let mut pending = vec![Pending {
        dir: walker.start.to_path_buf(),
        in_hidden: false,
        repo: None,
    }];
    while !pending.is_empty() {
        let batch = pending.split_off(pending.len().saturating_sub(FOLDERS_AT_ONCE));
        for (dir, read) in read_all(batch) {
            if let Some(root) = read.repo_root {
                if !repos.insert(root) {
                    continue;
                }
            }
            if read.unreadable {
                outcome.unreadable.push(dir.clone());
            }
            outcome.unreadable.extend(read.closed);
            let reported = outcome.visited / PROGRESS_EVERY;
            outcome.visited += read.visited;
            if outcome.visited / PROGRESS_EVERY > reported {
                report(
                    progress,
                    "scan",
                    outcome.visited,
                    None,
                    &dir.to_string_lossy(),
                );
            }
            outcome.owned.extend(read.owned);
            outcome.packages.extend(read.packages);
            outcome.in_icloud.extend(read.in_icloud);
            for file in &read.files {
                on_file(file);
            }
            if read.cancelled {
                outcome.cancelled = true;
                return outcome;
            }
            pending.extend(read.folders);
            pending.extend(read.worktrees.into_iter().map(|dir| Pending {
                dir,
                in_hidden: false,
                repo: None,
            }));
        }
    }
    outcome
}

/// Reads one folder and judges each entry; touches nothing but the disk, so
/// any thread may run it.
fn read_folder(
    walker: &HomeWalker<'_>,
    folder: &Pending,
    cancel: Option<&AtomicBool>,
) -> FolderRead {
    let mut read = FolderRead::default();
    let (dir, in_hidden) = (&folder.dir, folder.in_hidden);
    let entries = match fs::read_dir(dir) {
        Ok(entries) => entries.flatten().collect::<Vec<_>>(),
        Err(error) => {
            // A hidden folder is searched only for models: one the user
            // cannot read (left by `sudo`) is no warning to act on.
            read.unreadable = error.kind() != std::io::ErrorKind::NotFound && !in_hidden;
            return read;
        }
    };
    let names: Vec<OsString> = entries.iter().map(fs::DirEntry::file_name).collect();
    let mut repo = folder.repo.clone();
    // A git project: Duplicates leaves it alone, Large Files asks git about
    // what it finds there. The home itself may hold dotfiles.
    if dir != walker.home {
        if let Some(git) = names.iter().position(|name| name == ".git") {
            if !walker.wide {
                return read;
            }
            // `.git` is a file in a linked worktree. In a hidden folder such
            // a one is searched whole, from its project, never from here.
            let linked = entries[git].file_type().is_ok_and(|t| t.is_file());
            if in_hidden && linked {
                return read;
            }
            repo = Some(Arc::from(dir.as_path()));
            read.repo_root = fs::symlink_metadata(dir).ok().map(|m| (m.dev(), m.ino()));
            if !in_hidden {
                read.worktrees = worktrees_to_enter(walker, &dir.join(".git"));
            }
        }
        // A bare repository is git's store under another name than `.git`:
        // only its worktrees, often kept inside it, hold files.
        if walker.wide
            && ["HEAD", "objects", "refs"]
                .iter()
                .all(|part| names.iter().any(|name| name == part))
        {
            if !in_hidden {
                read.worktrees = worktrees_to_enter(walker, dir);
            }
            return read;
        }
        // A VirtualBox machine is one group 5 item, never its disk files.
        // Entry types are asked only when a `.vbox` file is actually present.
        if names.iter().any(|name| {
            let bytes = name.as_encoded_bytes();
            bytes.len() > 5 && bytes[bytes.len() - 5..].eq_ignore_ascii_case(b".vbox")
        }) {
            let typed: Vec<(String, bool)> = entries
                .iter()
                .zip(&names)
                .map(|(entry, name)| {
                    let is_file = entry.file_type().is_ok_and(|t| t.is_file());
                    (name.to_string_lossy().into_owned(), is_file)
                })
                .collect();
            if let Some(item) = virtualbox_vm(dir, &typed) {
                if !in_hidden {
                    read.owned.push(item);
                }
                return read;
            }
        }
    }
    for (entry, name) in entries.iter().zip(&names) {
        if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
            read.cancelled = true;
            return read;
        }
        let name = name.to_string_lossy();
        let is_dir = entry.file_type().is_ok_and(|t| t.is_dir());
        let hidden_name = name.starts_with('.');
        // A hidden name is never listed; a hidden folder is entered only
        // to find AI models.
        if hidden_name && !(walker.models_in_hidden && is_dir) {
            continue;
        }
        read.visited += 1;
        let hidden = in_hidden || hidden_name;
        let path = entry.path();
        if hidden && !is_dir && !is_model_file(&path, walker.home) {
            continue;
        }
        let Ok(meta) = entry.metadata() else {
            continue;
        };
        if meta.is_dir() {
            if meta.dev() != walker.device || is_dataless(&meta) || walker.left_out.stops_at(&path)
            {
                continue;
            }
            // The cheap name test runs before the package lookup.
            if hidden && skips_hidden_folder(&path, &name, walker.home) {
                continue;
            }
            // No app-owned group 5 item from a hidden folder: an app's
            // bundle there is neither listed nor entered.
            if let Some(item) = owner_of_folder(&path) {
                match hidden {
                    true => {}
                    false if walker.wide => read.push_owned(item),
                    false => read.owned.push(item),
                }
                continue;
            }
            if walker.wide && !hidden {
                if let Some(item) = media_library(&path, walker.home) {
                    if walker.media_libraries || !asks_before_reading(&item) {
                        read.push_owned(item);
                    }
                    continue;
                }
            }
            let ignored = walker.ignore.is_some_and(|rules| rules.skip_dir(&name));
            let build_output = if walker.wide {
                is_build_output(
                    &path,
                    &name,
                    walker.home,
                    names.iter().map(OsString::as_os_str),
                )
            } else {
                BUILD_OUTPUT_NAMES.contains(&name.as_ref())
            };
            if ignored || build_output {
                continue;
            }
            match folder_kind(&path, walker) {
                FolderKind::Plain => read.folders.push(Pending {
                    dir: path,
                    in_hidden: hidden,
                    repo: repo.clone(),
                }),
                FolderKind::Document if !hidden => read.packages.push(Found {
                    path,
                    meta,
                    repo: repo.clone(),
                }),
                FolderKind::Package if !hidden && repo.is_none() => {
                    if let Some(item) = unknown_package(&path) {
                        read.push_owned(item);
                    }
                }
                FolderKind::Document | FolderKind::Package | FolderKind::Closed => {}
            }
        } else if meta.is_file() && is_dataless(&meta) {
            read.in_icloud.push(meta.len());
        } else if meta.is_file() && !walker.ignore.is_some_and(|rules| rules.skip_file(&name)) {
            read.files.push(Found {
                path,
                meta,
                repo: repo.clone(),
            });
        }
    }
    read
}

fn worktrees_to_enter(walker: &HomeWalker<'_>, git: &Path) -> Vec<PathBuf> {
    linked_worktrees(git)
        .into_iter()
        .filter(|tree| may_enter_worktree(walker, tree))
        .collect()
}

/// True for a linked worktree the walk may search although nothing led to it
/// folder by folder: a real folder of the home, on its volume, reached
/// through no symlink, and in no place the walk or Smart Clean keeps apart.
fn may_enter_worktree(walker: &HomeWalker<'_>, tree: &Path) -> bool {
    let Ok(inside) = tree.strip_prefix(walker.start) else {
        return false;
    };
    let plain = inside
        .components()
        .all(|part| matches!(part, Component::Normal(_)));
    if !plain || inside.as_os_str().is_empty() {
        return false;
    }
    let kept_apart = tree
        .ancestors()
        .take_while(|folder| *folder != walker.home)
        .any(|folder| {
            let name = folder
                .file_name()
                .map(|n| n.to_string_lossy())
                .unwrap_or_default();
            is_home_library(folder, walker.home)
                || !matches!(folder_kind(folder, walker), FolderKind::Plain)
                || skips_hidden_folder(folder, &name, walker.home)
                || is_build_output(
                    folder,
                    &name,
                    walker.home,
                    names_beside(folder).iter().map(OsString::as_os_str),
                )
        });
    !kept_apart
        && !walker.left_out.covers(tree)
        && ancestors_are_real_dirs(tree)
        && fs::symlink_metadata(tree)
            .is_ok_and(|m| m.is_dir() && m.dev() == walker.device && !is_dataless(&m))
        && fs::symlink_metadata(tree.join(".git")).is_ok_and(|m| m.is_file())
}

/// Group 1 (CP1): a pair's row leaves groups 3 and 4, which it would
/// otherwise sit in; the file that stays is left wherever it was. A row
/// that frees less than `min_bytes` privately (or nothing: FN1 explains it)
/// is not offered, nor read to be compared.
fn add_copies(
    scan: &mut HomeScan,
    videos: &[VideoEntry],
    min_bytes: u64,
    cancel: Option<&AtomicBool>,
) {
    let can_go =
        |path: &Path| private_allocated_bytes(path).is_ok_and(|frees| frees.bytes >= min_bytes);
    for pair in find_pairs(videos, &can_go, cancel) {
        let Ok(frees) = private_allocated_bytes(&pair.row.path) else {
            continue;
        };
        if frees.bytes < min_bytes {
            continue;
        }
        let Some(stem) = pair.row.path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        let keeper_name = pair
            .keeper
            .path
            .file_name()
            .map_or_else(String::new, |n| n.to_string_lossy().into_owned());
        scan.files.retain(|f| f.path != pair.row.path);
        scan.files.push(LargeFile {
            path: pair.row.path.clone(),
            name: stem.to_string(),
            group: Group::Copies,
            // Words only: the app builds the sentence with the numbers (LR1).
            reason: format!("Same content as {keeper_name}"),
            frees,
            matched_app: None,
            fingerprint: pair.row.fingerprint,
            elsewhere: None,
            extracted: None,
            lens: Lens::Video,
            downloaded_from: None,
            changed: fs::symlink_metadata(&pair.row.path)
                .and_then(|m| m.modified())
                .ok(),
            package: None,
            copy: Some(CopyOf {
                keeper: pair.keeper.path,
                keeper_bytes: pair.keeper.bytes,
                keeper_fingerprint: pair.keeper.fingerprint,
                keep_rule: pair.keep_rule,
                facts: Some(pair.facts),
                keeper_duration_ms: Some(pair.keeper_duration_ms),
            }),
        });
    }
}

/// Group 1 by content (`HomeWalk::compare`): a copy leaves groups 3 and 4,
/// and so does the file that stays, which the copy's row names. An archive of
/// either kind, and one with a copy's row inside its unpacked folder, is
/// taken out of `archives`: no row may need another to stay.
fn add_exact_copies(scan: &mut HomeScan, copies: Vec<ExactCopy>, archives: &mut Vec<PathBuf>) {
    let mut settled: HashSet<PathBuf> = HashSet::new();
    for ExactCopy { row, keeper, rule } in copies {
        let Ok(frees) = private_allocated_bytes(&row.path) else {
            continue;
        };
        let Some(stem) = row.path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        let keeper_name = keeper
            .path
            .file_name()
            .map_or_else(String::new, |n| n.to_string_lossy().into_owned());
        let facts = is_video(&row.path)
            .then(|| read_video_facts(&row.path))
            .flatten();
        let name = stem.to_string();
        settled.extend([row.path.clone(), keeper.path.clone()]);
        scan.files.retain(|f| {
            !matches!(f.group, Group::OnlyCopy | Group::OtherLarge)
                || (f.path != row.path && f.path != keeper.path)
        });
        scan.files.push(LargeFile {
            name,
            group: Group::Copies,
            reason: format!("Same content as {keeper_name}"),
            frees,
            matched_app: None,
            elsewhere: None,
            extracted: None,
            lens: Lens::of_path(&row.path),
            downloaded_from: None,
            changed: row.modified,
            package: None,
            copy: Some(CopyOf {
                keeper: keeper.path,
                keeper_bytes: keeper.length,
                keeper_fingerprint: keeper.fingerprint,
                keep_rule: rule,
                facts,
                keeper_duration_ms: facts.map(|f| f.duration_ms),
            }),
            fingerprint: row.fingerprint,
            path: row.path,
        });
    }
    archives.retain(|archive| {
        !settled.contains(archive)
            && !extracted_beside(archive).is_some_and(|extracted| {
                scan.files
                    .iter()
                    .any(|f| f.copy.is_some() && f.path.starts_with(&extracted.beside))
            })
    });
}

/// An archive and its unpacked files are copies of each other, whether or not
/// the archive has a row (it is small, git tracks it, or it is a copy itself),
/// so neither stays in `alone`. A file counts as soon as the archive lists it
/// with its size, even when others of the archive are gone; the archive only
/// when all its files are in one place. A file is told by its inode: the
/// archive may spell a name in another case or Unicode form than the folder.
/// A stop part way leaves nothing in `alone`: the archives not read may hold
/// any of them.
fn leave_out_unpacked(alone: &mut HashSet<PathBuf>, zips: &[PathBuf], cancel: Option<&AtomicBool>) {
    if zips.is_empty() {
        return;
    }
    let mut above: HashSet<PathBuf> = HashSet::new();
    let mut lengths: HashSet<u64> = HashSet::new();
    let mut by_inode: HashMap<(u64, u64), PathBuf> = HashMap::new();
    for path in alone.iter() {
        above.extend(path.ancestors().skip(1).map(Path::to_path_buf));
        if let Ok(meta) = fs::symlink_metadata(path) {
            lengths.insert(meta.len());
            by_inode.insert((meta.dev(), meta.ino()), path.clone());
        }
    }
    let unpacked = |path: &Path, size: u64| {
        fs::symlink_metadata(path)
            .ok()
            .filter(|meta| meta.is_file() && meta.len() == size)
    };
    for zip in zips {
        if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
            alone.clear();
            return;
        }
        // Only an archive beside or above such a file can have given it.
        if !zip.parent().is_some_and(|folder| above.contains(folder)) {
            continue;
        }
        for files in places_beside(zip).into_iter().flatten() {
            if alone.contains(zip)
                && !files.is_empty()
                && files
                    .iter()
                    .all(|(path, size)| unpacked(path, *size).is_some())
            {
                alone.remove(zip);
            }
            for (path, size) in files.iter().filter(|(_, size)| lengths.contains(size)) {
                let met =
                    unpacked(path, *size).and_then(|meta| by_inode.get(&(meta.dev(), meta.ino())));
                if let Some(met) = met {
                    alone.remove(met);
                }
            }
        }
    }
}

/// Group 1 (LV-L6): an archive whose contents sit unpacked beside it leaves
/// groups 3 and 4. It needs `min_bytes` of private bytes, as a video copy.
/// Its unpacked files leave groups 3 and 4 too: the archive holds a copy of
/// each, so none is "the only copy", and the archive's row explains them.
/// A file in the folder that the archive does not list stays where it was.
fn add_archive_copies(
    scan: &mut HomeScan,
    archives: &[PathBuf],
    min_bytes: u64,
    cancel: Option<&AtomicBool>,
) {
    for path in archives {
        if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
            return;
        }
        let Some((extracted, unpacked)) = unpacked_beside(path) else {
            continue;
        };
        let (Ok(meta), Ok(frees)) = (fs::symlink_metadata(path), private_allocated_bytes(path))
        else {
            continue;
        };
        if frees.bytes < min_bytes {
            continue;
        }
        let Some(stem) = path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        let beside = extracted
            .beside
            .file_name()
            .map_or_else(String::new, |n| n.to_string_lossy().into_owned());
        let unpacked: HashSet<PathBuf> = unpacked.into_iter().collect();
        scan.files.retain(|f| {
            f.path != *path
                && !(matches!(f.group, Group::OnlyCopy | Group::OtherLarge)
                    && (unpacked.contains(&f.path)
                        || f.package.is_some() && holds_only(&f.path, &unpacked)))
        });
        scan.files.push(LargeFile {
            path: path.clone(),
            name: stem.to_string(),
            group: Group::Copies,
            reason: format!("Its contents sit unpacked beside it in {beside}"),
            frees,
            matched_app: None,
            fingerprint: PathFingerprint::of(&meta),
            elsewhere: None,
            copy: None,
            extracted: Some(extracted),
            lens: Lens::Archive,
            downloaded_from: downloaded_from(path),
            changed: meta.modified().ok(),
            package: None,
        });
    }
}

fn is_video(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| VIDEO_EXTENSIONS.contains(&e.to_lowercase().as_str()))
}

fn allocated(meta: &Metadata) -> u64 {
    meta.blocks().saturating_mul(512)
}

/// True for an iCloud placeholder (NL1): listing it would offer to move a
/// file whose bytes are not on this Mac.
pub(crate) fn is_dataless(meta: &Metadata) -> bool {
    flags_are_dataless(flags_of(meta))
}

pub(crate) fn flags_are_dataless(flags: u32) -> bool {
    flags & SF_DATALESS != 0
}

#[cfg(target_os = "macos")]
fn flags_of(meta: &Metadata) -> u32 {
    std::os::macos::fs::MetadataExt::st_flags(meta)
}

#[cfg(not(target_os = "macos"))]
fn flags_of(_meta: &Metadata) -> u32 {
    0
}

/// True for a folder inside or at a hidden one that the walk does not enter
/// even for AI models: a name in `HIDDEN_FOLDERS_SKIPPED`, or a folder in
/// `SMART_CLEAN_HIDDEN_FOLDERS`.
/// Compared without letter case, as APFS usually stores names: a folder
/// written `.LMStudio` is the one Smart Clean finds at `.lmstudio`.
fn skips_hidden_folder(path: &Path, name: &str, home: &Path) -> bool {
    HIDDEN_FOLDERS_SKIPPED
        .iter()
        .any(|skipped| skipped.eq_ignore_ascii_case(name))
        || path
            .strip_prefix(home)
            .ok()
            .and_then(Path::to_str)
            .is_some_and(|rel| {
                SMART_CLEAN_HIDDEN_FOLDERS
                    .iter()
                    .any(|folder| folder.eq_ignore_ascii_case(rel))
            })
}

/// True for a visible folder the walk goes into without the wider rules, as
/// Duplicates walks: not hidden, not an app's own item, not a package, a
/// library or build output.
pub(crate) fn enters_folder(path: &Path, name: &str, home: &Path) -> bool {
    !name.starts_with('.')
        && !BUILD_OUTPUT_NAMES.contains(&name)
        && owner_of_folder(path).is_none()
        && !is_opaque(path)
        && !is_home_library(path, home)
        && !is_package(path)
}

fn names_beside(folder: &Path) -> Vec<OsString> {
    folder
        .parent()
        .and_then(|parent| fs::read_dir(parent).ok())
        .map(|entries| entries.flatten().map(|e| e.file_name()).collect())
        .unwrap_or_default()
}

/// What a folder is to the walk, once hidden names, app-owned items and
/// build output are out of the way.
enum FolderKind {
    /// A folder of files: entered.
    Plain,
    /// One document kept as a folder (LW4): a row of its own, not entered.
    Document,
    /// Another package that holds no code (LW4): listed only, not entered.
    Package,
    /// An app, a library or another package: neither listed nor entered (NL1).
    Closed,
}

fn folder_kind(path: &Path, walker: &HomeWalker<'_>) -> FolderKind {
    if is_opaque(path) || is_home_library(path, walker.home) {
        return FolderKind::Closed;
    }
    let known_document = walker.wide
        && lower_extension(path)
            .as_deref()
            .and_then(document_kind)
            .is_some();
    if !known_document && !is_package(path) {
        return FolderKind::Plain;
    }
    if !walker.wide || is_no_document(path) {
        FolderKind::Closed
    } else if known_document {
        FolderKind::Document
    } else {
        FolderKind::Package
    }
}

fn is_opaque(path: &Path) -> bool {
    lower_extension(path).is_some_and(|e| OPAQUE_EXTENSIONS.contains(&e.as_str()))
}

fn is_home_library(path: &Path, home: &Path) -> bool {
    path.strip_prefix(home)
        .is_ok_and(|rel| HOME_LIBRARY_FOLDERS.iter().any(|lib| rel == Path::new(lib)))
}

pub(super) fn lower_extension(path: &Path) -> Option<String> {
    path.extension()
        .and_then(|e| e.to_str())
        .map(str::to_lowercase)
}

/// A document package's row; `None` when it is too small, frees nothing or
/// is not all on this Mac. One that cannot be read is an error.
fn package_row(
    found: &Found,
    walk: &HomeWalk<'_>,
    cancel: Option<&AtomicBool>,
) -> Result<Option<LargeFile>, Unstamped> {
    let path = &found.path;
    let min_bytes = walk.limits.only_copy_min_bytes;
    let package = match stamp(path, cancel) {
        Ok(package) if package.allocated >= min_bytes => package,
        Ok(_) | Err(Unstamped::NotAllHere | Unstamped::HoldsProject) => return Ok(None),
        Err(error) => return Err(error),
    };
    let frees = private_allocated_bytes(path).map_err(|_| Unstamped::Unreadable)?;
    if frees.bytes < min_bytes.max(1) {
        return Ok(None);
    }
    let kind = lower_extension(path)
        .as_deref()
        .and_then(document_kind)
        .unwrap_or("Package");
    let Some((name, changed)) = path
        .file_stem()
        .and_then(|stem| stem.to_str())
        .zip(package.changed)
    else {
        return Ok(None);
    };
    Ok(Some(LargeFile {
        path: path.clone(),
        name: name.to_string(),
        group: Group::OnlyCopy,
        reason: match &found.repo {
            Some(repo) => in_project_reason(kind, repo),
            None => only_copy_reason(kind, None, days_between(changed, walk.now)),
        },
        frees,
        matched_app: None,
        fingerprint: PathFingerprint::of(&found.meta),
        elsewhere: None,
        copy: None,
        extracted: None,
        lens: Lens::Other,
        downloaded_from: None,
        changed: package.changed,
        package: Some(package),
    }))
}

/// Asks git about every large file met inside a project (LW1).
#[derive(Default)]
struct InProjects {
    paths: BTreeMap<Arc<Path>, Vec<PathBuf>>,
}

impl InProjects {
    fn note(&mut self, found: &Found) {
        if let Some(repo) = &found.repo {
            self.paths
                .entry(repo.clone())
                .or_default()
                .push(found.path.clone());
        }
    }

    /// The noted paths that may not be listed, because git tracks them or
    /// could not say, and the projects it could not say it for. A project
    /// inside another is asked for both: `git init` in a folder leaves its
    /// files in the index of the project around it.
    fn judge(
        self,
        repos: &dyn RepoFiles,
        home: &Path,
        cancel: Option<&AtomicBool>,
    ) -> (HashSet<PathBuf>, Vec<PathBuf>) {
        let mut kept_out = HashSet::new();
        let mut unchecked = BTreeSet::new();
        for (repo, paths) in self.paths {
            let mut free = paths.clone();
            kept_out.extend(paths);
            for project in std::iter::once(&*repo).chain(projects_around(&repo, home)) {
                if free.is_empty() {
                    break;
                }
                let stopped = cancel.is_some_and(|flag| flag.load(Ordering::Acquire));
                let answer = (!stopped)
                    .then(|| repos.untracked(project, &free, *project != *repo, cancel))
                    .flatten();
                free = answer.unwrap_or_else(|| {
                    unchecked.insert(project.to_path_buf());
                    Vec::new()
                });
            }
            for path in &free {
                kept_out.remove(path);
            }
        }
        (kept_out, unchecked.into_iter().collect())
    }
}

/// The git projects `path` lies in, nearest first, the home among them.
fn projects_around<'p>(path: &'p Path, home: &'p Path) -> impl Iterator<Item = &'p Path> {
    path.ancestors()
        .skip(1)
        .take_while(move |folder| folder.starts_with(home))
        .filter(|folder| fs::symlink_metadata(folder.join(".git")).is_ok())
}

/// The projects git is asked for about the file at `path`, at the scan and
/// again at the move: none when only the home around it is one, since that
/// holds dotfiles and its other files are listed as in any home.
pub(super) fn projects_asked<'p>(path: &'p Path, home: &'p Path) -> Vec<&'p Path> {
    let projects: Vec<_> = projects_around(path, home).collect();
    match projects.first() {
        Some(nearest) if *nearest != home => projects,
        _ => Vec::new(),
    }
}

/// Takes the installers out of `files` that git tracks or could not answer
/// for, as the walk does with every other file (LW1), and returns the
/// projects it could not answer for.
pub fn drop_tracked(
    files: &mut Vec<LargeFile>,
    repos: &dyn RepoFiles,
    home: &Path,
    cancel: Option<&AtomicBool>,
) -> Vec<PathBuf> {
    let mut in_projects = InProjects::default();
    for file in files.iter() {
        if let Some(repo) = projects_asked(&file.path, home).first() {
            let paths = in_projects.paths.entry(Arc::from(*repo)).or_default();
            paths.push(file.path.clone());
        }
    }
    let (kept_out, unchecked) = in_projects.judge(repos, home, cancel);
    files.retain(|file| !kept_out.contains(&file.path));
    unchecked
}

fn candidate(
    found: &Found,
    walk: &HomeWalk<'_>,
    seen_inodes: &mut HashSet<(u64, u64)>,
    frees_nothing: &mut Vec<FreesNothing>,
) -> Option<LargeFile> {
    let (path, meta) = (found.path.as_path(), &found.meta);
    if walk.claimed.contains(path) {
        return None;
    }
    // A file that frees nothing is no group's row; group 5 explains it (FN1).
    // Judged before the age test: its size and that it frees 0 are the facts.
    // A hard-linked file frees 0 as well: its other link keeps the blocks.
    let frees = private_allocated_bytes(path).ok()?;
    if frees.bytes == 0 {
        if seen_inodes.insert((meta.dev(), meta.ino())) {
            frees_nothing.push(FreesNothing {
                path: path.to_path_buf(),
                allocated: allocated(meta),
                modified: meta.modified().ok(),
                fingerprint: PathFingerprint::of(meta),
                follows_size_filter: true,
            });
        }
        return None;
    }
    let extension = path
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_lowercase);
    let modified = meta.modified().ok()?;
    // The where-from attribute is read only for a file that is listed.
    let known = only_copy_kind(path, walk.home, extension.as_deref());
    let (group, min_bytes) = match known {
        Some(_) => (Group::OnlyCopy, walk.limits.only_copy_min_bytes),
        None => (Group::OtherLarge, walk.limits.other_min_bytes),
    };
    if frees.bytes < min_bytes {
        return None;
    }
    let (reason, from) = if known.is_some() || walk.repos.is_some() {
        // A kind is no more specific than Old Downloads' age (LV-L5 (3)).
        if old_downloads_owns(path, walk, modified) {
            // Spotlight is asked only once the change date alone passes.
            let used = walk.last_used.last_used(path).filter(|u| *u > modified);
            if used.is_none_or(|u| old_downloads_owns(path, walk, u)) {
                return None;
            }
        }
        let kind = known.map_or_else(|| kind_of(extension.as_deref()), str::to_string);
        match &found.repo {
            Some(repo) => (in_project_reason(&kind, repo), None),
            None => {
                let from = downloaded_from(path);
                let days = days_between(modified, walk.now);
                (only_copy_reason(&kind, from.as_deref(), days), from)
            }
        }
    } else {
        let (days, verb, at) = idle_days(
            path,
            modified,
            walk.now,
            walk.limits.other_min_age_days,
            walk.last_used,
        )?;
        if old_downloads_owns(path, walk, at) {
            return None;
        }
        let from = downloaded_from(path);
        let reason = other_reason(extension.as_deref(), from.as_deref(), days, verb);
        (reason, from)
    };
    let stem = path.file_stem()?.to_str()?;
    Some(LargeFile {
        path: path.to_path_buf(),
        name: stem.to_string(),
        group,
        reason,
        frees,
        matched_app: None,
        fingerprint: PathFingerprint::of(meta),
        elsewhere: None,
        copy: None,
        extracted: None,
        lens: Lens::of_path(path),
        downloaded_from: from,
        changed: Some(modified),
        package: None,
    })
}

/// True when Smart Clean's Old Downloads lists this group 3 or 4 file (LV-L5
/// (3): no Smart Clean category may already own its path; only a copy, an
/// installer or an unpacked archive is the more specific reason, and groups 1
/// and 2 are decided apart from this). That category lists every visible
/// regular file directly in `~/Downloads` neither changed nor opened for more
/// than its days; `at` is the same fact here (the newer of the change date
/// and Spotlight's last-used date). The age is compared in seconds, as that
/// category does (`> days * 86400`), so a file aged 30 to 31 days is in one
/// place only, never in both and never in neither.
fn old_downloads_owns(path: &Path, walk: &HomeWalk<'_>, at: SystemTime) -> bool {
    walk.limits.old_downloads_days.is_some_and(|limit| {
        let age = walk
            .now
            .duration_since(at)
            .unwrap_or(Duration::ZERO)
            .as_secs();
        age > limit * SECONDS_PER_DAY && path.parent() == Some(&walk.home.join("Downloads"))
    })
}
