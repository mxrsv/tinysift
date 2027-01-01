//! The read-only walk of the Data volume: private bytes per item, each block once.
//!
//! A file counts its allocated blocks, a partly shared file its private size, and a full clone family or a hard-linked
//! inode once for the whole volume, in the item of the first group (then the first item) that holds a member. The walk
//! never follows a symlink, never leaves the Data volume's device and never opens a file: it lists folders and reads
//! metadata only.

use super::places::{Class, Layout, Place};
use super::Refusal;
use crate::clean::freed_size::{sharing_at, Sharing};
use crate::progress::{report, ProgressCallback};
use rayon::prelude::*;
use std::collections::{BTreeMap, HashMap};
use std::ffi::{CStr, CString, OsStr};
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

/// Folders deeper than this below the Data volume are not walked; they count as unreadable.
const MAX_DEPTH: usize = 192;
/// A progress event every this many entries.
const REPORT_EVERY: u64 = 25_000;

/// A hard-linked inode `(0, dev, ino)` or a full clone family `(1, dev, clone id)`.
pub(crate) type Key = (u8, u64, u64);

/// Single-open directory stream (`open` + `fdopendir`) so listing and `fstatat` /
/// `sharing_at` share one descriptor without per-file `CString` allocations.
struct OpenDir(*mut libc::DIR);

impl OpenDir {
    fn open(path: &Path) -> io::Result<Self> {
        let cpath = CString::new(path.as_os_str().as_bytes())
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "path contains NUL"))?;
        let flags = libc::O_RDONLY | libc::O_DIRECTORY | libc::O_NOFOLLOW | libc::O_CLOEXEC;
        // SAFETY: `cpath` is a valid NUL-terminated path.
        let fd = unsafe { libc::open(cpath.as_ptr(), flags) };
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: `fd` is a valid open directory descriptor; `fdopendir` takes ownership on success.
        let dir = unsafe { libc::fdopendir(fd) };
        if dir.is_null() {
            let err = io::Error::last_os_error();
            unsafe { libc::close(fd) };
            return Err(err);
        }
        Ok(Self(dir))
    }

    fn fd(&self) -> libc::c_int {
        // SAFETY: `self.0` is a live `DIR*`.
        unsafe { libc::dirfd(self.0) }
    }

    /// Reads the next entry name (skipping `.` and `..`) as a borrowed NUL-terminated CStr.
    fn next_name(&mut self) -> io::Result<Option<&CStr>> {
        loop {
            // SAFETY: `self.0` is a live `DIR*`. Reset `errno` to distinguish EOF from error.
            set_errno(0);
            let entry = unsafe { libc::readdir(self.0) };
            if entry.is_null() {
                let err = io::Error::last_os_error();
                return if err.raw_os_error() == Some(0) {
                    Ok(None)
                } else {
                    Err(err)
                };
            }
            // SAFETY: `d_name` is a NUL-terminated string within the `dirent` buffer.
            let name = unsafe { CStr::from_ptr((*entry).d_name.as_ptr()) };
            let bytes = name.to_bytes();
            if bytes == b"." || bytes == b".." {
                continue;
            }
            return Ok(Some(name));
        }
    }
}

impl Drop for OpenDir {
    fn drop(&mut self) {
        // SAFETY: `self.0` is owned and closed exactly once.
        unsafe { libc::closedir(self.0) };
    }
}

#[cfg(target_os = "macos")]
fn set_errno(val: libc::c_int) {
    // SAFETY: `__error()` returns a valid thread-local pointer to `errno`.
    unsafe {
        *libc::__error() = val;
    }
}

#[cfg(not(target_os = "macos"))]
fn set_errno(val: libc::c_int) {
    // SAFETY: `__errno_location()` returns a valid thread-local pointer to `errno`.
    unsafe {
        *libc::__errno_location() = val;
    }
}

fn fstat_at(dirfd: libc::c_int, name: &CStr) -> io::Result<libc::stat> {
    // SAFETY: zeroed `libc::stat` is valid POD; `name` is NUL-terminated.
    let mut st: libc::stat = unsafe { std::mem::zeroed() };
    let rc = unsafe { libc::fstatat(dirfd, name.as_ptr(), &mut st, libc::AT_SYMLINK_NOFOLLOW) };
    if rc == 0 {
        Ok(st)
    } else {
        Err(io::Error::last_os_error())
    }
}

