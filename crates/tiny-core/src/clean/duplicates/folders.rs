//! Identical folders, built from the file groups a scan just found. Two
//! folders match when they hold the same names at the same places and every
//! file has the same bytes, at any depth; a folder holding anything the walk
//! passes over is never offered ([`FolderListing`]). A cheap test on the
//! files already hashed picks the candidates; only those are listed whole,
//! and only their small files are still to be read.
//!
//! A folder group takes the place of the file groups inside it: the widest
//! match goes first, no folder lies in two groups, and [`cover_files`] leaves no
//! file to be picked both by itself and with its folder.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Mutex;
use std::time::SystemTime;

use rayon::prelude::*;

use crate::clean::folder_listing::{feed_path, FolderListing};
use crate::clean::freed_size::{union_bytes, SharedBlocks};
use crate::clean::fs_safe::{FileIdentity, PathFingerprint};
use crate::clean::private_size::PrivateSize;

use super::figures::{Evaluation, Lock, MemberFigure};
use super::keeper::{order, suggest_places, suggest_unlocked, KeepReason, Place};
use super::matcher::{full_hash, DuplicatesWalk, Target};
use super::{icloud_drive, DuplicateGroup, Member, Synced};

/// A folder of one file is that file's row, not a folder's.
const MIN_FILES: u64 = 2;

/// The home's own folders, and iCloud Drive's of the same names: never a copy of another folder to be moved, only
/// what is in them.
const HOME_FOLDERS: &[&str] = &[
    "Applications",
    "Desktop",
    "Documents",
    "Downloads",
    "Library",
    "Movies",
    "Music",
    "Pictures",
    "Public",
];

/// Folders with the same contents. Exactly one member is the keeper.
#[derive(Debug, Clone)]
pub struct FolderGroup {
    /// Files in each folder, at any depth.
    pub files: u64,
    /// Each folder's files' lengths together.
    pub bytes: u64,
    /// In path order.
    pub members: Vec<FolderMember>,
    /// The suggested keeper, an index into `members`.
    pub keeper: usize,
    pub keep_reason: KeepReason,
}

#[derive(Debug, Clone)]
pub struct FolderMember {
    pub path: PathBuf,
    /// The folder as the scan saw it.
    pub fingerprint: PathFingerprint,
    pub created: Option<SystemTime>,
    pub modified: Option<SystemTime>,
    /// As for a file's [`Member`].
    pub in_icloud_drive: bool,
    /// Everything in it: a move lists it again and takes the folder only
    /// when nothing changed.
    pub listing: FolderListing,
    /// What moving it alone frees.
    size: PrivateSize,
    shared: SharedBlocks,
}

impl FolderGroup {
    /// The figures with `keeper` staying and the copies at `picked` moving,
    /// as for a file group. The keeper and locked copies count nothing.
    pub fn evaluate(&self, keeper: usize, picked: &[usize]) -> Evaluation {
        let copies = self.all_copies(keeper);
        let everything: Vec<usize> = (0..self.members.len()).collect();
        let with_copies = self.completes(&copies);
        let with_all = self.completes(&everything);
        let members: Vec<MemberFigure> = (0..self.members.len())
            .map(|i| {
                let frees = self.members[i].size.bytes;
                let lock = if i == keeper || frees > 0 || !with_copies[i].is_empty() {
                    None
                } else if !with_all[i].is_empty() {
                    Some(Lock::SharesBlocksWithKept)
                } else {
                    Some(Lock::SharesBlocksOutside)
                };
                MemberFigure {
                    frees: if i == keeper { 0 } else { frees },
                    lock,
                }
            })
            .collect();
        let counted: Vec<usize> = copies
            .into_iter()
            .filter(|i| picked.contains(i) && members[*i].lock.is_none())
            .collect();
        Evaluation {
            frees: self.freed(&counted),
            members,
        }
    }

    /// Every folder but the keeper, the whole group's pick.
    pub fn all_copies(&self, keeper: usize) -> Vec<usize> {
        (0..self.members.len()).filter(|&i| i != keeper).collect()
    }

