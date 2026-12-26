//! Storage queries exported to Swift: startup-disk capacity and a depth-limited
//! size tree. Results are observational; nothing here grants authority to move
//! or delete a path.

use std::path::Path;
use std::sync::Arc;

use tiny_core::clean::providers::trash::{older_in_trash, read_trash, TrashOlder, TrashReading};
use tiny_core::space_lens::{self, SpaceNode, SpaceReport};
use tiny_core::sys::{self, DiskCapacity};

use crate::session::ScanSlot;
use crate::{CancellationToken, FfiError, ProgressListener, TinySession};

#[cfg(test)]
mod tests;

/// Capacity of the volume holding the user's data.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDiskCapacity {
    pub name: String,
    pub mount_point: String,
    pub total_bytes: u64,
    pub available_bytes: u64,
}

/// One file or folder. `bytes` is the space taken on disk, not the length,
/// and covers everything readable below it, including entries omitted from
/// `children`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSpaceNode {
    pub name: String,
    pub path: String,
    pub bytes: u64,
    /// The same as `bytes`, which was the length before. Kept so an app
    /// pinned to either side of that change builds; goes once the pin moves.
    pub allocated_bytes: u64,
    pub age_seconds: u64,
    pub is_directory: bool,
    pub children: Vec<FfiSpaceNode>,
    /// Entries counted in `bytes` but not in `children`.
    pub omitted_count: u64,
    pub omitted_bytes: u64,
    /// Something at or below could not be read, so `bytes` is a lower bound.
    pub unreadable: bool,
    /// This folder or one below it was not walked (too deep), so `bytes` is a lower bound.
    /// Nothing failed; drill down by scanning the folder.
    pub depth_limited: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStorageReport {
    pub root: FfiSpaceNode,
    pub files_scanned: u64,
    /// First unreadable paths; `skipped_count` is the full total.
    pub skipped_paths: Vec<String>,
    pub skipped_count: u64,
    /// Folders not walked because they are too deep.
    pub depth_limited_count: u64,
    /// Mount points on other volumes that were not entered; their bytes are not counted.
    pub other_volume_count: u64,
    /// Some size is a lower bound.
    pub incomplete: bool,
}

impl From<DiskCapacity> for FfiDiskCapacity {
    fn from(disk: DiskCapacity) -> Self {
        Self {
            name: disk.name,
            mount_point: disk.mount_point,
            total_bytes: disk.total_bytes,
            available_bytes: disk.available_bytes,
        }
    }
}

impl From<SpaceNode> for FfiSpaceNode {
    fn from(node: SpaceNode) -> Self {
        Self {
            name: node.name,
            path: node.path,
            bytes: node.bytes,
            allocated_bytes: node.bytes,
            age_seconds: node.age_seconds,
            is_directory: node.is_directory,
            children: node.children.into_iter().map(Self::from).collect(),
            omitted_count: node.omitted_count,
            omitted_bytes: node.omitted_bytes,
            unreadable: node.unreadable,
            depth_limited: node.depth_limited,
        }
    }
}

impl From<SpaceReport> for FfiStorageReport {
    fn from(report: SpaceReport) -> Self {
        Self {
            root: report.root.into(),
            files_scanned: report.files_scanned,
            skipped_paths: report.skipped_paths,
            skipped_count: report.skipped_count,
            depth_limited_count: report.depth_limited_count,
            other_volume_count: report.other_volume_count,
            incomplete: report.incomplete,
        }
    }
}

/// Startup-disk capacity, or `None` when no trustworthy sample exists. A quick
/// read that bypasses the operation gate, like process queries.
#[uniffi::export]
pub fn disk_capacity() -> Option<FfiDiskCapacity> {
    sys::startup_capacity_live().map(Into::into)
}

/// What the user's Trash holds now, or why that is not known.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiTrashReading {
    /// `items` counts the top-level entries; 0 is an empty Trash.
    Holds {
        bytes: u64,
        items: u64,
        /// Emptying may free less than `bytes`.
        is_upper_bound: bool,
        /// Something inside could not be read, so `bytes` may miss some.
        incomplete: bool,
    },
    /// macOS refused the folder: the app has no Full Disk Access.
    NeedsAccess,
    Unreadable,
}

impl From<TrashReading> for FfiTrashReading {
    fn from(reading: TrashReading) -> Self {
        match reading {
            TrashReading::Holds {
                bytes,
                items,
                upper_bound,
                incomplete,
            } => Self::Holds {
                bytes,
                items,
                is_upper_bound: upper_bound,
                incomplete,
            },
            TrashReading::NeedsAccess => Self::NeedsAccess,
            TrashReading::Unreadable => Self::Unreadable,
        }
    }
}

/// Reads the home's Trash: read-only, it bypasses the operation gate and
/// grants no authority to empty it. Takes as long as walking the Trash does.
#[uniffi::export]
pub fn trash_reading() -> FfiTrashReading {
    match std::env::var_os("HOME") {
        Some(home) => read_trash(Path::new(&home)).into(),
        None => FfiTrashReading::Unreadable,
    }
}

/// What the home's Trash already held at a moment.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTrashOlder {
    /// Top-level items that arrived before it.
    pub items: u64,
    pub bytes: u64,
    /// An item has no date or something could not be read: there may be more.
    pub incomplete: bool,
}

impl From<TrashOlder> for FfiTrashOlder {
    fn from(older: TrashOlder) -> Self {
        Self {
            items: older.items,
            bytes: older.bytes,
            incomplete: older.incomplete,
        }
    }
}

/// What arrived in the home's Trash before `before` (Unix seconds); `None`
/// when the Trash cannot be read. Read-only: it bypasses the operation gate
/// and grants no authority to empty it. Takes as long as walking the Trash.
#[uniffi::export]
pub fn trash_older_than(before: i64) -> Option<FfiTrashOlder> {
    let home = std::env::var_os("HOME")?;
    older_in_trash(Path::new(&home), before).map(Into::into)
}

#[uniffi::export]
impl TinySession {
    /// Scans `root` (an absolute path without symlinked ancestors) into a
    /// depth-limited tree; drill down by scanning a child path. Holds the
    /// Storage scan slot of the operation gate, so it returns `Busy` while a
    /// write or another Storage scan runs; other features' scans do not
    /// refuse it. A cancelled scan returns `Cancelled` and no partial tree.
    pub fn storage_scan(
        &self,
        root: String,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiStorageReport, FfiError> {
        self.scan_storage(Path::new(&root), &token, progress.as_ref())
    }
}

impl TinySession {
    /// `storage_scan` with the listener as a plain reference (the test seam).
    pub(crate) fn scan_storage(
        &self,
        root: &Path,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiStorageReport, FfiError> {
        let _gate = self.begin_scan(ScanSlot::Storage)?;
        let report = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        let scanned = space_lens::scan(root, Some(token.flag()), Some(&report))?;
        // A flag set after the last checkpoint still discards the tree.
        token.check()?;
        if scanned.cancelled {
            return Err(FfiError::Cancelled);
        }
        Ok(scanned.into())
    }
}