/// How many folder levels below an item the walk also totals (`~/Library/Developer/Xcode/DerivedData` below
/// `~/Library/Developer`), so two measurements can say which folder of a large item grew.
const SPOT_LEVELS: usize = 2;

/// Where a file's bytes go: its item, and the deepest totalled folder that holds it (`spot`, components below the Data
/// volume's root; the item's own path for a file directly in it). Ordered by item first, so a shared file's owner does not
/// depend on the spots.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Owner {
    pub place: Place,
    pub spot: Vec<String>,
}

impl Owner {
    fn new(place: Place) -> Arc<Self> {
        let spot = place.rel.clone();
        Arc::new(Self { place, spot })
    }

    /// The owner of what the child folder `dir` holds.
    fn child(self: &Arc<Self>, dir: &Path) -> Arc<Self> {
        if self.spot.len() >= self.place.rel.len() + SPOT_LEVELS {
            return Arc::clone(self);
        }
        let mut spot = self.spot.clone();
        spot.push(
            dir.file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned(),
        );
        Arc::new(Self {
            place: self.place.clone(),
            spot,
        })
    }
}

/// What the walk found.
#[derive(Debug, Default)]
pub(crate) struct Walked {
    pub items: HashMap<Place, u64>,
    /// Bytes per folder up to `SPOT_LEVELS` below its item, each including the levels under it.
    pub spots: HashMap<Vec<String>, u64>,
    /// Folders that could not be read, by the path shown and why: how many were refused there.
    pub refused: BTreeMap<(Refusal, String), u64>,
}

impl Walked {
    /// Credits a shared file, settled at the end of the walk, to its item and to each totalled folder that holds it.
    pub(crate) fn settle(&mut self, owner: &Owner, bytes: u64) {
        *self.items.entry(owner.place.clone()).or_insert(0) += bytes;
        for depth in owner.place.rel.len() + 1..=owner.spot.len() {
            *self.spots.entry(owner.spot[..depth].to_vec()).or_insert(0) += bytes;
        }
    }
}

/// A hard link's or clone family's bytes and who holds them so far.
pub(crate) type Claims = HashMap<Key, (u64, Arc<Owner>)>;

/// Everything the parallel branches of one walk share.
#[derive(Clone, Copy)]
pub(crate) struct Walk<'a> {
    pub layout: &'a Layout,
    pub root: &'a Path,
    pub cancel: Option<&'a AtomicBool>,
    pub progress: ProgressCallback<'a>,
    /// The Data volume's file count, for progress.
    pub total: Option<u64>,
    pub entries: &'a AtomicU64,
    pub claims: &'a Mutex<Claims>,
    pub device: u64,
}

impl Walk<'_> {
    fn cancelled(&self) -> bool {
        self.cancel.is_some_and(|flag| flag.load(Ordering::Acquire))
    }

    fn rel(&self, path: &Path) -> Vec<String> {
        path.strip_prefix(self.root)
            .map(|rest| {
                rest.iter()
                    .map(|part| part.to_string_lossy().into_owned())
                    .collect()
            })
            .unwrap_or_default()
    }

    fn tick(&self) {
        let seen = self.entries.fetch_add(1, Ordering::Relaxed) + 1;
        if seen.is_multiple_of(REPORT_EVERY) {
            report(
                self.progress,
                "disk-breakdown",
                seen,
                self.total,
                "Measuring the disk",
            );
        }
    }
}

/// One branch of the walk; branches merge into their parent when they finish.
pub(crate) struct Branch<'a> {
    walk: Walk<'a>,
    found: Walked,
    /// Branch-local claims flushed once in `finish()` to avoid locking `walk.claims` per shared file.
    local_claims: Claims,
}

impl<'a> Branch<'a> {
    pub(crate) fn new(walk: Walk<'a>) -> Self {
        Self {
            walk,
            found: Walked::default(),
            local_claims: HashMap::new(),
        }
    }

    pub(crate) fn finish(self) -> Walked {
        if !self.local_claims.is_empty() {
            let mut claims = self
                .walk
                .claims
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            for (key, (bytes, owner)) in self.local_claims {
                match claims.get_mut(&key) {
                    Some((held, first)) => {
                        *held = (*held).max(bytes);
                        if owner < *first {
                            *first = owner;
                        }
                    }
                    None => {
                        claims.insert(key, (bytes, owner));
                    }
                }
            }
        }
        self.found
    }

