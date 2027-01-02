//! What Smart Clean's runs left in the Trash, kept across launches:
//! `~/Library/Application Support/Tiny/put-back.json`, owner-only, for
//! [`KEPT_FOR`] or until nothing of a run is in the Trash any more.
//!
//! A record says enough to tell the item from any other, never what it held.
//! The device number is not in it, since a restart may change it: the volume
//! is named by its UUID, and an item whose volume or creation date is another
//! one now is left out; the inode is checked with the rest of the fingerprint
//! ([`super::in_trash`]). A path that is not this account's (an original
//! no clean takes, a place that is no Trash of its own) is left out too: the
//! file is not proof that TinySift wrote it. A file that cannot be read or understood is
//! an error and takes no writes: no list is offered from it, and nothing is
//! ever put back on a guess.
//!
//! Every TinySift of the account shares the file, so each change reads it
//! again under its lock.

use std::collections::BTreeSet;
use std::ffi::OsStr;
use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::time::{Duration, SystemTime};

use serde::{Deserialize, Serialize};

use super::{is_missing, MovedPart, TrashedItem, UndoItem};
use crate::clean::fs_safe::{StoredFingerprint, StoredTime};
use crate::clean::providers::crash_reports::SYS_DIAG;
use crate::disk_breakdown::volumes::volume_uuid;
use crate::worktrees::json_file::{JsonFile, HOME_RELATIVE};

const FILE_NAME: &str = "put-back.json";
const VERSION: u32 = 1;
pub const KEPT_FOR: Duration = Duration::from_secs(30 * 24 * 60 * 60);
/// Far more than a month of daily cleans; the oldest go first.
const MAX_RUNS: usize = 200;
/// Items and what they carried. Long paths can still pass what `JsonFile`
/// reads back, so the size in bytes is checked too.
const MAX_ITEMS: usize = 10_000;

/// One item a run moved to the Trash.
#[derive(Debug, Clone)]
pub struct KeptItem {
    /// Unique within its run.
    pub id: String,
    pub category_id: String,
    /// Discovery-time size.
    pub size: u64,
    pub trashed: TrashedItem,
    pub put_back: bool,
}

/// What one run moved to the Trash.
#[derive(Debug, Clone)]
pub struct KeptRun {
    /// Unique among all runs on this Mac.
    pub id: String,
    pub at: SystemTime,
    pub items: Vec<KeptItem>,
}

#[derive(Debug, Serialize, Deserialize)]
struct Document {
    version: u32,
    /// Oldest first.
    runs: Vec<Run>,
}

#[derive(Debug, Serialize, Deserialize)]
struct Run {
    id: String,
    at: SystemTime,
    items: Vec<Item>,
}

#[derive(Debug, Serialize, Deserialize)]
struct Item {
    id: String,
    category_id: String,
    size: u64,
    original: PathBuf,
    trashed: PathBuf,
    volume: String,
    file: StoredFingerprint,
    created: Option<StoredTime>,
    added: Option<i64>,
    apps: Vec<String>,
    /// What it carried; the item itself is `category_id` at `original`.
    carried: Vec<MovedPart>,
}

#[derive(Debug, Clone)]
pub struct PutBackStore {
    file: JsonFile,
    home: PathBuf,
}

impl PutBackStore {
    /// The file at `path`, for what was moved out of `home`.
    pub fn at(path: PathBuf, home: &Path) -> Self {
        Self {
            file: JsonFile { path },
            home: home.into(),
        }
    }

    pub fn for_home(home: &Path) -> Self {
        Self::at(home.join(HOME_RELATIVE).join(FILE_NAME), home)
    }

