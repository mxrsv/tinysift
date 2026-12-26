//! Records Swift sees for Duplicates. Paths cross only outward: Swift names
//! group, member, preview and move IDs, never a path to act on.

use tiny_core::clean::duplicates::{Lock, MemberFigure};

use crate::clean::{FfiFailureCause, FfiItemOutcome, FfiSkipReason, FfiStopReason};
use crate::large_files::FfiUndoOutcome;

/// What a Duplicates scan looks for besides identical files.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesOptions {
    /// Folders with the same contents become one group (`kind` "folder") in
    /// place of the groups of their files.
    #[uniffi(default = false)]
    pub identical_folders: bool,
    /// Look in iCloud Drive too, at files already on this Mac; nothing is
    /// downloaded. Ignored by a scan of one folder.
    #[uniffi(default = false)]
    pub icloud_drive: bool,
    /// Other drives from `duplicates_drives`, or folders on them, to look at
    /// beside the home. A copy there is shown and can stay, but is locked.
    /// Ignored by a scan of one folder.
    #[uniffi(default = [])]
    pub drive_folders: Vec<String>,
}

/// A drive `drive_folders` may name.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesDrive {
    pub path: String,
    pub name: String,
    /// `None` when macOS does not say.
    pub used_bytes: Option<u64>,
    pub total_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesScan {
    pub scan_id: String,
    /// Largest figure first.
    pub groups: Vec<FfiDuplicateGroup>,
    /// Groups of identical files that free nothing (APFS clones, hard
    /// links): counted for the page's foot, never listed.
    pub shared_group_count: u64,
    /// Folders that exist but could not be listed.
    pub unreadable_folders: Vec<String>,
    /// Files that could not be read to the end: never in a group.
    pub unread_files: Vec<String>,
    pub files_checked: u64,
    pub bytes_read: u64,
}