    /// Per member, the shared blocks it holds that moving all of `which`
    /// frees; nothing for a member not in `which`.
    fn completes(&self, which: &[usize]) -> Vec<SharedBlocks> {
        let mut shared = vec![SharedBlocks::default(); self.members.len()];
        for &i in which {
            shared[i] = self.members[i].shared.clone();
        }
        SharedBlocks::retain_freeing(&mut shared.iter_mut().collect::<Vec<_>>());
        shared
    }

    /// Whether the usual keeper of `order` frees nothing but another would:
    /// the first such one that `allowed` accepts. Every block the group could
    /// free is then partly the usual keeper's, so one that does not hold them
    /// all does it.
    fn other_keeper(&self, order: &[usize], allowed: impl Fn(usize) -> bool) -> Option<usize> {
        let everything: Vec<usize> = (0..self.members.len()).collect();
        let held = self.completes(&everything);
        let freeable: HashSet<_> = held.iter().flat_map(SharedBlocks::keys).collect();
        let usual_has_its_own = self.members[order[0]].size.bytes > 0;
        order[1..].iter().copied().find(|&i| {
            allowed(i)
                && (usual_has_its_own
                    || held[i].keys().collect::<HashSet<_>>().len() < freeable.len())
        })
    }

    /// The same file as `path` in the folder at `other`, when `path` lies in
    /// the folder at `member`.
    pub fn twin(
        &self,
        member: usize,
        other: usize,
        path: &Path,
    ) -> Option<(PathBuf, PathFingerprint)> {
        let relative = path.strip_prefix(&self.members[member].path).ok()?;
        let other = &self.members[other];
        let fingerprint = other.listing.fingerprint_of(relative)?;
        Some((other.path.join(relative), fingerprint.clone()))
    }

    /// Measures `member` again, as [`DuplicateGroup::refresh_sharing`] does
    /// for a file: a file in it may share its blocks with a new clone. One
    /// that cannot be measured keeps its figure.
    pub fn refresh_sharing(&mut self, member: usize) {
        if let Some(member) = self.members.get_mut(member) {
            if let Ok((size, shared)) = member.listing.measure(&member.path) {
                (member.size, member.shared) = (size, shared);
            }
        }
    }

    /// What moving the folders at `which` together frees.
    fn freed(&self, which: &[usize]) -> PrivateSize {
        let (shared, upper_bound) = union_bytes(which.iter().map(|&i| &self.members[i].shared));
        which.iter().fold(
            PrivateSize {
                bytes: shared,
                exact: !upper_bound,
            },
            |sum, &i| PrivateSize {
                bytes: sum.bytes.saturating_add(self.members[i].size.bytes),
                exact: sum.exact && self.members[i].size.exact,
            },
        )
    }
}

/// What the scan knows once every listed file is hashed.
pub(super) struct Hashed<'a> {
    /// Per set of identical files, its members.
    pub groups: &'a [Vec<Member>],
    /// Every path the walk listed, matched or not.
    pub listed: &'a [PathBuf],
    pub synced: &'a Synced,
}

