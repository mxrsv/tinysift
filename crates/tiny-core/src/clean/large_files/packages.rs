//! A document macOS shows as one item but keeps as a folder (LW4): a Logic
//! project, a Keynote deck. The list has one row for it, and it moves whole.
//! App and code bundles are not documents and are never listed.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::SystemTime;

use super::discovery::is_dataless;

/// Document packages by extension, with the word a row names each by. They
/// count as packages even when their app is not installed and macOS knows
/// nothing of the extension.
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

/// Entries only a bundle of code holds, or a download in progress.
const CODE_MARKERS: &[&str] = &["Contents/Info.plist", "Contents/MacOS", "Info.plist"];

/// The word for a known document package; `None` for any other extension.
pub(super) fn document_kind(extension: &str) -> Option<&'static str> {
    DOCUMENT_KINDS
        .iter()
        .find(|(known, _)| *known == extension)
        .map(|(_, kind)| *kind)
}

/// True for a bundle of code rather than someone's document.
pub(super) fn is_code_bundle(dir: &Path) -> bool {
    CODE_MARKERS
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

/// Reads what is inside `dir` from metadata alone, following no symlink.
/// `None` when part of it cannot be read, is only in iCloud, lies on another
/// volume, or `cancel` is set: such a package is not offered.
pub fn stamp(dir: &Path, cancel: Option<&AtomicBool>) -> Option<PackageStamp> {
    let root = fs::symlink_metadata(dir).ok().filter(|m| m.is_dir())?;
    let device = root.dev();
    let mut stamp = PackageStamp {
        entries: 0,
        length: 0,
        changed: root.modified().ok(),
        allocated: 0,
    };
    let mut pending = vec![dir.to_path_buf()];
    while let Some(folder) = pending.pop() {
        for entry in fs::read_dir(&folder).ok()? {
            if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
                return None;
            }
            let entry = entry.ok()?;
            let meta = entry.metadata().ok()?;
            if meta.dev() != device || is_dataless(&meta) {
                return None;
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
    Some(stamp)
}