/// Files with the same bytes, or folders with the same contents, one of them
/// the suggested keeper.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateGroup {
    /// Valid until the next scan.
    pub id: String,
    /// Each file's length, or the lengths of all files in each folder.
    pub bytes: u64,
    /// "photo", "video", "document", "archive" or "other"; "folder" only
    /// when the scan was asked for identical folders.
    pub kind: String,
    /// In path order.
    pub members: Vec<FfiDuplicateMember>,
    /// The suggested keeper (rule K1).
    pub keeper_id: String,
    /// Why it stays: "on_this_mac" (the others are on another drive), "not_in_downloads_or_backup",
    /// "original_name", "oldest_copy", "shortest_path", "first_by_path",
    /// "in_icloud_drive", "shares_space_outside" or, beside a folder group, "in_identical_folder".
    pub keep_reason: String,
    /// What moving every copy but the suggested keeper frees.
    pub frees_bytes: u64,
    pub frees_is_exact: bool,
    /// Files in each folder of a "folder" group, at any depth; 1 otherwise.
    #[uniffi(default = 1)]
    pub files_in_each: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateMember {
    /// Valid until the next scan.
    pub id: String,
    pub path: String,
    /// Other hard links of the same file the scan met; a move takes them too.
    pub other_links: Vec<String>,
    /// Seconds since 1970.
    pub created: Option<i64>,
    pub modified: Option<i64>,
    /// With the suggested keeper: what moving it alone frees.
    pub frees_bytes: u64,
    /// With the suggested keeper: why it cannot be picked.
    pub lock: Option<FfiDuplicateLock>,
    /// It is in iCloud Drive, or in a Desktop or Documents folder it syncs:
    /// moving it takes it off the user's other devices too. Set only by a
    /// scan with `icloud_drive`.
    #[uniffi(default = false)]
    pub in_icloud_drive: bool,
    /// The other drive it is on, by name.
    #[uniffi(default = None)]
    pub drive: Option<String>,
    /// On another drive, in a folder named like a backup.
    #[uniffi(default = false)]
    pub may_be_backup: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDuplicateLock {
    /// An APFS clone of the copy that stays: its blocks stay too.
    SharesBlocksWithKept,
    /// A hard link or a clone of it lies outside this group and keeps its
    /// blocks.
    SharesBlocksOutside,
    /// It lies in a folder of a "folder" group, and goes only with it.
    InFolderGroup,
    /// It is on another drive, where nothing is moved.
    OnAnotherDrive,
}

/// One group's pick: the copy that stays and the copies that go.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesSelection {
    pub group_id: String,
    pub keeper_id: String,
    pub member_ids: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesEvaluation {
    /// What moving every picked copy frees once the Trash is emptied.
    pub frees_bytes: u64,
    pub frees_is_exact: bool,
    pub groups: Vec<FfiDuplicateGroupEvaluation>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateGroupEvaluation {
    pub group_id: String,
    pub frees_bytes: u64,
    pub frees_is_exact: bool,
    /// Every member still listed, with the selection's keeper.
    pub members: Vec<FfiDuplicateMemberFigure>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateMemberFigure {
    pub member_id: String,
    pub frees_bytes: u64,
    pub lock: Option<FfiDuplicateLock>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesPreview {
    pub preview_id: String,
    /// One per copy that moves, in selection order.
    pub items: Vec<FfiDuplicatePreviewItem>,
    /// What stays, one per group with a copy moving.
    pub keepers: Vec<FfiDuplicateKeeper>,
    /// Copies a saved "always keep" rule holds: left out.
    pub held_ids: Vec<String>,
    pub frees_bytes: u64,
    pub frees_is_exact: bool,
    pub expires_in_seconds: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatePreviewItem {
    pub group_id: String,
    pub member_id: String,
    pub path: String,
    pub other_links: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateKeeper {
    pub group_id: String,
    pub member_id: String,
    pub path: String,
    /// The scan's suggestion, not the user's pick.
    pub suggested: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiDuplicateMoveResult {
    pub group_id: String,
    pub member_id: String,
    /// One link of the copy; a copy with several links has one result each.
    pub path: String,
    pub outcome: FfiItemOutcome,
    /// Set for a skip and a failure; `None` when it moved, was not attempted,
    /// or a saved rule of the user kept it.
    pub cause: Option<FfiFailureCause>,
    pub raw_error: Option<String>,
    pub bytes_moved: u64,
    pub bytes_moved_is_upper_bound: bool,
    pub trashed_path: Option<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiDuplicatesMoveReport {
    /// What Undo takes; `None` when nothing can be put back.
    pub move_id: Option<String>,
    pub results: Vec<FfiDuplicateMoveResult>,
    /// Freed once the Trash is emptied, not now.
    pub bytes_moved_to_trash: u64,
    pub bytes_moved_is_upper_bound: bool,
    pub moved_count: u64,
    pub failed_count: u64,
    pub skipped_count: u64,
    pub not_attempted_count: u64,
    pub stopped: Option<FfiStopReason>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateUndoResult {
    pub group_id: String,
    pub member_id: String,
    pub path: String,
    pub outcome: FfiUndoOutcome,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesUndoReport {
    pub results: Vec<FfiDuplicateUndoResult>,
    pub restored_count: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesSharePreview {
    /// Runs only `duplicates_share`, never a move.
    pub preview_id: String,
    /// One per copy that will use its keeper's space, in selection order.
    pub items: Vec<FfiDuplicatePreviewItem>,
    /// The file each group's copies share with.
    pub keepers: Vec<FfiDuplicateKeeper>,
    /// Copies a saved "always keep" rule holds: left out.
    pub held_ids: Vec<String>,
    /// Copies with another hard link, which would keep the old blocks: left
    /// out.
    pub hard_linked_ids: Vec<String>,
    pub shares_bytes: u64,
    pub shares_is_exact: bool,
    pub expires_in_seconds: u64,
}

/// Why Share Space left a copy as it was.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiShareSkip {
    /// One of the checks a move makes too.
    Check {
        reason: FfiSkipReason,
        detail: Option<String>,
    },
    /// Compared again, its bytes are not the keeper's.
    Differs,
    HardLinked,
    /// Locked in Finder, by an access rule or by a system flag.
    Locked,
    NotOwned,
    /// iCloud Drive, or a cloud service that macOS runs as a File Provider,
    /// syncs it.
    Cloud,
    /// Compressed by the file system or with a resource fork.
    SpecialStorage,
    /// The volume cannot clone or swap files.
    NotSupported,
    /// Its dates, tags, permissions or saved versions could not be kept.
    MetadataNotKept {
        detail: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiShareOutcome {
    Shared,
    /// `keeper`: the reason is about the file to share with, not the copy.
    Skipped {
        reason: FfiShareSkip,
        keeper: bool,
    },
    Failed {
        detail: String,
        left: Option<FfiShareLeft>,
    },
    NotAttempted,
}

/// A second file the run could not take away, beside the copy.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareLeft {
    pub path: String,
    /// False when it may hold the only copy of an edit made around the
    /// replacement: never tell the user to delete it then.
    pub safe_to_delete: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicateShareResult {
    pub group_id: String,
    pub member_id: String,
    pub path: String,
    pub outcome: FfiShareOutcome,
    /// The path holds the clone now, so the copy is no longer listed. Also
    /// true for a failure that left the clone there.
    pub replaced: bool,
    pub bytes_shared: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDuplicatesShareReport {
    /// One entry per preview item, in preview order.
    pub results: Vec<FfiDuplicateShareResult>,
    /// The space the replaced copies no longer need of their own.
    pub bytes_shared: u64,
    /// How much of it the volume's free space rose by, measured. Less while a
    /// Time Machine snapshot still holds the old blocks; `None` when the
    /// volume did not answer.
    pub bytes_freed_now: Option<u64>,
    pub shared_count: u64,
    pub failed_count: u64,
    pub skipped_count: u64,
    pub not_attempted_count: u64,
    pub stopped: Option<FfiStopReason>,
}

/// A Share Space run that stopped short (a crash, a power cut) or could not
/// take a file away.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiInterruptedShare {
    pub path: String,
    /// The second file, beside it under a hidden temporary name.
    pub left_path: String,
    /// As `FfiShareLeft.safe_to_delete`.
    pub safe_to_delete: bool,
}

impl From<Lock> for FfiDuplicateLock {
    fn from(lock: Lock) -> Self {
        match lock {
            Lock::SharesBlocksWithKept => Self::SharesBlocksWithKept,
            Lock::SharesBlocksOutside => Self::SharesBlocksOutside,
            Lock::InFolderGroup => Self::InFolderGroup,
            Lock::OnAnotherDrive => Self::OnAnotherDrive,
        }
    }
}

pub(super) fn member_figure(member_id: &str, figure: &MemberFigure) -> FfiDuplicateMemberFigure {
    FfiDuplicateMemberFigure {
        member_id: member_id.to_string(),
        frees_bytes: figure.frees,
        lock: figure.lock.map(Into::into),
    }
}
