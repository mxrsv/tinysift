//! Duplicates for the native app: a read-only scan, figures for any pick, a
//! trusted preview, a checked move to the Trash and an Undo, or Share Space
//! ([`share`]) in place of the move. The session
//! keeps what the scan found; Swift names group and member IDs, then a
//! preview ID, never a path to act on. Only Share Space deletes anything for good: the old
//! inode of a copy whose clone, equal byte for byte, took its place.
//!
//! The consent contract is Large Files': a preview is built from the current
//! scan's IDs only, expires, is spent before the first move, is refused when
//! a rescan replaced the list or the saved "always keep" rules changed, and
//! the operation gate refuses a second Duplicates scan or any write
//! meanwhile. Every copy moves only while its group's keeper is still the
//! file the scan saw, with its bytes on this Mac (`must_remain`). Locking:
//! session gate, then the saved-rules lease, then a short state lock that
//! never spans a Trash call or callback.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Arc, MutexGuard, PoisonError};
use std::time::{Duration, Instant, SystemTime};

use tiny_core::clean::duplicates::drives::{
    apart, drive_folder, drives, may_be_backup, Drive, DriveFolder,
};
use tiny_core::clean::duplicates::{
    icloud_drive, scan_duplicates, DuplicateGroup, DuplicatesWalk, Evaluation, FolderGroup, Lock,
    Member, MIN_FILE_BYTES, MIN_PHOTO_OR_DOCUMENT_BYTES,
};
use tiny_core::clean::finder_trash::Trash;
use tiny_core::clean::fs_safe::PathFingerprint;
use tiny_core::clean::large_files::move_run::{
    move_to_trash, FolderCopy, MoveContext, MoveOutcome, MoveReport, PlannedMove,
};
use tiny_core::clean::large_files::undo::{undo_moves, UndoItem, UndoOutcome};
use tiny_core::clean::native_trash::NativeTrash;
use tiny_core::clean::open_files::{OpenFiles, ProcessOpenFiles};
use tiny_core::clean::private_size::PrivateSize;
use tiny_core::clean::protection::{Matcher, PolicySnapshot};
use tiny_core::runner::RealRunner;
use tiny_core::scan::ignore::IgnoreRules;

use crate::clean::{protection_error, Scope, PREVIEW_TTL};
use crate::large_files::ffi_outcome;
use crate::session::{CancellationToken, ScanSlot};
use crate::{folder_in_home, unix_seconds, FfiError, ProgressListener, TinySession};

mod records;
mod share;
#[cfg(test)]
mod tests;

use records::member_figure;
pub use records::*;

const OUTSIDE_HOME: &str = "Duplicates looks only inside your home folder";

/// Session-held Duplicates state: the home's scan and, apart from it, the
/// scan of one folder (R1), each with its own preview and Undo. Every ID
/// comes from one counter, so an ID names its scan.
#[derive(Default)]
pub(crate) struct DuplicatesState {
    next_id: u64,
    home: DuplicatesSlot,
    folder: DuplicatesSlot,
    /// Test override for `PREVIEW_TTL`.
    ttl: Option<Duration>,
}

#[derive(Default)]
pub(crate) struct DuplicatesSlot {
    scan: Option<StoredScan>,
    preview: Option<StoredPreview>,
    /// What Undo takes: the latest move's links that are in the Trash.
    undo: Option<StoredMove>,
}

impl DuplicatesState {
    fn next_id(&mut self) -> u64 {
        self.next_id += 1;
        self.next_id
    }

    fn slot(&self, scope: Scope) -> &DuplicatesSlot {
        match scope {
            Scope::Home => &self.home,
            Scope::Folder => &self.folder,
        }
    }

    fn slot_mut(&mut self, scope: Scope) -> &mut DuplicatesSlot {
        match scope {
            Scope::Home => &mut self.home,
            Scope::Folder => &mut self.folder,
        }
    }

    /// The scope whose slot `held` finds in; the home's otherwise, so an
    /// unknown ID fails there.
    fn scope_where(&self, held: impl Fn(&DuplicatesSlot) -> bool) -> Scope {
        if held(&self.folder) {
            Scope::Folder
        } else {
            Scope::Home
        }
    }

    fn scope_of_group(&self, id: &str) -> Scope {
        self.scope_where(|slot| {
            slot.scan
                .as_ref()
                .is_some_and(|s| s.groups.contains_key(id))
        })
    }
}

struct StoredScan {
    id: u64,
    /// The folder the scan listed; a move must still find its file there.
    roots: Vec<PathBuf>,
    groups: HashMap<String, StoredGroup>,
}

struct StoredGroup {
    group: Found,
    /// Per member, in `group.members` order.
    member_ids: Vec<String>,
    /// Per member: some link of it went to the Trash and is not back.
    gone: Vec<bool>,
}

impl StoredGroup {
    fn index_of(&self, member_id: &str) -> Option<usize> {
        self.member_ids.iter().position(|id| id == member_id)
    }
}

/// What one listed group holds: identical files, or identical folders. Swift
/// picks from both the same way.
enum Found {
    Files(DuplicateGroup),
    Folders(FolderGroup),
}