/// The folder groups, widest first. `None` when cancelled.
pub(super) fn find(
    walk: &DuplicatesWalk<'_>,
    device: u64,
    hashed: &Hashed<'_>,
    cancel: Option<&AtomicBool>,
    read: &AtomicU64,
    progress: &(dyn Fn(u64, u64) + Sync),
) -> Option<Vec<FolderGroup>> {
    let cancelled = || cancel.is_some_and(|flag| flag.load(Ordering::Acquire));
    let known: BTreeMap<&Path, (usize, &Member)> = hashed
        .groups
        .iter()
        .enumerate()
        .flat_map(|(at, members)| {
            members
                .iter()
                // Folders are matched on the home's drive only.
                .filter(|m| !m.on_another_drive)
                .flat_map(move |m| m.links().map(move |link| (link.as_path(), (at, m))))
        })
        .collect();
    let candidates = candidates(walk, hashed.listed, &known);
    let small = SmallFiles::default();
    let mut taken = Taken::default();
    let mut found = Vec::new();
    let total = candidates.len() as u64;
    for (done, folders) in candidates.into_iter().enumerate() {
        progress(done as u64, total);
        let listed: Vec<(PathBuf, FolderListing)> = folders
            .into_par_iter()
            .filter(|folder| !taken.overlaps(folder))
            .filter_map(|folder| {
                let listing = FolderListing::read(&folder, walk.home, device, cancel)?;
                (listing.file_count() >= MIN_FILES).then_some((folder, listing))
            })
            .collect();
        for folders in same_shape(listed) {
            let mut by_contents: BTreeMap<[u8; 32], Vec<(PathBuf, FolderListing)>> =
                BTreeMap::new();
            let digests: Vec<_> = folders
                .into_par_iter()
                .filter_map(|(folder, listing)| {
                    let digest = contents(&folder, &listing, walk, &known, &small, cancel, read)?;
                    Some((digest, folder, listing))
                })
                .collect();
            for (digest, folder, listing) in digests {
                by_contents
                    .entry(digest)
                    .or_default()
                    .push((folder, listing));
            }
            for folders in by_contents.into_values() {
                if let Some(group) = group_of(folders, walk.home, hashed.synced) {
                    taken.add(&group);
                    found.push(group);
                }
            }
        }
        if cancelled() {
            return None;
        }
    }
    progress(total, total);
    Some(found)
}

/// Folders that may match: sets of two or more whose hashed files are the
/// same at the same places. A folder holding a listed file that has no copy
/// cannot match another. Sets with more files first, so a folder is looked
/// at before the ones inside it.
fn candidates(
    walk: &DuplicatesWalk<'_>,
    listed: &[PathBuf],
    known: &BTreeMap<&Path, (usize, &Member)>,
) -> Vec<Vec<PathBuf>> {
    let folders_above = |path: &Path| -> Vec<PathBuf> {
        path.ancestors()
            .skip(1)
            .take_while(|folder| !walk.roots().any(|root| root == *folder))
            .map(Path::to_path_buf)
            .collect()
    };
    let mut unmatched: HashSet<PathBuf> = HashSet::new();
    for path in listed.iter().filter(|p| !known.contains_key(p.as_path())) {
        for folder in folders_above(path) {
            if !unmatched.insert(folder) {
                break;
            }
        }
    }
    // Per folder its matched files, and the sum of a hash of each: enough to
    // pick candidates, which are then compared for certain.
    let mut sums: HashMap<PathBuf, (u64, u128)> = HashMap::new();
    for (path, (group, _)) in known {
        for folder in folders_above(path) {
            if unmatched.contains(&folder) {
                // So is every folder above it.
                break;
            }
            if is_home_folder(&folder, walk.home) {
                continue;
            }
            let Ok(relative) = path.strip_prefix(&folder) else {
                continue;
            };
            let mut hasher = blake3::Hasher::new();
            feed_path(&mut hasher, relative);
            hasher.update(&(*group as u64).to_le_bytes());
            let mut hash = [0u8; 16];
            hasher.finalize_xof().fill(&mut hash);
            let (files, sum) = sums.entry(folder).or_default();
            *files += 1;
            *sum = sum.wrapping_add(u128::from_le_bytes(hash));
        }
    }
    let mut sets: HashMap<(u64, u128), Vec<PathBuf>> = HashMap::new();
    for (folder, sum) in sums {
        sets.entry(sum).or_default().push(folder);
    }
    let mut sets: Vec<(u64, Vec<PathBuf>)> = sets
        .into_iter()
        .map(|((files, _), folders)| (files, folders))
        .filter(|(_, folders)| folders.len() > 1)
        .collect();
    for (_, folders) in &mut sets {
        folders.sort_by_cached_key(|f| (f.components().count(), f.clone()));
    }
    sets.sort_by_cached_key(|(files, folders)| {
        (
            std::cmp::Reverse(*files),
            folders[0].components().count(),
            folders[0].clone(),
        )
    });
    sets.into_iter().map(|(_, folders)| folders).collect()
}