    fn merge(&mut self, other: Walked) {
        for (place, bytes) in other.items {
            *self.found.items.entry(place).or_insert(0) += bytes;
        }
        for (spot, bytes) in other.spots {
            *self.found.spots.entry(spot).or_insert(0) += bytes;
        }
        for (key, count) in other.refused {
            *self.found.refused.entry(key).or_insert(0) += count;
        }
    }

    fn add(&mut self, place: &Place, bytes: u64) {
        if let Some(total) = self.found.items.get_mut(place) {
            *total = total.saturating_add(bytes);
        } else {
            self.found.items.insert(place.clone(), bytes);
        }
    }

    /// A folder whose children may belong to different items (the Data volume's root, `/Users`, the home, `~/Library`).
    pub(crate) fn walk_mixed(&mut self, dir: &Path, depth: usize) {
        if self.walk.cancelled() {
            return;
        }
        let mut open = match OpenDir::open(dir) {
            Ok(open) => open,
            Err(err) => {
                self.refuse(dir, Some(&err));
                return;
            }
        };
        let dirfd = open.fd();
        let parent = self.walk.rel(dir);
        let mut folders: Vec<(PathBuf, Option<Place>)> = Vec::new();
        loop {
            if self.walk.cancelled() {
                return;
            }
            let name = match open.next_name() {
                Ok(Some(name)) => name,
                Ok(None) => break,
                Err(_) => {
                    self.refuse(dir, None);
                    break;
                }
            };
            let Ok(st) = fstat_at(dirfd, name) else {
                continue;
            };
            self.walk.tick();
            let kind = st.st_mode & libc::S_IFMT;
            let is_dir = kind == libc::S_IFDIR;
            let is_file = kind == libc::S_IFREG;
            if !is_file && !(is_dir && st.st_dev as u64 == self.walk.device) {
                continue;
            }
            let name_os = OsStr::from_bytes(name.to_bytes());
            let mut rel = parent.clone();
            rel.push(name_os.to_string_lossy().into_owned());
            match self.walk.layout.classify(&rel, is_dir) {
                Class::Item(place) if is_dir => folders.push((dir.join(name_os), Some(place))),
                Class::Item(place) => {
                    let owner = Owner::new(place);
                    let bytes = self.file_stat(dirfd, name, &st, &owner);
                    self.add(&owner.place, bytes);
                }
                Class::Descend => folders.push((dir.join(name_os), None)),
            }
        }
        // Release the open directory descriptor before fanning out into child folders.
        drop(open);
        if folders.is_empty() {
            return;
        }
        if folders.len() == 1 {
            let (path, place) = &folders[0];
            match place {
                Some(place) => {
                    let bytes = self.walk_item(path, &Owner::new(place.clone()), depth + 1);
                    self.add(place, bytes);
                }
                None => self.walk_mixed(path, depth + 1),
            }
            return;
        }
        let walk = self.walk;
        let results: Vec<Walked> = folders
            .par_iter()
            .map(|(path, place)| {
                let mut branch = Branch::new(walk);
                match place {
                    Some(place) => {
                        let bytes = branch.walk_item(path, &Owner::new(place.clone()), depth + 1);
                        branch.add(place, bytes);
                    }
                    None => branch.walk_mixed(path, depth + 1),
                }
                branch.finish()
            })
            .collect();
        for found in results {
            self.merge(found);
        }
    }

    /// A child folder of `owner`'s: its bytes, kept under its own name too while it is near enough to its item.
    fn walk_child(&mut self, dir: &Path, owner: &Arc<Owner>, depth: usize) -> u64 {
        let child = owner.child(dir);
        let bytes = self.walk_item(dir, &child, depth);
        if bytes > 0 && !Arc::ptr_eq(&child, owner) {
            *self.found.spots.entry(child.spot.clone()).or_insert(0) += bytes;
        }
        bytes
    }