    /// The runs of the last [`KEPT_FOR`], oldest first, each with the items
    /// that can be told from any other now. An item whose Trash holds nothing
    /// at its place is still in it; the caller looks ([`super::in_trash`]).
    pub fn runs(&self, now: SystemTime) -> io::Result<Vec<KeptRun>> {
        let runs = self.read()?.into_iter().filter(|run| is_recent(run, now));
        Ok(runs
            .map(|run| KeptRun {
                id: run.id,
                at: run.at,
                items: run
                    .items
                    .into_iter()
                    .filter(|item| self.is_ours(&item.original, &item.trashed))
                    .filter_map(kept)
                    .collect(),
            })
            .filter(|run| !run.items.is_empty())
            .collect())
    }

    /// Adds a run. An item whose volume has no UUID, whose path is not text,
    /// or that was outside the home, is left out: it could not be found again
    /// for sure.
    pub fn add(&self, run: &KeptRun, now: SystemTime) -> io::Result<()> {
        let items: Vec<Item> = run
            .items
            .iter()
            .filter(|item| {
                let moved = &item.trashed.moved;
                self.is_ours(&moved.original, &moved.trashed)
            })
            .filter_map(stored)
            .collect();
        if items.is_empty() {
            return Ok(());
        }
        self.change(now, |runs| {
            // What an older run left at one of these places is not there now.
            let taken: BTreeSet<&Path> = items.iter().map(|item| item.trashed.as_path()).collect();
            for old in runs.iter_mut() {
                old.items
                    .retain(|item| !taken.contains(item.trashed.as_path()));
            }
            runs.push(Run {
                id: run.id.clone(),
                at: run.at,
                items,
            })
        })
    }

    /// These items are back in their places: nothing is left to keep of them.
    pub fn forget(&self, run_id: &str, item_ids: &[String], now: SystemTime) -> io::Result<()> {
        if !self.file.path.exists() {
            return Ok(());
        }
        self.change(now, |runs| {
            for run in runs.iter_mut().filter(|run| run.id == run_id) {
                run.items.retain(|item| !item_ids.contains(&item.id));
            }
        })
    }

    /// Drops what has expired or left the Trash.
    pub fn prune(&self, now: SystemTime) -> io::Result<()> {
        self.forget("", &[], now)
    }

    /// Empties the list, a damaged one too: the feature was turned off, and
    /// the file names what the person had.
    pub fn clear(&self) -> io::Result<()> {
        if !self.file.path.exists() {
            return Ok(());
        }
        let _lock = self.file.lock()?;
        self.file.write(&Document {
            version: VERSION,
            runs: Vec::new(),
        })
    }

    /// Whether these are places a clean of this home moves between: an
    /// original inside it (or a crash report of the whole Mac), and an item right in one of the account's own
    /// Trash folders.
    fn is_ours(&self, original: &Path, trashed: &Path) -> bool {
        let plain = |path: &Path| {
            path.is_absolute() && !path.components().any(|part| part == Component::ParentDir)
        };
        let Some(trash) = trashed.parent() else {
            return false;
        };
        let real = fs::canonicalize(&self.home).ok();
        let homes = || [Some(&self.home), real.as_ref()].into_iter().flatten();
        // SAFETY: `getuid` takes nothing and cannot fail.
        let user = unsafe { libc::getuid() }.to_string();
        let on_volume = trash
            .file_name()
            .is_some_and(|name| name == OsStr::new(&user))
            && trash
                .parent()
                .and_then(Path::file_name)
                .is_some_and(|name| name == ".Trashes");
        // iCloud Drive has a Trash of its own.
        let in_cloud = |home: &Path| {
            trash.starts_with(home.join("Library/Mobile Documents"))
                && trash.file_name().is_some_and(|name| name == ".Trash")
        };
        plain(original)
            && plain(trashed)
            && (homes().any(|home| original.starts_with(home) && original != home)
                || original.starts_with(SYS_DIAG))
            && (on_volume || homes().any(|home| trash == home.join(".Trash") || in_cloud(home)))
    }