fn is_home_folder(folder: &Path, home: &Path) -> bool {
    let parent = folder.parent();
    (parent == Some(home) || parent == Some(&icloud_drive(home)))
        && folder.file_name().is_some_and(|name| {
            HOME_FOLDERS
                .iter()
                .any(|own| name.eq_ignore_ascii_case(own))
        })
}

/// Sets of two or more with the same names, kinds and lengths.
fn same_shape(listed: Vec<(PathBuf, FolderListing)>) -> Vec<Vec<(PathBuf, FolderListing)>> {
    let mut sets: BTreeMap<[u8; 32], Vec<(PathBuf, FolderListing)>> = BTreeMap::new();
    for item in listed {
        sets.entry(item.1.shape()).or_default().push(item);
    }
    sets.into_values().filter(|set| set.len() > 1).collect()
}

/// Files under the scan's floor, each read once: when a pair of folders is
/// no group, the folders inside it are compared next.
#[derive(Default)]
struct SmallFiles(Mutex<HashMap<FileIdentity, (PathFingerprint, [u8; 32])>>);

impl SmallFiles {
    fn hash(
        &self,
        path: &Path,
        fingerprint: &PathFingerprint,
        length: u64,
        cancel: Option<&AtomicBool>,
        read: &AtomicU64,
    ) -> Option<[u8; 32]> {
        let identity = fingerprint.identity();
        let known = || self.0.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((seen, digest)) = known().get(&identity) {
            if seen == fingerprint {
                return Some(*digest);
            }
        }
        let target = Target {
            path,
            identity,
            length,
        };
        let digest = full_hash(&target, cancel, read, &|_| {}).ok()??;
        known().insert(identity, (fingerprint.clone(), digest));
        Some(digest)
    }
}

/// A hash of every name and every file's bytes in the folder. A file the
/// scan hashed stands for its group, as long as it is still that file; any
/// other is read now. `None` when one cannot be vouched for.
fn contents(
    folder: &Path,
    listing: &FolderListing,
    walk: &DuplicatesWalk<'_>,
    known: &BTreeMap<&Path, (usize, &Member)>,
    small: &SmallFiles,
    cancel: Option<&AtomicBool>,
    read: &AtomicU64,
) -> Option<[u8; 32]> {
    let mut hasher = blake3::Hasher::new();
    for entry in listing.entries() {
        feed_path(&mut hasher, &entry.relative);
        let Some(length) = entry.length else {
            hasher.update(b"d");
            continue;
        };
        let path = folder.join(&entry.relative);
        if let Some((group, member)) = known.get(path.as_path()) {
            if member.fingerprint != entry.fingerprint {
                return None;
            }
            hasher.update(b"g");
            hasher.update(&(*group as u64).to_le_bytes());
        } else if walk.lists(&path, length) || walk.ignores(&path, folder) {
            // New since the walk, unreadable then, or left alone by the
            // user's `.tinyignore`.
            return None;
        } else {
            let digest = small.hash(&path, &entry.fingerprint, length, cancel, read)?;
            hasher.update(b"f");
            hasher.update(&digest);
        }
    }
    Some(*hasher.finalize().as_bytes())
}

