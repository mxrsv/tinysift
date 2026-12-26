//! Duplicates: files in the user's own folders whose bytes are identical,
//! found read-only, one copy of each group kept and the others moved to the
//! Trash only when picked. The walk is Large Files' (NL1: never inside an
//! app bundle, a package library, a git work tree or an iCloud placeholder);
//! the moves are Large Files' [`move_run`](super::large_files::move_run),
//! each copy guarded by its group's keeper. The figure a group shows is what
//! emptying the Trash would free: an APFS clone or a hard link that keeps
//! the blocks elsewhere frees nothing, and is never counted as a copy.
//! [`share`] is the other way to free the same bytes: every file stays, and
//! each picked copy becomes an APFS clone of its keeper.

pub mod drives;
mod figures;
mod folders;
mod keeper;
mod kind;
mod matcher;
pub mod share;

use std::path::{Path, PathBuf};
use std::time::SystemTime;

use super::freed_size::Sharing;
use super::fs_safe::PathFingerprint;

pub use figures::{Evaluation, Lock, MemberFigure};
pub use folders::{FolderGroup, FolderMember};
pub use keeper::KeepReason;
pub use kind::Kind;
pub use matcher::{scan_duplicates, DuplicatesWalk, MIN_FILE_BYTES, MIN_PHOTO_OR_DOCUMENT_BYTES};

/// iCloud Drive's own folder. The other apps' folders beside it hold their
/// documents, and are never looked into.
pub fn icloud_drive(home: &Path) -> PathBuf {
    home.join("Library/Mobile Documents/com~apple~CloudDocs")
}

/// The folders whose files are in iCloud Drive.
pub(crate) struct Synced(Vec<PathBuf>);

impl Synced {
    /// Its own folder, and the home's Desktop and Documents when iCloud
    /// Drive syncs them: it then holds a way to each.
    fn of(home: &Path) -> Self {
        let drive = icloud_drive(home);
        let identity = |path: PathBuf| {
            let meta = std::fs::metadata(path).ok()?;
            Some(PathFingerprint::of(&meta).identity())
        };
        let mut folders: Vec<PathBuf> = ["Desktop", "Documents"]
            .into_iter()
            .filter(|name| {
                let synced = identity(drive.join(name));
                synced.is_some() && synced == identity(home.join(name))
            })
            .map(|name| home.join(name))
            .collect();
        folders.push(drive);
        Self(folders)
    }

    /// None, for a scan that was not asked about iCloud Drive.
    fn none() -> Self {
        Self(Vec::new())
    }

    fn holds(&self, path: &Path) -> bool {
        self.0.iter().any(|folder| path.starts_with(folder))
    }
}

/// What one scan found.
#[derive(Debug, Clone, Default)]
pub struct DuplicateScan {
    /// Groups whose copies free something with the suggested keeper,
    /// largest figure first.
    pub groups: Vec<DuplicateGroup>,
    /// Folders with the same contents, largest figure first; empty unless
    /// the scan was asked for them. No file in one can be picked in `groups`.
    pub folder_groups: Vec<FolderGroup>,
    /// Groups of identical files that free nothing with the suggested keeper
    /// (every copy shares its blocks with what stays, or with a file outside
    /// the scan, and none of those can stay instead): counted, never listed.
    pub shared_groups: u64,
    /// Folders that exist but could not be listed.
    pub unreadable: Vec<PathBuf>,
    /// Candidates that could not be read to the end: never in a group.
    pub unread_files: Vec<PathBuf>,
    /// Entries the walk looked at.
    pub visited: u64,
    /// Bytes hashed, partial and full reads together.
    pub bytes_read: u64,
}

/// Files with the same bytes. Exactly one member is the keeper.
#[derive(Debug, Clone)]
pub struct DuplicateGroup {
    /// Each member's length.
    pub bytes: u64,
    pub kind: Kind,
    /// In path order of each member's first link.
    pub members: Vec<Member>,
    /// The suggested keeper (K1), an index into `members`.
    pub keeper: usize,
    pub keep_reason: KeepReason,
}

/// One file of a group: an inode, with every link of it the scan met.
#[derive(Debug, Clone)]
pub struct Member {
    /// The first link in path order.
    pub path: PathBuf,
    /// The other links of the same inode the scan met, in path order. A
    /// move takes every one of them.
    pub other_links: Vec<PathBuf>,
    /// The inode's link count: more than the links met means one lies
    /// outside the scan, and moving these frees nothing.
    pub nlink: u64,
    /// The file as the scan saw it; every link has the same.
    pub fingerprint: PathFingerprint,
    pub created: Option<SystemTime>,
    pub modified: Option<SystemTime>,
    /// Allocated bytes, 512-byte blocks.
    pub allocated: u64,
    /// It lies in a folder group, so it goes only with its folder.
    pub in_folder_group: bool,
    /// A link of it is in iCloud Drive. Told only by a scan that looked there.
    pub in_icloud_drive: bool,
    /// It is on another drive than the home: shown, never moved.
    pub on_another_drive: bool,
    pub(crate) sharing: Sharing,
    pub(crate) device: u64,
    /// Its length in bytes, the same for every member of a group.
    pub(crate) length: u64,
}

impl Member {
    /// Every link of the member, its own path first.
    pub fn links(&self) -> impl Iterator<Item = &PathBuf> {
        std::iter::once(&self.path).chain(&self.other_links)
    }
}

impl DuplicateGroup {
    /// Reads again how `member` shares its blocks: replacing a copy with a
    /// clone of it changes that, and a later figure must know.
    pub fn refresh_sharing(&mut self, member: usize) {
        if let Some(member) = self.members.get_mut(member) {
            member.sharing = super::freed_size::sharing_of(&member.path);
        }
    }
}

#[cfg(test)]
mod tests;