    fn read(&self) -> io::Result<Vec<Run>> {
        match self.file.read::<Document>()? {
            None => Ok(Vec::new()),
            Some(document) if document.version == VERSION => Ok(document.runs),
            Some(_) => Err(io::Error::other("the list has another version")),
        }
    }

    fn change(&self, now: SystemTime, edit: impl FnOnce(&mut Vec<Run>)) -> io::Result<()> {
        let _lock = self.file.lock()?;
        let mut runs = self.read()?;
        edit(&mut runs);
        // Only a certain "nothing there" ends an item: a Trash that cannot be
        // read, or a volume that is not mounted, says nothing about it.
        for run in &mut runs {
            run.items.retain(|item| !is_gone(item));
        }
        runs.retain(|run| !run.items.is_empty() && is_recent(run, now));
        runs.drain(..runs.len().saturating_sub(MAX_RUNS));
        let size = |run: &Run| -> usize { run.items.iter().map(|i| 1 + i.carried.len()).sum() };
        while runs.len() > 1 && runs.iter().map(size).sum::<usize>() > MAX_ITEMS {
            runs.remove(0);
        }
        let mut document = Document {
            version: VERSION,
            runs,
        };
        // A single run past the limit is refused by the write, which leaves
        // the file as it was.
        while document.runs.len() > 1 && !JsonFile::fits(&document)? {
            document.runs.remove(0);
        }
        self.file.write(&document)
    }
}

/// A clock set back makes a run look new, never old.
fn is_recent(run: &Run, now: SystemTime) -> bool {
    now.duration_since(run.at)
        .map_or(true, |age| age <= KEPT_FOR)
}

/// The Trash folder is there, on the item's own volume, and the item is not.
fn is_gone(item: &Item) -> bool {
    let missing = |path: &Path| fs::symlink_metadata(path).is_err_and(|error| is_missing(&error));
    let Some(trash) = item.trashed.parent() else {
        return false;
    };
    missing(&item.trashed)
        && !missing(trash)
        && volume_uuid(trash).is_some_and(|volume| volume == item.volume)
}

fn stored(item: &KeptItem) -> Option<Item> {
    let moved = &item.trashed.moved;
    moved.original.to_str()?;
    moved.trashed.to_str()?;
    for part in &item.trashed.parts {
        part.path.to_str()?;
    }
    Some(Item {
        id: item.id.clone(),
        category_id: item.category_id.clone(),
        size: item.size,
        original: moved.original.clone(),
        trashed: moved.trashed.clone(),
        volume: volume_uuid(moved.trashed.parent()?)?,
        file: moved.fingerprint.stored(),
        created: created(&moved.trashed),
        added: item.trashed.added,
        apps: item.trashed.apps.clone(),
        carried: item.trashed.parts.iter().skip(1).cloned().collect(),
    })
}

/// The item as this session can check it; `None` when the volume at its place
/// is another one, or the inode belongs to something made since.
fn kept(item: Item) -> Option<KeptItem> {
    let trash = item.trashed.parent()?;
    if volume_uuid(trash)? != item.volume {
        return None;
    }
    let device = fs::metadata(trash).ok()?.dev();
    let now = created(&item.trashed);
    if item.created.is_some() && now.is_some() && now != item.created {
        return None;
    }
    let own = MovedPart {
        category_id: item.category_id.clone(),
        path: item.original.clone(),
    };
    Some(KeptItem {
        id: item.id,
        category_id: item.category_id,
        size: item.size,
        trashed: TrashedItem {
            moved: UndoItem {
                original: item.original,
                trashed: item.trashed,
                fingerprint: item.file.on_device(device),
            },
            apps: item.apps,
            parts: std::iter::once(own).chain(item.carried).collect(),
            added: item.added,
        },
        put_back: false,
    })
}

fn created(path: &Path) -> Option<StoredTime> {
    let made = fs::symlink_metadata(path).ok()?.created().ok()?;
    Some(StoredTime::of(made))
}

#[cfg(test)]
mod tests;