/// The group of `folders`, which hold the same; `None` when moving copies
/// would free nothing whichever well-placed one stays.
fn group_of(
    mut folders: Vec<(PathBuf, FolderListing)>,
    home: &Path,
    synced: &Synced,
) -> Option<FolderGroup> {
    folders.sort_by(|a, b| a.0.cmp(&b.0));
    // One folder reached by two ways is no copy of itself.
    let mut met = HashSet::new();
    let members: Vec<FolderMember> = folders
        .into_iter()
        .filter(|(_, listing)| met.insert(listing.entries()[0].fingerprint.identity()))
        .filter_map(|(path, listing)| {
            let meta = std::fs::symlink_metadata(&path).ok()?;
            let (size, shared) = listing.measure(&path).ok()?;
            Some(FolderMember {
                fingerprint: listing.entries()[0].fingerprint.clone(),
                created: meta.created().ok(),
                modified: meta.modified().ok(),
                in_icloud_drive: synced.holds(&path),
                path,
                listing,
                size,
                shared,
            })
        })
        .collect();
    if members.len() < 2 {
        return None;
    }
    let places: Vec<Place<'_>> = members
        .iter()
        .map(|m| Place {
            path: &m.path,
            created: m.created,
            is_folder: true,
            in_icloud_drive: m.in_icloud_drive,
            on_another_drive: false,
        })
        .collect();
    let (keeper, keep_reason) = suggest_places(&places, home);
    let order = order(&places, home);
    let low: Vec<bool> = places.iter().map(|place| place.is_low(home)).collect();
    let mut group = FolderGroup {
        files: members[0].listing.file_count(),
        bytes: members[0].listing.bytes(),
        members,
        keeper,
        keep_reason,
    };
    let frees = |group: &FolderGroup, keeper| {
        group
            .evaluate(keeper, &group.all_copies(keeper))
            .frees
            .bytes
    };
    if frees(&group, keeper) == 0 {
        // As for a file group: keep one whose blocks stay anyway, never one
        // in a worse place than the usual keeper.
        let other = group.other_keeper(&order, |i| low[keeper] || !low[i])?;
        if frees(&group, other) == 0 {
            return None;
        }
        group.keeper = other;
        group.keep_reason = KeepReason::SharesSpaceOutside;
    }
    Some(group)
}

/// The folders of the groups found so far.
#[derive(Default)]
struct Taken {
    /// Each folder, and whether it is its group's suggested keeper.
    folders: HashMap<PathBuf, bool>,
    /// Every folder that holds one.
    above: HashSet<PathBuf>,
}

impl Taken {
    fn add(&mut self, group: &FolderGroup) {
        for (i, member) in group.members.iter().enumerate() {
            self.folders.insert(member.path.clone(), i == group.keeper);
            self.above
                .extend(member.path.ancestors().skip(1).map(Path::to_path_buf));
        }
    }

    /// True for a folder in a group, inside one or around one.
    fn overlaps(&self, folder: &Path) -> bool {
        self.above.contains(folder) || self.holding(folder).is_some()
    }

    /// Whether the taken folder at or above `path` is a suggested keeper;
    /// `None` when there is no such folder.
    fn holding(&self, path: &Path) -> Option<bool> {
        path.ancestors()
            .find_map(|folder| self.folders.get(folder).copied())
    }
}

