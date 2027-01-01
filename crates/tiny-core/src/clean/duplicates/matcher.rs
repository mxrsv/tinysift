//! Finding groups of identical files: one walk keeping regular files from
//! the floor up, then size buckets, hard links folded into one member, a
//! BLAKE3 hash of each file's first and last 16 KB, and a full BLAKE3 hash
//! of what still matches. Reads are parallel on a pool of its own, never
//! Rayon's global one. A file that changes identity or cannot be read to
//! the end is left out and named in `unread_files`.

use std::collections::HashMap;
use std::fs::{File, Metadata};
use std::io::{self, Read, Seek, SeekFrom};
use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Mutex;

use rayon::prelude::*;

use crate::clean::checked_execute::ancestors_are_real_dirs;
use crate::clean::freed_size::sharing_of;
use crate::clean::fs_safe::{FileIdentity, PathFingerprint};
use crate::clean::large_files::discovery::{is_dataless, walk_home_files, Found, HomeWalker};
use crate::clean::left_out::LeftOutFolders;
use crate::clean::no_download::NoDownloads;
use crate::progress::{report, Progress, ProgressCallback};
use crate::scan::ignore::IgnoreRules;

use super::drives::DriveFolder;
use super::folders::{cover_files, find, Hashed};
use super::keeper::{suggest, suggest_shared_outside, KeepReason};
use super::{DuplicateGroup, DuplicateScan, FolderGroup, Kind, Member, Synced};

/// 1 MB, decimal: smaller copies are many and free little (D6).
pub const MIN_FILE_BYTES: u64 = 1_000_000;
/// 100 KB, decimal, for a photo or a document: saved and received ones are
/// often under 1 MB, and few belong to a tool that needs its copy.
pub const MIN_PHOTO_OR_DOCUMENT_BYTES: u64 = 100_000;
/// The head and the tail read for the partial hash.
const EDGE_BYTES: u64 = 16 * 1024;
const CHUNK_BYTES: usize = 1024 * 1024;
/// Reads run on this many threads.
const READ_THREADS: usize = 4;
/// Bytes read between two "read" progress reports.
const READ_REPORT_EVERY: u64 = 64 * 1024 * 1024;

/// Where a scan looks.
pub struct DuplicatesWalk<'a> {
    /// The trusted home.
    pub home: &'a Path,
    /// The home, or one folder inside it (R1).
    pub start: &'a Path,
    /// iCloud Drive's folder ([`icloud_drive`]), to look there too.
    ///
    /// [`icloud_drive`]: super::icloud_drive
    pub icloud: Option<&'a Path>,
    /// Other drives, or folders of them, to look at too, each apart from
    /// the others.
    pub drives: &'a [DriveFolder],
    /// Files shorter than this are not listed.
    pub min_bytes: u64,
    /// The same for a photo or a document, when it is less.
    pub min_photo_or_document_bytes: u64,
    /// `.tinyignore` rules.
    pub ignore: &'a IgnoreRules,
    /// Folders nothing is listed in.
    pub left_out: &'a LeftOutFolders,
    /// Also look for identical folders.
    pub folders: bool,
}

impl DuplicatesWalk<'_> {
    /// The folders the walk lists on the home's drive, each apart from the
    /// others.
    pub(super) fn roots(&self) -> impl Iterator<Item = &Path> {
        std::iter::once(self.start).chain(self.icloud)
    }

    pub(super) fn lists(&self, path: &Path, length: u64) -> bool {
        length > 0
            && (length >= self.min_bytes
                || (length >= self.min_photo_or_document_bytes
                    && matches!(Kind::of_path(path), Kind::Photo | Kind::Document)))
    }

    /// Whether `.tinyignore` leaves out `path`, or a folder between it and
    /// `folder`.
    pub(super) fn ignores(&self, path: &Path, folder: &Path) -> bool {
        let name = |p: &Path| p.file_name().map(|n| n.to_string_lossy().into_owned());
        name(path).is_some_and(|n| self.ignore.skip_file(&n))
            || path
                .ancestors()
                .skip(1)
                .take_while(|dir| *dir != folder)
                .any(|dir| name(dir).is_some_and(|n| self.ignore.skip_dir(&n)))
    }
}