    /// A folder wholly inside `owner`'s item: the bytes it holds that nothing else claims.
    fn walk_item(&mut self, dir: &Path, owner: &Arc<Owner>, depth: usize) -> u64 {
        if self.walk.cancelled() {
            return 0;
        }
        if depth > MAX_DEPTH {
            self.refuse(dir, None);
            return 0;
        }
        let mut open = match OpenDir::open(dir) {
            Ok(open) => open,
            Err(err) => {
                self.refuse(dir, Some(&err));
                return 0;
            }
        };
        let dirfd = open.fd();
        let mut bytes = 0u64;
        let mut folders = Vec::new();
        loop {
            if self.walk.cancelled() {
                return 0;
            }
            let name = match open.next_name() {
                Ok(Some(name)) => name,
                Ok(None) => break,
                Err(_) => {
                    self.refuse(dir, None);
                    break;
                }
            };
            let Ok(st) = fstat_at(dirfd, name) else {
                continue;
            };
            self.walk.tick();
            let kind = st.st_mode & libc::S_IFMT;
            if kind == libc::S_IFREG {
                bytes = bytes.saturating_add(self.file_stat(dirfd, name, &st, owner));
            } else if kind == libc::S_IFDIR && st.st_dev as u64 == self.walk.device {
                folders.push(dir.join(OsStr::from_bytes(name.to_bytes())));
            }
        }
        drop(open);
        match folders.len() {
            0 => bytes,
            1 => bytes.saturating_add(self.walk_child(&folders[0], owner, depth + 1)),
            _ => {
                let walk = self.walk;
                let results: Vec<(u64, Walked)> = folders
                    .par_iter()
                    .map(|path| {
                        let mut branch = Branch::new(walk);
                        let bytes = branch.walk_child(path, owner, depth + 1);
                        (bytes, branch.finish())
                    })
                    .collect();
                for (more, found) in results {
                    bytes = bytes.saturating_add(more);
                    self.merge(found);
                }
                bytes
            }
        }
    }

    /// The bytes `name` inside `dirfd` adds to `owner` now: 0 when it is a hard link or clone settled at the end of the walk.
    fn file_stat(
        &mut self,
        dirfd: libc::c_int,
        name: &CStr,
        st: &libc::stat,
        owner: &Arc<Owner>,
    ) -> u64 {
        let allocated = (st.st_blocks.max(0) as u64).saturating_mul(512);
        if allocated == 0 {
            return 0;
        }
        let dev = st.st_dev as u64;
        let ino = st.st_ino;
        let nlink = u64::from(st.st_nlink);
        let sharing = sharing_at(dirfd, name);
        let (family, bytes) = match sharing {
            Sharing::Clone { id, .. } => (Some((1, dev, id)), allocated),
            Sharing::Partial { private } => (None, private.min(allocated)),
            Sharing::Unshared | Sharing::Unknown => (None, allocated),
        };
        let key = family.or_else(|| (nlink > 1).then_some((0, dev, ino)));
        let Some(key) = key else { return bytes };
        match self.local_claims.get_mut(&key) {
            Some((held, first)) => {
                *held = (*held).max(bytes);
                if !Arc::ptr_eq(owner, first) && owner < first {
                    *first = Arc::clone(owner);
                }
            }
            None => {
                self.local_claims.insert(key, (bytes, Arc::clone(owner)));
            }
        }
        0
    }

    /// Records a folder the walk could not read, under the path the breakdown names and why (WF7).
    fn refuse(&mut self, dir: &Path, err: Option<&io::Error>) {
        if err.is_some_and(|err| err.kind() == io::ErrorKind::NotFound) {
            return;
        }
        let rel = self.walk.rel(dir);
        let layout = self.walk.layout;
        let other_account = rel.first().map(String::as_str) == Some("Users")
            && rel.len() >= 2
            && rel[1] != "Shared"
            && !rel.starts_with(&layout.home);
        let (why, shown) = if other_account {
            (Refusal::OtherAccount, layout.display(&rel[..2]))
        } else {
            // macOS's privacy protection guards the user's data; outside the home an `EPERM` is System Integrity Protection,
            // which Full Disk Access does not open.
            let in_home = rel.len() > layout.home.len() && rel.starts_with(&layout.home);
            let refused = err.and_then(io::Error::raw_os_error) == Some(libc::EPERM);
            let why = if refused && in_home {
                Refusal::Privacy
            } else {
                Refusal::System
            };
            (why, shown_refusal(layout, &rel))
        };
        *self.found.refused.entry((why, shown)).or_insert(0) += 1;
    }
}

/// The path a refusal is shown under: an app container's parent (`~/Library/Containers`, not each container), else the
/// folder itself.
fn shown_refusal(layout: &Layout, rel: &[String]) -> String {
    match layout.classify(rel, true) {
        Class::Item(place) if place.kind == super::ItemKind::Container => {
            layout.display(&place.rel[..place.rel.len() - 1])
        }
        _ => layout.display(rel),
    }
}