/// Takes the files of `folders` out of the file groups. A group wholly
/// inside them goes; one with copies elsewhere keeps those and one member
/// inside a suggested keeper folder, locked: the copies elsewhere can go
/// because it stays, and it goes only with its folder.
pub(super) fn cover_files(groups: &mut Vec<DuplicateGroup>, folders: &[FolderGroup], home: &Path) {
    let mut taken = Taken::default();
    for group in folders {
        taken.add(group);
    }
    if taken.folders.is_empty() {
        return;
    }
    let inside = |m: &Member| m.links().any(|link| taken.holding(link).is_some());
    // The link in the folder that stays names the file.
    let standing_in = |m: &Member| {
        let links: Vec<&PathBuf> = m.links().collect();
        let at = links
            .iter()
            .position(|link| taken.holding(link) == Some(true))?;
        let mut member = m.clone();
        member.path = links[at].clone();
        member.other_links = links.iter().map(|&link| link.clone()).collect();
        member.other_links.remove(at);
        member.in_folder_group = true;
        Some(member)
    };
    groups.retain_mut(|group| {
        if !group.members.iter().any(inside) {
            return true;
        }
        let representative = group.members.iter().find_map(standing_in);
        group.members.retain(|m| !inside(m));
        if group.members.is_empty() {
            return false;
        }
        group.members.extend(representative);
        if group.members.len() < 2 {
            return false;
        }
        group.members.sort_by(|a, b| a.path.cmp(&b.path));
        // A copy on another drive is shown, though it cannot be moved.
        suggest_unlocked(group, home) || group.members.iter().any(|m| m.on_another_drive)
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::clean::freed_size::{FileFacts, FreedBytes, Sharing};

    /// A member of an empty folder on disk with `facts` as its files.
    fn member(folder: &Path, facts: &[FileFacts]) -> FolderMember {
        let mut freed = FreedBytes::with_query(|_| Sharing::Unknown);
        facts.iter().for_each(|f| freed.add(*f));
        let (bytes, upper_bound, shared) = freed.finish_shared();
        let meta = std::fs::symlink_metadata(folder).unwrap();
        FolderMember {
            path: folder.to_path_buf(),
            fingerprint: PathFingerprint::of(&meta),
            created: None,
            modified: None,
            in_icloud_drive: false,
            listing: FolderListing::read(
                folder,
                Path::new("/"),
                std::os::unix::fs::MetadataExt::dev(&meta),
                None,
            )
            .unwrap(),
            size: PrivateSize {
                bytes,
                exact: !upper_bound,
            },
            shared,
        }
    }

    /// Two folders hold the links of one file that is a clone of the kept
    /// folder's: together they complete the links, never the clone family.
    #[test]
    fn a_linked_clone_of_what_stays_is_locked() {
        let dir = tempfile::tempdir().unwrap();
        let file = |ino, nlink, sharing| FileFacts {
            dev: 1,
            ino,
            nlink,
            allocated: 4096,
            sharing,
        };
        let clone = Sharing::Clone { id: 9, members: 2 };
        let group = FolderGroup {
            files: 2,
            bytes: 8192,
            members: vec![
                member(dir.path(), &[file(1, 2, clone)]),
                member(dir.path(), &[file(1, 2, clone)]),
                member(dir.path(), &[file(2, 1, clone)]),
                member(dir.path(), &[file(3, 1, Sharing::Unshared)]),
            ],
            keeper: 2,
            keep_reason: KeepReason::FirstByPath,
        };
        let kept = group.evaluate(2, &[0, 1, 3]);
        let locks: Vec<_> = kept.members.iter().map(|m| m.lock).collect();
        let with_kept = Some(Lock::SharesBlocksWithKept);
        assert_eq!(locks, [with_kept, with_kept, None, None]);
        assert_eq!(kept.frees.bytes, 4096);
        // With the independent one staying, all three free one copy together.
        let all = group.evaluate(3, &[0, 1, 2]);
        assert!(all.members.iter().all(|m| m.lock.is_none()));
        assert_eq!(all.frees.bytes, 4096);
        assert_eq!(group.evaluate(3, &[0, 1]).frees.bytes, 0);
    }

    /// Three folders hold one clone family between them, two by links of one
    /// inode: only the folder outside the family can stay and free it.
    #[test]
    fn the_other_keeper_is_one_that_frees_something() {
        let dir = tempfile::tempdir().unwrap();
        let file = |ino, nlink, sharing| FileFacts {
            dev: 1,
            ino,
            nlink,
            allocated: 4096,
            sharing,
        };
        let clone = Sharing::Clone { id: 9, members: 2 };
        let group = FolderGroup {
            files: 2,
            bytes: 8192,
            members: vec![
                member(dir.path(), &[file(1, 2, clone)]),
                member(dir.path(), &[file(1, 2, clone)]),
                member(dir.path(), &[file(2, 1, clone)]),
                member(dir.path(), &[file(3, 2, Sharing::Unshared)]),
            ],
            keeper: 0,
            keep_reason: KeepReason::FirstByPath,
        };
        let frees = |keeper| {
            let copies = group.all_copies(keeper);
            group.evaluate(keeper, &copies).frees.bytes
        };
        assert_eq!([0, 1, 2, 3].map(frees), [0, 0, 0, 4096]);
        assert_eq!(group.other_keeper(&[0, 1, 2, 3], |_| true), Some(3));
        assert_eq!(group.other_keeper(&[0, 1, 2, 3], |i| i != 3), None);
    }
}