/// A regular file the walk kept.
struct Seen {
    path: PathBuf,
    meta: Metadata,
    on_another_drive: bool,
}

/// Reads only. A cancelled scan returns `None`.
pub fn scan_duplicates(
    walk: &DuplicatesWalk<'_>,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> Option<DuplicateScan> {
    let device = std::fs::metadata(walk.home).map_or(0, |meta| meta.dev());
    scan_duplicates_on(walk, device, cancel, progress)
}

pub(super) fn scan_duplicates_on(
    walk: &DuplicatesWalk<'_>,
    device: u64,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> Option<DuplicateScan> {
    let listing = |p: Progress| {
        if let Some(callback) = progress {
            callback(Progress {
                operation: "list".into(),
                ..p
            });
        }
    };
    let mut by_size: HashMap<u64, Vec<Seen>> = HashMap::new();
    let mut listed: Vec<PathBuf> = Vec::new();
    let mut scan = DuplicateScan::default();
    // Not even a listing may download.
    let no_downloads = NoDownloads::on_this_thread();
    let synced = walk
        .icloud
        .map_or_else(Synced::none, |_| Synced::of(walk.home));
    let on_drives = (walk.drives.iter()).map(|f| (f.path.as_path(), Some(f.drive.device)));
    for (start, drive) in walk.roots().map(|root| (root, None)).chain(on_drives) {
        let device = drive.unwrap_or(device);
        if drive.is_some() {
            // Unplugged, or another disk took its place.
            let there = std::fs::symlink_metadata(start)
                .is_ok_and(|meta| meta.is_dir() && meta.dev() == device);
            if !there {
                scan.unreadable.push(start.to_path_buf());
                continue;
            }
        }
        if Some(start) == walk.icloud {
            match std::fs::symlink_metadata(start) {
                // Without the policy iCloud Drive is not opened at all, nor
                // is anything but the folder macOS made for it.
                Ok(meta)
                    if no_downloads.is_some()
                        && meta.is_dir()
                        && meta.dev() == device
                        && !is_dataless(&meta)
                        && ancestors_are_real_dirs(start) => {}
                // iCloud Drive is off.
                Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
                _ => {
                    scan.unreadable.push(start.to_path_buf());
                    continue;
                }
            }
        }
        let mut on_file = |found: &Found| {
            let (path, meta) = (&found.path, &found.meta);
            if walk.lists(path, meta.len()) {
                if walk.folders && drive.is_none() {
                    listed.push(path.to_path_buf());
                }
                by_size.entry(meta.len()).or_default().push(Seen {
                    path: path.to_path_buf(),
                    meta: meta.clone(),
                    on_another_drive: drive.is_some(),
                });
            }
        };
        let walked = walk_home_files(
            &HomeWalker {
                home: walk.home,
                start,
                device,
                ignore: Some(walk.ignore),
                models_in_hidden: false,
                wide: false,
                left_out: walk.left_out,
                media_libraries: false,
            },
            cancel,
            progress.map(|_| &listing as &(dyn Fn(Progress) + Send + Sync)),
            &mut on_file,
        );
        if walked.cancelled {
            return None;
        }
        scan.unreadable.extend(walked.unreadable);
        scan.visited += walked.visited;
    }
    report(progress, "list", scan.visited, None, "Done");
    // Buckets of two or more inodes; links of one inode are one member.
    let mut buckets: Vec<Vec<Member>> = by_size
        .into_values()
        .map(|seen| fold_links(seen, &synced))
        .filter(|members| members.len() > 1)
        .collect();
    buckets.sort_by_key(|members| std::cmp::Reverse(members[0].length));
    let pool = read_pool()?;
    let full_read = AtomicU64::new(0);
    let same = same_bytes(&pool, buckets, &full_read, cancel, progress)?;
    let full = same.groups;
    if walk.folders {
        let hashed = Hashed {
            groups: &full,
            listed: &listed,
            synced: &synced,
        };
        let step = |done, of| report(progress, "folders", done, Some(of), "Comparing folders");
        scan.folder_groups =
            pool.install(|| find(walk, device, &hashed, cancel, &full_read, &step))?;
    }
    scan.bytes_read = same.edges_read + full_read.load(Ordering::Relaxed);
    let mut unread: Vec<PathBuf> = same.unread.into_iter().map(|m| m.path).collect();
    unread.sort();
    scan.unread_files = unread;
    for mut members in full {
        members.sort_by(|a, b| a.path.cmp(&b.path));
        for member in &mut members {
            member.sharing = sharing_of(&member.path);
        }
        let (keeper, keep_reason) = suggest(&members, walk.home);
        let mut group = DuplicateGroup {
            bytes: members[0].length,
            kind: Kind::of_path(&members[0].path),
            members,
            keeper,
            keep_reason,
        };
        let frees = group.evaluate(keeper, &group.all_copies(keeper)).frees;
        if frees.bytes == 0 {
            if let Some(other) = suggest_shared_outside(&group, walk.home) {
                group.keeper = other;
                group.keep_reason = KeepReason::SharesSpaceOutside;
            } else if !group.members.iter().any(|m| m.on_another_drive) {
                scan.shared_groups += 1;
                continue;
            }
            // A copy on another drive is shown, though it cannot be moved.
        }
        scan.groups.push(group);
    }
    cover_files(&mut scan.groups, &scan.folder_groups, walk.home);
    let frees = |g: &FolderGroup| g.evaluate(g.keeper, &g.all_copies(g.keeper)).frees.bytes;
    scan.folder_groups
        .sort_by_cached_key(|g| (std::cmp::Reverse(frees(g)), g.members[0].path.clone()));
    scan.groups.sort_by_cached_key(|g| {
        (
            std::cmp::Reverse(g.evaluate(g.keeper, &g.all_copies(g.keeper)).frees.bytes),
            g.members[0].path.clone(),
        )
    });
    Some(scan)
}

/// The threads a comparison reads on.
pub(crate) fn read_pool() -> Option<rayon::ThreadPool> {
    rayon::ThreadPoolBuilder::new()
        .num_threads(READ_THREADS)
        .thread_name(|i| format!("tiny-duplicates-{i}"))
        .start_handler(|_| {
            if let Some(policy) = NoDownloads::on_this_thread() {
                policy.for_good();
            }
        })
        .build()
        .ok()
}

/// What reading files of one length for one another came to.
pub(crate) struct SameBytes {
    /// Two members or more each, all with the same bytes.
    pub groups: Vec<Vec<Member>>,
    /// Members that could not be read to the end: nothing is known of them.
    pub unread: Vec<Member>,
    /// Bytes read for the partial hashes.
    edges_read: u64,
}

/// Splits `buckets`, each of files of one length, into groups of identical
/// files. Shared with Large Files. `full_read` counts the bytes read for the
/// full hashes. `None` when cancelled.
pub(crate) fn same_bytes(
    pool: &rayon::ThreadPool,
    buckets: Vec<Vec<Member>>,
    full_read: &AtomicU64,
    cancel: Option<&AtomicBool>,
    progress: ProgressCallback<'_>,
) -> Option<SameBytes> {
    let cancelled = || cancel.is_some_and(|flag| flag.load(Ordering::Acquire));
    let candidates: u64 = buckets.iter().map(|b| b.len() as u64).sum();
    report(progress, "compare", 0, Some(candidates), "Comparing");
    let unread = Mutex::new(Vec::new());
    let read = AtomicU64::new(0);
    let partial = pool.install(|| split(buckets, &unread, |m| partial_hash(m, cancel, &read)));
    if cancelled() {
        return None;
    }
    let to_read: u64 = partial.iter().flatten().map(|m| m.length).sum();
    report(
        progress,
        "compare",
        candidates,
        Some(candidates),
        "Compared",
    );
    let reading = |done: u64| report(progress, "read", done, Some(to_read), "Reading");
    reading(0);
    let groups = pool.install(|| {
        split(partial, &unread, |m| {
            full_hash(&Target::of(m), cancel, full_read, &reading)
        })
    });
    if cancelled() {
        return None;
    }
    report(progress, "read", to_read, Some(to_read), "Done");
    Some(SameBytes {
        groups,
        unread: unread.into_inner().unwrap_or_else(|e| e.into_inner()),
        edges_read: read.into_inner(),
    })
}

/// True when both paths name one entry of one folder.
fn same_entry(a: &Path, b: &Path) -> bool {
    let folder = |path: &Path| {
        let meta = std::fs::symlink_metadata(path.parent()?).ok()?;
        Some(PathFingerprint::of(&meta).identity())
    };
    a.file_name() == b.file_name() && folder(a).is_some_and(|of_a| folder(b) == Some(of_a))
}

/// One member per inode, links in path order.
fn fold_links(mut seen: Vec<Seen>, synced: &Synced) -> Vec<Member> {
    seen.sort_by(|a, b| a.path.cmp(&b.path));
    let mut by_inode: HashMap<(u64, u64), usize> = HashMap::new();
    let mut members: Vec<Member> = Vec::new();
    for file in seen {
        let key = (file.meta.dev(), file.meta.ino());
        if let Some(&at) = by_inode.get(&key) {
            let member = &mut members[at];
            member.in_icloud_drive |= synced.holds(&file.path);
            // Not another link when its folder was reached by two ways.
            if !member.links().any(|link| same_entry(link, &file.path)) {
                member.other_links.push(file.path);
            }
            continue;
        }
        by_inode.insert(key, members.len());
        members.push(Member {
            fingerprint: PathFingerprint::of(&file.meta),
            created: file.meta.created().ok(),
            modified: file.meta.modified().ok(),
            allocated: file.meta.blocks().saturating_mul(512),
            nlink: file.meta.nlink(),
            device: file.meta.dev(),
            length: file.meta.len(),
            sharing: crate::clean::freed_size::Sharing::Unknown,
            in_icloud_drive: synced.holds(&file.path),
            path: file.path,
            other_links: Vec::new(),
            in_folder_group: false,
            on_another_drive: file.on_another_drive,
        });
    }
    members
}

/// `files` of one length as members, one per inode.
pub(crate) fn members_of(files: Vec<(PathBuf, Metadata)>) -> Vec<Member> {
    let seen = files
        .into_iter()
        .map(|(path, meta)| Seen {
            path,
            meta,
            on_another_drive: false,
        })
        .collect();
    fold_links(seen, &Synced::none())
}

/// Splits every bucket by `hash` in parallel: members with equal hashes
/// stay together, a bucket left with one member is dropped, and a member
/// `hash` could not read goes to `unread`.
fn split(
    buckets: Vec<Vec<Member>>,
    unread: &Mutex<Vec<Member>>,
    hash: impl Fn(&Member) -> io::Result<Option<[u8; 32]>> + Sync,
) -> Vec<Vec<Member>> {
    buckets
        .into_par_iter()
        .flat_map_iter(|bucket| {
            let mut by_hash: HashMap<[u8; 32], Vec<Member>> = HashMap::new();
            for member in bucket {
                match hash(&member) {
                    Ok(Some(digest)) => by_hash.entry(digest).or_default().push(member),
                    // Cancelled: the caller drops the whole result.
                    Ok(None) => {}
                    Err(_) => unread
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .push(member),
                }
            }
            by_hash.into_values().filter(|members| members.len() > 1)
        })
        .collect()
}

/// A file to read, as it was listed.
pub(super) struct Target<'a> {
    pub path: &'a Path,
    pub identity: FileIdentity,
    pub length: u64,
}