impl Found {
    fn len(&self) -> usize {
        match self {
            Self::Files(group) => group.members.len(),
            Self::Folders(group) => group.members.len(),
        }
    }

    fn keeper(&self) -> usize {
        match self {
            Self::Files(group) => group.keeper,
            Self::Folders(group) => group.keeper,
        }
    }

    fn evaluate(&self, keeper: usize, picked: &[usize]) -> Evaluation {
        match self {
            Self::Files(group) => group.evaluate(keeper, picked),
            Self::Folders(group) => group.evaluate(keeper, picked),
        }
    }

    /// What moving every copy but the suggested keeper frees.
    fn suggested(&self) -> Evaluation {
        let keeper = self.keeper();
        let copies: Vec<usize> = (0..self.len()).filter(|&i| i != keeper).collect();
        self.evaluate(keeper, &copies)
    }

    fn path(&self, member: usize) -> &Path {
        match self {
            Self::Files(group) => &group.members[member].path,
            Self::Folders(group) => &group.members[member].path,
        }
    }

    /// The other hard links of a file; a folder has none.
    fn other_links(&self, member: usize) -> &[PathBuf] {
        match self {
            Self::Files(group) => &group.members[member].other_links,
            Self::Folders(_) => &[],
        }
    }

    /// Whether the file has a name elsewhere too, listed or not.
    fn is_hard_linked(&self, member: usize) -> bool {
        match self {
            Self::Files(group) => group.members[member].nlink > 1,
            Self::Folders(_) => false,
        }
    }

    /// Share Space clones one file, on the volume it is on.
    fn can_share_with(&self, keeper: usize) -> Result<(), FfiError> {
        let why = match self {
            Self::Folders(_) => "Share Space takes files, not whole folders",
            Self::Files(group) if group.members[keeper].on_another_drive => {
                "the file that stays is on another drive, so nothing here can share its space"
            }
            Self::Files(_) => return Ok(()),
        };
        Err(FfiError::InvalidInput { detail: why.into() })
    }

    /// Reads again how the members still here share their blocks, when one
    /// of them is, or holds, a file in `touched`.
    fn refresh_sharing(&mut self, gone: &[bool], touched: &HashSet<&PathBuf>) {
        let here = (0..self.len()).filter(|&i| !gone[i]);
        match self {
            Self::Files(group) => {
                let hit = |m: &Member| m.links().any(|link| touched.contains(link));
                if group.members.iter().any(hit) {
                    here.for_each(|i| group.refresh_sharing(i));
                }
            }
            Self::Folders(group) => {
                let hit = |folder: &Path| touched.iter().any(|path| path.starts_with(folder));
                if group.members.iter().any(|m| hit(&m.path)) {
                    here.for_each(|i| group.refresh_sharing(i));
                }
            }
        }
    }

    fn in_icloud_drive(&self, member: usize) -> bool {
        match self {
            Self::Files(group) => group.members[member].in_icloud_drive,
            Self::Folders(group) => group.members[member].in_icloud_drive,
        }
    }

    /// The moves that take `member` while `keeper` stays, one per link.
    /// `twin` is where a file keeper's bytes stay when its own folder goes.
    fn plan(
        &self,
        member: usize,
        keeper: usize,
        twin: Option<&(PathBuf, PathFingerprint)>,
    ) -> Vec<PlannedMove> {
        match self {
            Self::Files(group) => {
                let stays = &group.members[keeper];
                let stays = match twin {
                    Some(twin) => twin.clone(),
                    None => (stays.path.clone(), stays.fingerprint.clone()),
                };
                group.members[member]
                    .links()
                    .map(|link| PlannedMove {
                        path: link.clone(),
                        fingerprint: group.members[member].fingerprint.clone(),
                        must_remain: Some(stays.clone()),
                        must_stay_unpacked: None,
                        package: None,
                        folder: None,
                    })
                    .collect()
            }
            Self::Folders(group) => {
                let (goes, stays) = (&group.members[member], &group.members[keeper]);
                vec![PlannedMove {
                    path: goes.path.clone(),
                    fingerprint: goes.fingerprint.clone(),
                    must_remain: None,
                    must_stay_unpacked: None,
                    package: None,
                    folder: Some(FolderCopy {
                        listing: goes.listing.clone(),
                        keeper: stays.path.clone(),
                        keeper_listing: stays.listing.clone(),
                    }),
                }]
            }
        }
    }
}

struct StoredPreview {
    id: String,
    scan_id: u64,
    /// One per link that moves: files in selection order, then folders.
    items: Vec<PlannedLink>,
    expires_at: Instant,
    expires_at_wall: SystemTime,
    /// What the user was asked. A preview runs only as that.
    action: Action,
    /// Kept after use so a replay reports "already used", not "unknown".
    consumed: bool,
    policy: PolicySnapshot,
}

/// The two ways a picked copy frees its space.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Action {
    MoveToTrash,
    /// Every file stays; each copy becomes an APFS clone of its keeper.
    ShareSpace,
}

