//! A document macOS shows as one item but keeps as a folder (LW4): a Logic
//! project, a Keynote deck. The list has one row for it, and it moves whole.
//! App and code bundles are not documents and are never listed.

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::SystemTime;

use crate::clean::fs_safe::{FileIdentity, PathFingerprint};

use super::discovery::is_dataless;

/// Document packages by extension, with the word a row names each by. They
/// count as packages even when their app is not installed and macOS knows
/// nothing of the extension. Only these can be moved from here: any other
/// package may be a library its app is using (a photo catalog, a database),
/// so it is listed without a tick.
const DOCUMENT_KINDS: &[(&str, &str)] = &[
    ("logicx", "Logic project"),
    ("band", "GarageBand project"),
    ("key", "Keynote presentation"),
    ("pages", "Pages document"),
    ("numbers", "Numbers spreadsheet"),
    ("rtfd", "Rich text document"),
    ("screenflow", "ScreenFlow project"),
    ("cmproj", "Camtasia project"),
];

/// Entries only a bundle of code holds, or a download in progress; and a git
/// project of its own, whose history a move would take along (`stamp`
/// refuses one deeper inside).
const NOT_A_DOCUMENT: &[&str] = &[
    "Contents/Info.plist",
    "Contents/MacOS",
    "Info.plist",
    ".git",
];

/// The word for a known document package; `None` for any other extension.
pub(super) fn document_kind(extension: &str) -> Option<&'static str> {
    DOCUMENT_KINDS
        .iter()
        .find(|(known, _)| *known == extension)
        .map(|(_, kind)| *kind)
}

/// True for a bundle of code, or a git project, rather than a document.
pub(super) fn is_no_document(dir: &Path) -> bool {
    NOT_A_DOCUMENT
        .iter()
        .any(|marker| fs::symlink_metadata(dir.join(marker)).is_ok())
}

/// What a package held when it was looked at. A folder's own fingerprint
/// does not change when a file deep inside does, so a move compares this too.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PackageStamp {
    entries: u64,
    /// The files' lengths together.
    length: u64,
    /// The newest change of anything inside, or of the package itself.
    pub changed: Option<SystemTime>,
    /// Space on disk, an upper bound of what removing it frees.
    pub(super) allocated: u64,
}

/// Why a package has no stamp.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Unstamped {
    /// Part of it cannot be read, or it is gone.
    Unreadable,
    /// Part of it is only in iCloud or lies on another volume.
    NotAllHere,
    /// A git project lies inside.
    HoldsProject,
    Cancelled,
}

/// Reads what is inside `dir` from metadata alone, following no symlink.
/// An error when that cannot be told of all of it: the package is not offered.
pub fn stamp(dir: &Path, cancel: Option<&AtomicBool>) -> Result<PackageStamp, Unstamped> {
    let unreadable = |_| Unstamped::Unreadable;
    let root = fs::symlink_metadata(dir)
        .ok()
        .filter(|m| m.is_dir())
        .ok_or(Unstamped::Unreadable)?;
    let device = root.dev();
    let mut stamp = PackageStamp {
        entries: 0,
        length: 0,
        changed: root.modified().ok(),
        allocated: 0,
    };
    let mut pending = vec![dir.to_path_buf()];
    while let Some(folder) = pending.pop() {
        for entry in fs::read_dir(&folder).map_err(unreadable)? {
            if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
                return Err(Unstamped::Cancelled);
            }
            let entry = entry.map_err(unreadable)?;
            let meta = entry.metadata().map_err(unreadable)?;
            if meta.dev() != device || is_dataless(&meta) {
                return Err(Unstamped::NotAllHere);
            }
            if entry.file_name() == ".git" {
                return Err(Unstamped::HoldsProject);
            }
            stamp.entries += 1;
            stamp.changed = stamp.changed.max(meta.modified().ok());
            if meta.is_dir() {
                pending.push(entry.path());
            } else if meta.is_file() {
                stamp.length = stamp.length.saturating_add(meta.len());
                stamp.allocated = stamp
                    .allocated
                    .saturating_add(meta.blocks().saturating_mul(512));
            }
        }
    }
    Ok(stamp)
}

/// True when every regular file in `dir` is one `known` holds; false when
/// that cannot be told.
pub(super) fn holds_only(dir: &Path, known: &HashSet<FileIdentity>) -> bool {
    let mut pending = vec![dir.to_path_buf()];
    while let Some(folder) = pending.pop() {
        let Ok(entries) = fs::read_dir(&folder) else {
            return false;
        };
        for entry in entries {
            let Ok((path, meta)) = entry.and_then(|e| Ok((e.path(), e.metadata()?))) else {
                return false;
            };
            if meta.is_dir() {
                pending.push(path);
            } else if !known.contains(&PathFingerprint::of(&meta).identity())
                && path.file_name() != Some(".DS_Store".as_ref())
            {
                return false;
            }
        }
    }
    true
}
