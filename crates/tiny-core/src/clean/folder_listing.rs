//! Every entry of one folder at any depth, each with its fingerprint: what
//! Duplicates compares two folders by, and what a move lists again right
//! before it takes one. A folder that holds anything the Duplicates walk
//! passes over has no listing: a symlink, a hidden item, a package, build
//! output, a virtual machine, another volume, a file whose bytes are in
//! iCloud or that has a resource fork, or an item that cannot be read. So a listed folder holds nothing
//! nobody looked at. The one exception is `.DS_Store`, which Finder writes
//! in any folder it shows: it is left out, never compared.

use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use super::freed_size::{FreedBytes, SharedBlocks};
use super::fs_safe::PathFingerprint;
use super::large_files::discovery::{enters_folder, is_dataless};
use super::private_size::PrivateSize;

/// `XATTR_RESOURCEFORK_NAME`, missing from the libc crate.
#[cfg(target_os = "macos")]
const RESOURCE_FORK: &std::ffi::CStr = c"com.apple.ResourceFork";
/// Finder's view settings for the folder it lies in.
const FINDER_SETTINGS: &str = ".DS_Store";

/// One entry, in the folder's own terms.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct ListedEntry {
    /// Its path from the folder; empty for the folder itself.
    pub relative: PathBuf,
    pub fingerprint: PathFingerprint,
    /// A file's length; `None` for a folder.
    pub length: Option<u64>,
}

/// A whole folder. Two listings of one folder are equal when nothing in it
/// was added, removed, replaced or edited between them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FolderListing {
    /// The folder itself first, then every entry in path order.
    entries: Vec<ListedEntry>,
}

impl FolderListing {
    /// Reads only names and metadata. `None` when the folder holds anything
    /// this module's rule refuses, is not on `device`, or `cancel` is set.
    pub(crate) fn read(
        folder: &Path,
        home: &Path,
        device: u64,
        cancel: Option<&AtomicBool>,
    ) -> Option<Self> {
        let root = fs::symlink_metadata(folder).ok()?;
        if !root.is_dir() || root.dev() != device || is_dataless(&root) {
            return None;
        }
        let mut entries = vec![ListedEntry {
            relative: PathBuf::new(),
            fingerprint: PathFingerprint::of(&root),
            length: None,
        }];
        let mut pending = vec![PathBuf::new()];
        while let Some(at) = pending.pop() {
            for entry in fs::read_dir(folder.join(&at)).ok()? {
                if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
                    return None;
                }
                let entry = entry.ok()?;
                let name = entry.file_name();
                // `DirEntry::metadata` does not follow a symlink.
                let meta = entry.metadata().ok()?;
                if meta.is_file() && name == FINDER_SETTINGS {
                    continue;
                }
                let name_text = name.to_string_lossy();
                if name_text.starts_with('.') || meta.dev() != device || is_dataless(&meta) {
                    return None;
                }
                let relative = at.join(&name);
                if meta.is_dir() {
                    if !enters_folder(&entry.path(), &name_text, home) {
                        return None;
                    }
                    pending.push(relative.clone());
                } else if !meta.is_file()
                    || name_text.to_lowercase().ends_with(".vbox")
                    || may_have_resource_fork(&entry.path())
                {
                    return None;
                }
                entries.push(ListedEntry {
                    relative,
                    fingerprint: PathFingerprint::of(&meta),
                    length: meta.is_file().then_some(meta.len()),
                });
            }
        }
        entries.sort_by(|a, b| a.relative.cmp(&b.relative));
        Some(Self { entries })
    }

    pub(crate) fn entries(&self) -> &[ListedEntry] {
        &self.entries
    }

    /// Files at any depth.
    pub fn file_count(&self) -> u64 {
        self.entries.iter().filter(|e| e.length.is_some()).count() as u64
    }

    /// The files' lengths together.
    pub fn bytes(&self) -> u64 {
        self.entries
            .iter()
            .filter_map(|e| e.length)
            .fold(0, u64::saturating_add)
    }

    /// A hash of every name, whether it is a folder, and each file's length:
    /// equal for two folders that may hold the same. Says nothing about what
    /// the files hold.
    pub(crate) fn shape(&self) -> [u8; 32] {
        let mut hasher = blake3::Hasher::new();
        for entry in &self.entries {
            feed_path(&mut hasher, &entry.relative);
            hasher.update(&[u8::from(entry.length.is_some())]);
            hasher.update(&entry.length.unwrap_or(0).to_le_bytes());
        }
        *hasher.finalize().as_bytes()
    }

    /// The fingerprint of the entry at `relative`.
    pub fn fingerprint_of(&self, relative: &Path) -> Option<&PathFingerprint> {
        self.entries
            .binary_search_by(|e| e.relative.as_path().cmp(relative))
            .ok()
            .map(|at| &self.entries[at].fingerprint)
    }

    /// What removing the listed files of `folder` frees, with the blocks
    /// they share with files outside it.
    pub(crate) fn measure(&self, folder: &Path) -> io::Result<(PrivateSize, SharedBlocks)> {
        let mut freed = FreedBytes::default();
        for entry in self.entries.iter().filter(|e| e.length.is_some()) {
            let path = folder.join(&entry.relative);
            freed.add_file(&path, &(&fs::symlink_metadata(&path)?).into());
        }
        let (bytes, upper_bound, shared) = freed.finish_shared();
        Ok((
            PrivateSize {
                bytes,
                exact: !upper_bound,
            },
            shared,
        ))
    }
}

/// Feeds a path so that no two lists of paths feed the same bytes.
pub(crate) fn feed_path(hasher: &mut blake3::Hasher, relative: &Path) {
    let bytes = relative.as_os_str().as_encoded_bytes();
    hasher.update(&(bytes.len() as u64).to_le_bytes());
    hasher.update(bytes);
}

/// True when the file has a resource fork, or when that cannot be told. An
/// old font or document keeps its content there, with no bytes in the file
/// itself, so its length and hash say nothing about it. A file macOS
/// compressed also uses one, which this call does not report.
#[cfg(target_os = "macos")]
fn may_have_resource_fork(path: &Path) -> bool {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    let Ok(path) = CString::new(path.as_os_str().as_bytes()) else {
        return true;
    };
    // SAFETY: both strings are NUL-terminated and outlive the call; a null
    // buffer of size 0 asks only for the attribute's length.
    let length = unsafe {
        libc::getxattr(
            path.as_ptr(),
            RESOURCE_FORK.as_ptr(),
            std::ptr::null_mut(),
            0,
            0,
            libc::XATTR_NOFOLLOW,
        )
    };
    match length {
        0 => false,
        1.. => true,
        _ => {
            let code = io::Error::last_os_error().raw_os_error();
            // A volume without attributes has no fork either.
            code != Some(libc::ENOATTR) && code != Some(libc::ENOTSUP)
        }
    }
}

#[cfg(not(target_os = "macos"))]
fn may_have_resource_fork(_: &Path) -> bool {
    false
}