impl<'a> Target<'a> {
    fn of(member: &'a Member) -> Self {
        Self {
            path: &member.path,
            identity: member.fingerprint.identity(),
            length: member.length,
        }
    }
}

/// Opens the file without following a symlink and checks it is still the
/// inode the walk saw, at the same length.
fn open_checked(target: &Target<'_>) -> io::Result<File> {
    let file = std::fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW)
        .open(target.path)?;
    let meta = file.metadata()?;
    if PathFingerprint::of(&meta).identity() != target.identity || meta.len() != target.length {
        return Err(io::Error::other("changed since the walk"));
    }
    Ok(file)
}

fn partial_hash(
    member: &Member,
    cancel: Option<&AtomicBool>,
    read: &AtomicU64,
) -> io::Result<Option<[u8; 32]>> {
    if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
        return Ok(None);
    }
    let mut file = open_checked(&Target::of(member))?;
    let mut hasher = blake3::Hasher::new();
    if member.length <= 2 * EDGE_BYTES {
        let mut whole = Vec::with_capacity(member.length as usize);
        file.read_to_end(&mut whole)?;
        if whole.len() as u64 != member.length {
            return Err(io::Error::other("short read"));
        }
        hasher.update(&whole);
    } else {
        let mut edge = vec![0u8; EDGE_BYTES as usize];
        file.read_exact(&mut edge)?;
        hasher.update(&edge);
        file.seek(SeekFrom::Start(member.length - EDGE_BYTES))?;
        file.read_exact(&mut edge)?;
        hasher.update(&edge);
    }
    read.fetch_add(member.length.min(2 * EDGE_BYTES), Ordering::Relaxed);
    Ok(Some(*hasher.finalize().as_bytes()))
}