/// A preview as built, before it becomes the action's own record.
struct Previewed {
    id: String,
    items: Vec<FfiDuplicatePreviewItem>,
    keepers: Vec<FfiDuplicateKeeper>,
    held: Vec<String>,
    /// Copies with another hard link, which Share Space leaves out.
    hard_linked: Vec<String>,
    frees: PrivateSize,
    expires_in_seconds: u64,
}

#[derive(Clone)]
struct PlannedLink {
    group_id: String,
    member_id: String,
    member: usize,
    plan: PlannedMove,
}

struct StoredMove {
    id: String,
    scan_id: u64,
    items: Vec<MovedLink>,
}

struct MovedLink {
    group_id: String,
    member_id: String,
    member: usize,
    original: PathBuf,
    trashed: PathBuf,
    fingerprint: PathFingerprint,
}

#[uniffi::export]
impl TinySession {
    /// Scans the home for files with identical bytes, 1 MB and up
    /// (100 KB for photos and documents), with
    /// Large Files' walk rules and `.tinyignore`. Read-only: listing, then
    /// comparing (partial hashes), then reading (full hashes); progress
    /// reports `list`, `compare` and `read`. Holds the Duplicates scan slot:
    /// `Busy` while a write or another Duplicates scan runs. Replaces the
    /// previous home scan, its preview and its Undo; a cancelled scan
    /// changes nothing.
    pub fn duplicates_scan(
        &self,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDuplicatesScan, FfiError> {
        let home = self.clean_home()?;
        self.scan_duplicates_in(
            &home,
            None,
            MIN_FILE_BYTES,
            &Asked::default(),
            &token,
            progress.as_ref(),
        )
    }

    /// The other drives a scan may look at, in name order: never a Time
    /// Machine drive, a disk image, a network share, a read-only drive or
    /// one with macOS on it, nor the home's own. Asks `diskutil` once per drive.
    pub fn duplicates_drives(&self) -> Result<Vec<FfiDuplicatesDrive>, FfiError> {
        Ok(drives(&self.clean_home()?, &RealRunner)
            .into_iter()
            .map(|drive| FfiDuplicatesDrive {
                path: drive.mount.to_string_lossy().into_owned(),
                name: drive.name,
                used_bytes: drive.used,
                total_bytes: drive.total,
            })
            .collect())
    }

    /// `duplicates_scan`, or `duplicates_scan_in` when `root` is set, with
    /// what the user chose to look for.
    pub fn duplicates_scan_with(
        &self,
        root: Option<String>,
        options: FfiDuplicatesOptions,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDuplicatesScan, FfiError> {
        let home = self.clean_home()?;
        let root = root
            .map(|root| folder_in_home(&home, Path::new(&root), OUTSIDE_HOME))
            .transpose()?;
        let drives = match &options.drive_folders[..] {
            [] => Vec::new(),
            folders => on_drives(folders, &drives(&home, &RealRunner))?,
        };
        self.scan_duplicates_in(
            &home,
            root.as_deref(),
            MIN_FILE_BYTES,
            &Asked { options, drives },
            &token,
            progress.as_ref(),
        )
    }

    /// `duplicates_scan` of one folder of the home (Storage's "Find
    /// Duplicates Here"). `root` must be an existing folder inside the home;
    /// anything else is `InvalidInput`, and nothing is scanned. The list is
    /// kept apart from the home's: the home's list, preview and Undo stay.
    pub fn duplicates_scan_in(
        &self,
        root: String,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDuplicatesScan, FfiError> {
        let home = self.clean_home()?;
        let root = folder_in_home(&home, Path::new(&root), OUTSIDE_HOME)?;
        self.scan_duplicates_in(
            &home,
            Some(&root),
            MIN_FILE_BYTES,
            &Asked::default(),
            &token,
            progress.as_ref(),
        )
    }

    /// What moving the picked copies frees once the Trash is emptied, per
    /// group and in all, with each member's figure and lock for the chosen
    /// keeper. Reads nothing from disk. Unknown or stale IDs are
    /// `PreviewInvalid`; a keeper among the picked copies is `InvalidInput`.
    pub fn duplicates_evaluate(
        &self,
        selections: Vec<FfiDuplicatesSelection>,
    ) -> Result<FfiDuplicatesEvaluation, FfiError> {
        let state = self.duplicates_state();
        let Some(first) = selections.first() else {
            return Ok(FfiDuplicatesEvaluation {
                frees_bytes: 0,
                frees_is_exact: true,
                groups: Vec::new(),
            });
        };
        let scope = state.scope_of_group(&first.group_id);
        let scan = current_scan(&state, scope)?;
        let mut total = PrivateSize {
            bytes: 0,
            exact: true,
        };
        let mut groups = Vec::with_capacity(selections.len());
        for selection in &selections {
            let picked = resolve(scan, selection)?;
            let stored = &scan.groups[&selection.group_id];
            let evaluation = stored.group.evaluate(picked.keeper, &picked.copies);
            total.bytes = total.bytes.saturating_add(evaluation.frees.bytes);
            total.exact &= evaluation.frees.exact;
            groups.push(FfiDuplicateGroupEvaluation {
                group_id: selection.group_id.clone(),
                frees_bytes: evaluation.frees.bytes,
                frees_is_exact: evaluation.frees.exact,
                members: evaluation
                    .members
                    .iter()
                    .enumerate()
                    .filter(|(i, _)| !stored.gone[*i])
                    .map(|(i, figure)| member_figure(&stored.member_ids[i], figure))
                    .collect(),
            });
        }
        Ok(FfiDuplicatesEvaluation {
            frees_bytes: total.bytes,
            frees_is_exact: total.exact,
            groups,
        })
    }

    /// Builds a preview from the current scan: per group, the copy that
    /// stays and the copies that go. Unknown or stale IDs, a keeper among
    /// the copies, a copy that is locked with that keeper (it frees nothing)
    /// and an empty pick are refused; a copy a saved "always keep" rule
    /// holds is listed in `held_ids` and left out. Unreadable saved rules
    /// fail it (`ProtectionUnavailable`). Replaces any earlier preview.
    pub fn duplicates_preview(
        &self,
        selections: Vec<FfiDuplicatesSelection>,
    ) -> Result<FfiDuplicatesPreview, FfiError> {
        self.preview_duplicates(&selections, Action::MoveToTrash)
            .map(|p| FfiDuplicatesPreview {
                preview_id: p.id,
                items: p.items,
                keepers: p.keepers,
                held_ids: p.held,
                frees_bytes: p.frees.bytes,
                frees_is_exact: p.frees.exact,
                expires_in_seconds: p.expires_in_seconds,
            })
    }

    /// Moves the preview's copies to the Trash through `NSFileManager`, every
    /// link of each, after checking each again right before it moves: still
    /// the file the scan saw, its keeper still the file the scan saw with
    /// its bytes on this Mac (else `KeeperChanged`), on the home volume,
    /// inside the scanned folder, not held by a rule or a running process.
    /// The preview is spent before the first move; a cancellation or a
    /// change in the saved rules stops the run.
    pub fn duplicates_move(
        &self,
        preview_id: String,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDuplicatesMoveReport, FfiError> {
        self.move_duplicates_holding(
            &preview_id,
            &NativeTrash::default(),
            &ProcessOpenFiles::new(),
            &token,
            progress.as_ref(),
        )
    }

    /// Forgets the folder scan, its preview and its Undo; the home's stay.
    pub fn duplicates_discard_folder(&self) {
        self.duplicates_state().folder = DuplicatesSlot::default();
    }

    /// Puts the links of a move back where they were. Nothing is replaced:
    /// a link whose original path is taken, whose folder is gone or that is
    /// no longer in the Trash stays put and says why. A copy whose links are
    /// all back is listed in its group again.
    pub fn duplicates_undo(&self, move_id: String) -> Result<FfiDuplicatesUndoReport, FfiError> {
        let _gate = self.begin()?;
        let (scope, items, scan_id) = {
            let state = self.duplicates_state();
            let scope =
                state.scope_where(|slot| slot.undo.as_ref().is_some_and(|m| m.id == move_id));
            let moved = state
                .slot(scope)
                .undo
                .as_ref()
                .filter(|m| m.id == move_id)
                .ok_or_else(|| FfiError::PreviewInvalid {
                    detail: "nothing to undo for that move".into(),
                })?;
            let items: Vec<(String, String, usize, UndoItem)> = moved
                .items
                .iter()
                .map(|m| {
                    (
                        m.group_id.clone(),
                        m.member_id.clone(),
                        m.member,
                        UndoItem {
                            original: m.original.clone(),
                            trashed: m.trashed.clone(),
                            fingerprint: m.fingerprint.clone(),
                        },
                    )
                })
                .collect();
            (scope, items, moved.scan_id)
        };
        let undo_items: Vec<UndoItem> = items.iter().map(|(_, _, _, u)| u.clone()).collect();
        let outcomes = undo_moves(&undo_items);
        let mut state = self.duplicates_state();
        let slot = state.slot_mut(scope);
        let mut restored = 0u64;
        let mut results = Vec::with_capacity(items.len());
        for ((group_id, member_id, member, item), outcome) in items.into_iter().zip(outcomes) {
            if outcome == UndoOutcome::Restored {
                restored += 1;
                if let Some(moved) = slot.undo.as_mut() {
                    moved.items.retain(|m| m.original != item.original);
                }
                // Listed again once no link of it is left in the Trash.
                let still_out = slot
                    .undo
                    .as_ref()
                    .is_some_and(|m| m.items.iter().any(|l| l.member_id == member_id));
                if let Some(stored) = slot
                    .scan
                    .as_mut()
                    .filter(|s| s.id == scan_id)
                    .and_then(|s| s.groups.get_mut(&group_id))
                {
                    stored.gone[member] = still_out;
                }
            }
            results.push(FfiDuplicateUndoResult {
                group_id,
                member_id,
                path: item.original.to_string_lossy().into_owned(),
                outcome: outcome.into(),
            });
        }
        if slot.undo.as_ref().is_some_and(|m| m.items.is_empty()) {
            slot.undo = None;
        }
        Ok(FfiDuplicatesUndoReport {
            results,
            restored_count: restored,
        })
    }
}

/// The smallest file of any kind Duplicates lists; photos and documents are listed from
/// `MIN_PHOTO_OR_DOCUMENT_BYTES`.
#[uniffi::export]
pub fn duplicates_min_file_bytes() -> u64 {
    MIN_FILE_BYTES
}

/// What a scan was asked for, its drive folders checked.
#[derive(Default)]
pub(crate) struct Asked {
    options: FfiDuplicatesOptions,
    drives: Vec<DriveFolder>,
}

/// The picked folders on `drives`; one that is on none of them refuses all.
fn on_drives(folders: &[String], drives: &[Drive]) -> Result<Vec<DriveFolder>, FfiError> {
    folders
        .iter()
        .map(|folder| {
            drive_folder(drives, Path::new(folder)).ok_or_else(|| FfiError::InvalidInput {
                detail: "that folder is not on a drive Duplicates can look at".into(),
            })
        })
        .collect::<Result<Vec<_>, _>>()
        .map(apart)
}

/// A selection resolved against the stored scan.
struct Picked {
    keeper: usize,
    copies: Vec<usize>,
}

fn current_scan(state: &DuplicatesState, scope: Scope) -> Result<&StoredScan, FfiError> {
    state
        .slot(scope)
        .scan
        .as_ref()
        .ok_or_else(|| FfiError::PreviewInvalid {
            detail: "no current scan; scan again".into(),
        })
}

fn resolve(scan: &StoredScan, selection: &FfiDuplicatesSelection) -> Result<Picked, FfiError> {
    let invalid = |detail: &str| FfiError::PreviewInvalid {
        detail: detail.into(),
    };
    let stored = scan
        .groups
        .get(&selection.group_id)
        .ok_or_else(|| invalid("unknown group; scan again"))?;
    let index = |id: &str| {
        stored
            .index_of(id)
            .filter(|&i| !stored.gone[i])
            .ok_or_else(|| invalid("unknown file; scan again"))
    };
    let keeper = index(&selection.keeper_id)?;
    let mut seen = HashSet::new();
    let mut copies = Vec::with_capacity(selection.member_ids.len());
    for id in &selection.member_ids {
        let i = index(id)?;
        if i == keeper {
            return Err(FfiError::InvalidInput {
                detail: "the copy that stays cannot be moved".into(),
            });
        }
        if seen.insert(i) {
            copies.push(i);
        }
    }
    Ok(Picked { keeper, copies })
}

/// Per folder group in `selections`: the folder picked to stay and the ones
/// that go, those a saved rule holds left out.
fn folders_going<'a>(
    scan: &StoredScan,
    selections: &'a [FfiDuplicatesSelection],
    allows_move: impl Fn(&Path) -> bool,
) -> Result<HashMap<&'a str, Picked>, FfiError> {
    let mut going = HashMap::new();
    for selection in selections {
        let mut picked = resolve(scan, selection)?;
        let group = &scan.groups[&selection.group_id].group;
        if matches!(group, Found::Folders(_)) {
            picked.copies.retain(|&i| allows_move(group.path(i)));
            going.insert(selection.group_id.as_str(), picked);
        }
    }
    Ok(going)
}

/// Where the bytes of a file group's keeper stay when that file lies in a
/// folder that this pick moves, or that an earlier one moved: the same file in
/// the folder that stays. `None` when the keeper stays where it is.
fn standing_twin(
    scan: &StoredScan,
    going: &HashMap<&str, Picked>,
    group: &Found,
    keeper: usize,
) -> Option<(PathBuf, PathFingerprint)> {
    let Found::Files(files) = group else {
        return None;
    };
    let keeper = &files.members[keeper];
    if !keeper.in_folder_group {
        return None;
    }
    scan.groups.iter().find_map(|(id, stored)| {
        let Found::Folders(folders) = &stored.group else {
            return None;
        };
        let at = folders
            .members
            .iter()
            .position(|m| keeper.path.starts_with(&m.path))?;
        let picked = going.get(id.as_str());
        if !stored.gone[at] && !picked.is_some_and(|p| p.copies.contains(&at)) {
            return None;
        }
        let stays = match picked {
            Some(picked) => picked.keeper,
            None => stored.gone.iter().position(|gone| !gone)?,
        };
        folders.twin(at, stays, &keeper.path)
    })
}

impl TinySession {
    fn duplicates_state(&self) -> MutexGuard<'_, DuplicatesState> {
        self.duplicates
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    /// The scan of `home`, or of `within` when it is set; `min_bytes` is
    /// the floor (the test seam); photos and documents have their own when it
    /// is lower.
    pub(crate) fn scan_duplicates_in(
        &self,
        home: &Path,
        within: Option<&Path>,
        min_bytes: u64,
        asked: &Asked,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDuplicatesScan, FfiError> {
        let _gate = self.begin_scan(ScanSlot::Duplicates)?;
        token.check()?;
        let start = within.unwrap_or(home);
        let options = &asked.options;
        let drives = if within.is_none() {
            &asked.drives[..]
        } else {
            &[]
        };
        let icloud = (options.icloud_drive && within.is_none()).then(|| icloud_drive(home));
        let roots: Vec<PathBuf> = std::iter::once(start.to_path_buf())
            .chain(icloud.clone())
            .collect();
        // Not iCloud Drive's own: reading a file there may download it. The
        // home's rules hold there too.
        let ignore = IgnoreRules::load(&[start.to_path_buf()], Some(home));
        let on_progress = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        let found = scan_duplicates(
            &DuplicatesWalk {
                home,
                start,
                min_bytes,
                min_photo_or_document_bytes: MIN_PHOTO_OR_DOCUMENT_BYTES,
                ignore: &ignore,
                folders: options.identical_folders,
                icloud: icloud.as_deref(),
                drives,
            },
            Some(token.flag()),
            Some(&on_progress),
        );
        token.check()?;
        let found = found.ok_or(FfiError::Cancelled)?;
        let mut state = self.duplicates_state();
        let id = state.next_id();
        let mut groups = HashMap::new();
        let mut listed: Vec<(u64, Found)> = found
            .folder_groups
            .into_iter()
            .map(Found::Folders)
            .chain(found.groups.into_iter().map(Found::Files))
            .map(|group| (group.suggested().frees.bytes, group))
            .collect();
        // Stable: both lists are largest first already.
        listed.sort_by_key(|(frees, _)| std::cmp::Reverse(*frees));
        let mut records = Vec::with_capacity(listed.len());
        for (g, (_, group)) in listed.into_iter().enumerate() {
            let group_id = format!("d{id}-{g}");
            let member_ids: Vec<String> = (0..group.len())
                .map(|m| format!("{group_id}-{m}"))
                .collect();
            records.push(group_record(&group_id, &member_ids, &group, drives));
            groups.insert(
                group_id,
                StoredGroup {
                    gone: vec![false; group.len()],
                    group,
                    member_ids,
                },
            );
        }
        let scope = if within.is_some() {
            Scope::Folder
        } else {
            Scope::Home
        };
        let slot = state.slot_mut(scope);
        slot.scan = Some(StoredScan { id, roots, groups });
        slot.preview = None;
        // Undo lasts until the next scan (R9).
        slot.undo = None;
        let lossy = |paths: Vec<PathBuf>| {
            paths
                .iter()
                .map(|p| p.to_string_lossy().into_owned())
                .collect()
        };
        Ok(FfiDuplicatesScan {
            scan_id: format!("d{id}"),
            groups: records,
            shared_group_count: found.shared_groups,
            unreadable_folders: lossy(found.unreadable),
            unread_files: lossy(found.unread_files),
            files_checked: found.visited,
            bytes_read: found.bytes_read,
        })
    }

    fn preview_duplicates(
        &self,
        selections: &[FfiDuplicatesSelection],
        action: Action,
    ) -> Result<Previewed, FfiError> {
        if selections.iter().all(|s| s.member_ids.is_empty()) {
            return Err(FfiError::InvalidInput {
                detail: "nothing is picked".into(),
            });
        }
        // Rules are read without the state lock (lock order).
        let policy = self.load_policy()?;
        let matcher = Matcher::new();
        let mut state = self.duplicates_state();
        let scope = state.scope_of_group(&selections[0].group_id);
        let scan = current_scan(&state, scope)?;
        let folders_going = folders_going(scan, selections, |path| {
            policy.evaluate(&matcher, path).allows_move()
        })?;
        let mut seen_groups = HashSet::new();
        let mut items = Vec::new();
        let mut keepers = Vec::new();
        let mut held = Vec::new();
        let mut hard_linked = Vec::new();
        let mut plan = Vec::new();
        let mut frees = PrivateSize {
            bytes: 0,
            exact: true,
        };
        for selection in selections {
            if !seen_groups.insert(selection.group_id.as_str()) {
                return Err(FfiError::InvalidInput {
                    detail: "a group is picked twice".into(),
                });
            }
            let picked = resolve(scan, selection)?;
            let stored = &scan.groups[&selection.group_id];
            let group = &stored.group;
            if action == Action::ShareSpace {
                group.can_share_with(picked.keeper)?;
            }
            let figures = group.evaluate(picked.keeper, &picked.copies);
            let twin = standing_twin(scan, &folders_going, group, picked.keeper);
            let mut moving = Vec::new();
            for &i in &picked.copies {
                if let Some(lock) = figures.members[i].lock {
                    let why = match lock {
                        Lock::InFolderGroup => {
                            "that copy lies in an identical folder and goes only with it"
                        }
                        Lock::OnAnotherDrive => "that copy is on another drive and stays as it is",
                        Lock::SharesBlocksWithKept | Lock::SharesBlocksOutside => {
                            "that copy shares its blocks with what stays, so it frees nothing"
                        }
                    };
                    return Err(FfiError::InvalidInput { detail: why.into() });
                }
                let moves = group.plan(i, picked.keeper, twin.as_ref());
                if moves
                    .iter()
                    .any(|m| !policy.evaluate(&matcher, &m.path).allows_move())
                {
                    held.push(stored.member_ids[i].clone());
                    continue;
                }
                if action == Action::ShareSpace && group.is_hard_linked(i) {
                    hard_linked.push(stored.member_ids[i].clone());
                    continue;
                }
                moving.push(i);
                items.push(FfiDuplicatePreviewItem {
                    group_id: selection.group_id.clone(),
                    member_id: stored.member_ids[i].clone(),
                    path: group.path(i).to_string_lossy().into_owned(),
                    other_links: group
                        .other_links(i)
                        .iter()
                        .map(|p| p.to_string_lossy().into_owned())
                        .collect(),
                });
                plan.extend(moves.into_iter().map(|m| PlannedLink {
                    group_id: selection.group_id.clone(),
                    member_id: stored.member_ids[i].clone(),
                    member: i,
                    plan: m,
                }));
            }
            if moving.is_empty() {
                continue;
            }
            let moving_frees = group.evaluate(picked.keeper, &moving).frees;
            frees.bytes = frees.bytes.saturating_add(moving_frees.bytes);
            frees.exact &= moving_frees.exact;
            keepers.push(FfiDuplicateKeeper {
                group_id: selection.group_id.clone(),
                member_id: stored.member_ids[picked.keeper].clone(),
                path: twin
                    .as_ref()
                    .map_or(group.path(picked.keeper), |(path, _)| path)
                    .to_string_lossy()
                    .into_owned(),
                suggested: picked.keeper == group.keeper(),
            });
        }
        plan.sort_by_key(|link: &PlannedLink| link.plan.folder.is_some());
        let scan_id = scan.id;
        let ttl = state.ttl.unwrap_or(PREVIEW_TTL);
        let preview_id = format!("dp{}", state.next_id());
        state.slot_mut(scope).preview = Some(StoredPreview {
            id: preview_id.clone(),
            scan_id,
            items: plan,
            expires_at: Instant::now() + ttl,
            expires_at_wall: SystemTime::now() + ttl,
            action,
            consumed: false,
            policy,
        });
        Ok(Previewed {
            id: preview_id,
            items,
            keepers,
            held,
            hard_linked,
            frees,
            expires_in_seconds: ttl.as_secs(),
        })
    }

    /// `duplicates_move` with an injected Trash and open-files probe (the
    /// test seam). The saved rules stay locked until the report is built,
    /// and the lease is taken before the preview is spent.
    pub(crate) fn move_duplicates_holding(
        &self,
        preview_id: &str,
        trash: &dyn Trash,
        open_files: &dyn OpenFiles,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDuplicatesMoveReport, FfiError> {
        let home = self.clean_home()?;
        let _gate = self.begin()?;
        let store = self.protection_store(&home);
        let policy = store.lease().map_err(protection_error)?;
        self.remember_policy(policy.snapshot())
            .map_err(protection_error)?;
        let scope = self
            .duplicates_state()
            .scope_where(|slot| slot.preview.as_ref().is_some_and(|p| p.id == preview_id));
        let (items, scan_id, roots) = self.consume_duplicates_preview(
            scope,
            preview_id,
            Action::MoveToTrash,
            policy.snapshot(),
        )?;
        let plan: Vec<PlannedMove> = items.iter().map(|l| l.plan.clone()).collect();
        let on_progress = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        let ctx = MoveContext {
            home: &home,
            roots: &roots,
            trash,
            open_files,
            cancel: Some(token.flag()),
            progress: Some(&on_progress),
            policy: &policy,
        };
        let executed = move_to_trash(&plan, &ctx);
        Ok(self.record_duplicates_move(scope, scan_id, &items, executed))
    }

    /// Marks the preview consumed, under the lock, before any mutation.
    fn consume_duplicates_preview(
        &self,
        scope: Scope,
        preview_id: &str,
        action: Action,
        policy: &PolicySnapshot,
    ) -> Result<(Vec<PlannedLink>, u64, Vec<PathBuf>), FfiError> {
        let invalid = |detail: &str| FfiError::PreviewInvalid {
            detail: detail.into(),
        };
        let mut state = self.duplicates_state();
        let slot = state.slot_mut(scope);
        let scan = slot.scan.as_ref();
        let preview = slot
            .preview
            .as_mut()
            .filter(|p| p.id == preview_id)
            .ok_or_else(|| invalid("unknown or replaced preview"))?;
        // What the user agreed to is one action, never the other.
        if preview.action != action {
            return Err(invalid("that preview is for another action"));
        }
        if preview.consumed {
            return Err(invalid("preview already used"));
        }
        if Instant::now() >= preview.expires_at || SystemTime::now() >= preview.expires_at_wall {
            return Err(invalid("preview expired"));
        }
        let scan = scan
            .filter(|s| s.id == preview.scan_id)
            .ok_or_else(|| invalid("the list was replaced by a new scan; scan again"))?;
        if preview.policy != *policy {
            slot.preview = None;
            return Err(FfiError::ProtectionChanged);
        }
        preview.consumed = true;
        let items = std::mem::take(&mut preview.items);
        Ok((items, preview.scan_id, scan.roots.clone()))
    }

    /// The report, with what moved marked gone in its group and kept for
    /// Undo (replacing an earlier move's).
    fn record_duplicates_move(
        &self,
        scope: Scope,
        scan_id: u64,
        items: &[PlannedLink],
        executed: MoveReport,
    ) -> FfiDuplicatesMoveReport {
        let mut moved = Vec::new();
        let mut results = Vec::with_capacity(items.len());
        let (mut failed, mut skipped, mut not_attempted) = (0u64, 0u64, 0u64);
        for (link, result) in items.iter().zip(&executed.results) {
            let trashed_path = match &result.outcome {
                MoveOutcome::Moved { trashed_to } => trashed_to.clone(),
                _ => None,
            };
            if let (Some(trashed), Some(fingerprint)) = (&trashed_path, &result.fingerprint) {
                moved.push(MovedLink {
                    group_id: link.group_id.clone(),
                    member_id: link.member_id.clone(),
                    member: link.member,
                    original: link.plan.path.clone(),
                    trashed: trashed.clone(),
                    fingerprint: fingerprint.clone(),
                });
            }
            match &result.outcome {
                MoveOutcome::Failed { .. } => failed += 1,
                MoveOutcome::Skipped(_) => skipped += 1,
                MoveOutcome::NotAttempted => not_attempted += 1,
                MoveOutcome::Moved { .. } => {}
            }
            results.push(FfiDuplicateMoveResult {
                group_id: link.group_id.clone(),
                member_id: link.member_id.clone(),
                path: result.path.to_string_lossy().into_owned(),
                outcome: ffi_outcome(&result.outcome),
                cause: result.failure.as_ref().map(|f| f.cause.into()),
                raw_error: result.failure.as_ref().map(|f| f.raw_error.clone()),
                bytes_moved: result.bytes_moved,
                bytes_moved_is_upper_bound: result.bytes_moved_is_upper_bound,
                trashed_path: trashed_path.map(|p| p.to_string_lossy().into_owned()),
            });
        }
        let mut guard = self.duplicates_state();
        let move_id = (!moved.is_empty()).then(|| format!("dm{}", guard.next_id()));
        let slot = guard.slot_mut(scope);
        // A copy with any link in the Trash is no longer listed.
        if let Some(scan) = slot.scan.as_mut().filter(|s| s.id == scan_id) {
            for (link, result) in items.iter().zip(&executed.results) {
                if matches!(result.outcome, MoveOutcome::Moved { .. }) {
                    if let Some(stored) = scan.groups.get_mut(&link.group_id) {
                        stored.gone[link.member] = true;
                    }
                }
            }
        }
        if let Some(id) = &move_id {
            slot.undo = Some(StoredMove {
                id: id.clone(),
                scan_id,
                items: moved,
            });
        }
        FfiDuplicatesMoveReport {
            move_id,
            bytes_moved_to_trash: executed.bytes_moved(),
            bytes_moved_is_upper_bound: executed
                .results
                .iter()
                .any(|r| r.bytes_moved > 0 && r.bytes_moved_is_upper_bound),
            moved_count: executed.moved_count() as u64,
            failed_count: failed,
            skipped_count: skipped,
            not_attempted_count: not_attempted,
            stopped: executed.stopped.map(Into::into),
            results,
        }
    }
}

fn group_record(
    id: &str,
    member_ids: &[String],
    group: &Found,
    drives: &[DriveFolder],
) -> FfiDuplicateGroup {
    let evaluation = group.suggested();
    let member = |i: usize, created: Option<SystemTime>, modified: Option<SystemTime>| {
        let figure = &evaluation.members[i];
        let drive = (drives.iter())
            .find(|d| group.path(i).starts_with(&d.path))
            .map(|d| &d.drive);
        FfiDuplicateMember {
            id: member_ids[i].clone(),
            path: group.path(i).to_string_lossy().into_owned(),
            other_links: group
                .other_links(i)
                .iter()
                .map(|p| p.to_string_lossy().into_owned())
                .collect(),
            created: created.map(unix_seconds),
            modified: modified.map(unix_seconds),
            frees_bytes: figure.frees,
            lock: figure.lock.map(Into::into),
            in_icloud_drive: group.in_icloud_drive(i),
            drive: drive.map(|d| d.name.clone()),
            may_be_backup: drive.is_some_and(|d| may_be_backup(group.path(i), d)),
        }
    };
    let (bytes, kind, files, keep_reason) = match group {
        Found::Files(g) => (g.bytes, g.kind.id(), 1, g.keep_reason),
        Found::Folders(g) => (g.bytes, "folder", g.files, g.keep_reason),
    };
    FfiDuplicateGroup {
        id: id.to_string(),
        bytes,
        kind: kind.to_string(),
        files_in_each: files,
        members: match group {
            Found::Files(g) => (g.members.iter().enumerate())
                .map(|(i, m)| member(i, m.created, m.modified))
                .collect(),
            Found::Folders(g) => (g.members.iter().enumerate())
                .map(|(i, m)| member(i, m.created, m.modified))
                .collect(),
        },
        keeper_id: member_ids[group.keeper()].clone(),
        keep_reason: keep_reason.id().to_string(),
        frees_bytes: evaluation.frees.bytes,
        frees_is_exact: evaluation.frees.exact,
    }
}
