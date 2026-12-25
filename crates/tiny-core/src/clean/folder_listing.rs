//! Every entry of one folder at any depth, each with its fingerprint: what
//! Duplicates compares two folders by, and what a move lists again right
//! before it takes one. A folder that holds anything the Duplicates walk
//! passes over has no listing: a symlink, a hidden item, a package, build
//! output, a virtual machine, another volume, a file whose bytes are in
//! iCloud, or an item that cannot be read. So a listed folder holds nothing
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
                } else if !meta.is_file() || name_text.to_lowercase().ends_with(".vbox") {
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

    /// True when both hold the same names at the same places, each a folder
    /// in both or a file of the same length in both. Says nothing about what
    /// the files hold.
    pub(crate) fn same_shape(&self, other: &Self) -> bool {
        self.entries.len() == other.entries.len()
            && self
                .entries
                .iter()
                .zip(&other.entries)
                .all(|(a, b)| a.relative == b.relative && a.length == b.length)
    }

    /// What removing the listed files of `folder` frees, with the blocks
    /// they share with files outside it.
    pub(crate) fn measure(&self, folder: &Path) -> io::Result<(PrivateSize, SharedBlocks)> {
        let mut freed = FreedBytes::default();
        for entry in self.entries.iter().filter(|e| e.length.is_some()) {
            let path = folder.join(&entry.relative);
            freed.add_file(&path, &fs::symlink_metadata(&path)?);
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