pub(super) fn full_hash(
    target: &Target<'_>,
    cancel: Option<&AtomicBool>,
    read: &AtomicU64,
    reading: &(dyn Fn(u64) + Sync),
) -> io::Result<Option<[u8; 32]>> {
    let mut file = open_checked(target)?;
    let mut hasher = blake3::Hasher::new();
    // Many a file in a folder is small.
    let mut chunk = vec![0u8; CHUNK_BYTES.min(target.length as usize + 1)];
    let mut total = 0u64;
    loop {
        if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
            return Ok(None);
        }
        let n = match file.read(&mut chunk) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };
        hasher.update(&chunk[..n]);
        total += n as u64;
        let before = read.fetch_add(n as u64, Ordering::Relaxed);
        if before / READ_REPORT_EVERY != (before + n as u64) / READ_REPORT_EVERY {
            reading(before + n as u64);
        }
    }
    if total != target.length {
        return Err(io::Error::other("length changed while reading"));
    }
    Ok(Some(*hasher.finalize().as_bytes()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn two_ways_to_one_entry_are_not_two_links() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap();
        for folder in ["a", "b"] {
            std::fs::create_dir(root.join(folder)).unwrap();
        }
        let file = root.join("a/x.pdf");
        std::fs::write(&file, b"x").unwrap();
        std::fs::hard_link(&file, root.join("b/x.pdf")).unwrap();
        // `b/../a` stands in for a folder reached by a second path.
        assert!(same_entry(&file, &root.join("b/../a/x.pdf")));
        assert!(!same_entry(&file, &root.join("b/x.pdf")));
        assert!(!same_entry(&file, &root.join("a/y.pdf")));
        let seen = [file, root.join("b/../a/x.pdf"), root.join("b/x.pdf")]
            .into_iter()
            .map(|path| Seen {
                meta: std::fs::symlink_metadata(&path).unwrap(),
                path,
                on_another_drive: false,
            })
            .collect();
        let members = fold_links(seen, &Synced::none());
        assert_eq!(members.len(), 1);
        assert_eq!(members[0].links().count() as u64, members[0].nlink);
    }
}
