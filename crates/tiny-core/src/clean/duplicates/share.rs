//! Share Space: a picked copy keeps its place, its name and its metadata,
//! and becomes an APFS clone of its group's keeper, so both use the blocks
//! of one. No file of the user goes away; what is deleted is the copy's old
//! inode, after its clone was read back and found equal byte for byte.
//!
//! One copy, in order. Before the swap any failure deletes the clone and
//! leaves the copy as it was; the path is never without a file:
//!
//! 1. Large Files' per-item checks, then the refusals of [`ShareSkip`].
//! 2. Name the clone in the [`journal`], then clone the keeper, from its
//!    open descriptor, to that new name in the copy's own folder.
//! 3. Read the clone and the copy to the end and compare them. The clone is
//!    a snapshot, so a later write to the keeper changes nothing checked.
//! 4. Give the clone the copy's metadata and read it back.
//! 5. The copy must still be the inode, length and times of step 3, in the
//!    folder its path names, and no process may hold it.
//! 6. Record both files in the journal, look once more, then swap the names
//!    in one step.
//! 7. The old file, now under the temporary name, must still be what step 5
//!    saw, with the metadata the clone was given, held by nobody and in the
//!    same folder; otherwise the names are swapped back. Then it is deleted,
//!    pinned to its inode.
//!
//! A temporary file that cannot be taken away is named, with whether the
//! user can lose anything by deleting it.
//!
//! What this cannot see: a write through a memory map can leave the times
//! as they were, and a map with no descriptor is not listed as a holder.

mod journal;
mod system;

use std::collections::BTreeMap;
use std::ffi::{CStr, CString};
use std::fs::{File, Metadata};
use std::io::{self, Read};
use std::os::fd::{AsFd, AsRawFd, BorrowedFd, FromRawFd};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Duration;

use crate::clean::checked_execute::{policy_unchanged, SkipReason, StopReason};
use crate::clean::fs_safe::{open_parent, remove_file_at, FileIdentity, PathFingerprint};
use crate::clean::large_files::move_run::{check, MoveChecks, PlannedMove};
use crate::clean::no_download::NoDownloads;
use crate::clean::open_files::OpenFiles;
use crate::clean::protection_store::StoreLease;
use crate::progress::ProgressCallback;

use journal::{Entry, Mark};
pub use journal::{Interrupted, ShareJournal};
pub use system::{startup_free_bytes, SystemVolume};

const CHUNK_BYTES: usize = 1024 * 1024;
/// The start of a clone's name until it takes the copy's place.
const TEMPORARY_PREFIX: &str = ".tinysift-share-";
/// How long the end of a run waits for the volume to report the space: APFS
/// frees a deleted file's blocks a moment after the deletion.
const SETTLE_STEP: Duration = Duration::from_millis(250);
const SETTLE_STEPS: u32 = 12;

/// One copy to replace, as the scan recorded it.
#[derive(Debug, Clone)]
pub struct PlannedShare {
    pub path: PathBuf,
    pub fingerprint: PathFingerprint,
    /// The file whose blocks the copy will use.
    pub keeper: PathBuf,
    pub keeper_fingerprint: PathFingerprint,
}

/// Which side of a pair a file is on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    /// Replaced, so everything about it must survive.
    Copy,
    /// Only read.
    Keeper,
}

/// Everything about a file that must survive besides its contents.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Description {
    owner: (u32, u32),
    mode: u32,
    flags: u32,
    /// macOS keeps saved versions of the file. Apart from `flags`: a clone
    /// may take the mark from the file it is made of.
    has_versions: bool,
    modified: (i64, i64),
    created: (i64, i64),
    attributes: BTreeMap<CString, Vec<u8>>,
    access_list: Option<String>,
}

impl Description {
    /// The first piece of the copy's that `clone` does not have.
    fn lost_in(&self, clone: &Description) -> Option<&'static str> {
        [
            (self.owner == clone.owner, "the owner or group"),
            (self.mode == clone.mode, "the permissions"),
            (self.flags == clone.flags, "the file flags"),
            // No program can give them to another file.
            (!self.has_versions, "the saved versions"),
            (self.modified == clone.modified, "the modification date"),
            (self.created == clone.created, "the creation date"),
            (
                self.attributes == clone.attributes,
                "the extended attributes",
            ),
            (self.access_list == clone.access_list, "the access list"),
        ]
        .into_iter()
        .find_map(|(kept, what)| (!kept).then_some(what))
    }
}

/// What the run asks of the volume; a seam so tests can fail each step.
pub trait ShareVolume {
    /// Why this file cannot take part, from its flags and attributes.
    fn refuses(&self, role: Role, path: &Path, file: &File, meta: &Metadata) -> Option<ShareSkip>;
    /// Makes `name` in `dir` a clone of `keeper`. Fails when `name` exists.
    fn clone_file(&self, keeper: &File, dir: BorrowedFd<'_>, name: &CStr) -> io::Result<()>;
    /// Gives `to` every piece of `from`'s metadata and reads it back; an
    /// error names what could not be kept.
    fn copy_metadata(&self, from: &File, to: &File) -> io::Result<()>;
    /// What the file has now besides its contents.
    fn describe(&self, file: &File) -> io::Result<Description>;
    /// Exchanges the two names in one step.
    fn swap(&self, dir: BorrowedFd<'_>, a: &CStr, b: &CStr) -> io::Result<()>;
}

/// Everything a run needs besides the plan.
pub struct ShareContext<'a> {
    pub home: &'a Path,
    /// The folders the scan listed; a path must still lie inside one.
    pub roots: &'a [PathBuf],
    pub volume: &'a dyn ShareVolume,
    pub journal: &'a ShareJournal,
    pub open_files: &'a dyn OpenFiles,
    /// The volume's free bytes, read before and after the run.
    pub free_bytes: &'a dyn Fn() -> Option<u64>,
    pub cancel: Option<&'a AtomicBool>,
    pub progress: ProgressCallback<'a>,
    /// The saved rules, locked for the whole run.
    pub policy: &'a StoreLease<'a>,
}

/// Why a copy was left as it was.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ShareSkip {
    /// One of the checks every move makes.
    Check(SkipReason),
    /// Its bytes are not the keeper's.
    Differs,
    /// Another hard link of it would keep the old blocks.
    HardLinked,
    /// Locked in Finder, or held by a system flag.
    Locked,
    /// Another user's, or it runs with its owner's rights.
    NotOwned,
    /// iCloud Drive or another cloud service syncs it, and would upload the
    /// replaced file again.
    Cloud,
    /// Compressed by the file system or with a resource fork: its bytes are
    /// not only in the blocks a clone shares.
    SpecialStorage,
    /// The volume cannot clone or swap files.
    NotSupported,
    /// Its tags, dates, permissions, saved versions or other metadata could
    /// not be kept.
    MetadataNotKept(String),
    /// The file to share with is the one refused, for this reason.
    Keeper(Box<ShareSkip>),
}

/// A temporary file the run could not take away.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Left {
    pub path: PathBuf,
    /// It holds what was compared and nothing newer. False when it may hold
    /// the only copy of something written around the swap.
    pub safe_to_delete: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ShareOutcome {
    /// The path holds a clone of the keeper; the old inode is gone.
    Shared,
    Skipped(ShareSkip),
    /// A step failed. `left` is a file beside the copy that stayed.
    Failed {
        error: String,
        left: Option<Left>,
    },
    /// The run stopped before this copy, or while it was compared.
    NotAttempted,
}

#[derive(Debug, Clone)]
pub struct ShareResult {
    pub path: PathBuf,
    pub outcome: ShareOutcome,
    /// The path holds the clone now. Also true for a failure that left the
    /// clone there.
    pub replaced: bool,
    /// The old inode's private bytes, as it was deleted.
    pub bytes_shared: u64,
}

#[derive(Debug, Clone, Default)]
pub struct ShareReport {
    /// One entry per planned copy, in plan order.
    pub results: Vec<ShareResult>,
    pub stopped: Option<StopReason>,
    /// How much the volume's free space rose, never above `bytes_shared`.
    /// Less than it while a local snapshot holds the old blocks; `None` when
    /// the volume did not answer.
    pub bytes_freed_now: Option<u64>,
}

impl ShareReport {
    pub fn bytes_shared(&self) -> u64 {
        self.results
            .iter()
            .fold(0, |sum, r| sum.saturating_add(r.bytes_shared))
    }
}

/// Replaces each planned copy, in plan order. Stops on cancellation or a
/// change in the saved rules; every other refusal stays with its own copy.
pub fn share_space(plan: &[PlannedShare], ctx: &ShareContext<'_>) -> ShareReport {
    // A file iCloud took off this Mac since the scan would be downloaded to
    // be compared; its read fails instead.
    let _no_downloads = NoDownloads::on_this_thread();
    let total = plan.len() as u64;
    let before = (ctx.free_bytes)();
    let mut stopped = None;
    let mut results = Vec::with_capacity(plan.len());
    for (step, planned) in plan.iter().enumerate() {
        let mut result = ShareResult {
            path: planned.path.clone(),
            outcome: ShareOutcome::NotAttempted,
            replaced: false,
            bytes_shared: 0,
        };
        if stopped.is_none() {
            crate::progress::report(
                ctx.progress,
                "share",
                step as u64,
                Some(total),
                &planned.path.to_string_lossy(),
            );
            match share_one(planned, ctx, &mut result) {
                Ok(()) => result.outcome = ShareOutcome::Shared,
                Err(End::Stop(reason)) => stopped = Some(reason),
                Err(End::Skip(reason)) => result.outcome = ShareOutcome::Skipped(reason),
                Err(End::Fail { error, left }) => {
                    result.outcome = ShareOutcome::Failed { error, left }
                }
            }
        }
        results.push(result);
    }
    let mut report = ShareReport {
        results,
        stopped,
        bytes_freed_now: None,
    };
    report.bytes_freed_now = before.and_then(|b| settled(b, report.bytes_shared(), ctx.free_bytes));
    if report.stopped.is_none() {
        crate::progress::report(ctx.progress, "share", total, Some(total), "Done");
    }
    report
}

/// The rise in free space once it covers most of `shared`, or after a few
/// seconds of asking.
fn settled(before: u64, shared: u64, free_bytes: &dyn Fn() -> Option<u64>) -> Option<u64> {
    let mut rose = 0;
    for step in 0..=SETTLE_STEPS {
        rose = free_bytes()?.saturating_sub(before).min(shared);
        if rose >= shared / 10 * 9 || step == SETTLE_STEPS {
            break;
        }
        std::thread::sleep(SETTLE_STEP);
    }
    Some(rose)
}

/// How one copy ended when it was not replaced and cleaned up.
enum End {
    Stop(StopReason),
    Skip(ShareSkip),
    Fail { error: String, left: Option<Left> },
}

impl From<ShareSkip> for End {
    fn from(skip: ShareSkip) -> Self {
        End::Skip(skip)
    }
}

fn skip(reason: SkipReason) -> End {
    End::Skip(ShareSkip::Check(reason))
}

fn fail(step: &str, error: &io::Error) -> End {
    End::Fail {
        error: format!("{step}: {error}"),
        left: None,
    }
}

/// A file at one moment. `changed` is its ctime, which a rename also moves.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Seen {
    identity: FileIdentity,
    regular: bool,
    links: u64,
    length: u64,
    modified: (i64, i64),
    changed: (i64, i64),
}

impl Seen {
    fn of(meta: &Metadata) -> Self {
        Self {
            identity: FileIdentity {
                device: meta.dev(),
                inode: meta.ino(),
            },
            regular: meta.is_file(),
            links: meta.nlink(),
            length: meta.len(),
            modified: (meta.mtime(), meta.mtime_nsec()),
            changed: (meta.ctime(), meta.ctime_nsec()),
        }
    }

    /// The same file with the same contents, as far as its times say; the
    /// swap itself moves `changed`.
    fn same_contents(&self, other: &Seen) -> bool {
        Seen {
            changed: other.changed,
            ..*self
        } == *other
    }
}

/// The copy's folder, pinned, and the two names in it.
struct Place<'a> {
    dir: std::os::fd::OwnedFd,
    name: CString,
    temporary: CString,
    /// The copy's path as the scan listed it.
    path: &'a Path,
    /// `temporary` as a path, for messages.
    shown: PathBuf,
    ctx: &'a ShareContext<'a>,
}

impl Place<'_> {
    fn look(&self, name: &CStr) -> io::Result<Seen> {
        Ok(Seen::of(&open_at(self.dir.as_fd(), name)?.metadata()?))
    }

    /// Whether the copy's path still leads to the pinned folder. The holders
    /// are listed by path, so in a folder renamed since they say nothing.
    fn still_there(&self) -> bool {
        let folder = |dir: BorrowedFd<'_>| {
            let dir = File::from(dir.try_clone_to_owned()?);
            dir.metadata().map(|m| (m.dev(), m.ino()))
        };
        let now = open_parent(self.path).and_then(|(dir, _)| folder(dir.as_fd()));
        now.is_ok_and(|now| folder(self.dir.as_fd()).is_ok_and(|pinned| pinned == now))
    }

    fn left(&self, safe_to_delete: bool) -> Option<Left> {
        Some(Left {
            path: self.shown.clone(),
            safe_to_delete,
        })
    }

    fn describe(&self, name: &CStr) -> io::Result<Description> {
        self.ctx.volume.describe(&open_at(self.dir.as_fd(), name)?)
    }

    /// Deletes the clone this run made while it is still at the temporary
    /// name, unchanged and held by nobody. What stays otherwise. `given` is
    /// what a clone that was at the copy's path had before it got there: a
    /// tag set on it since is the user's.
    fn discard_clone(&self, clone: &Seen, given: Option<&Description>) -> Option<Left> {
        self.ctx.open_files.forget();
        let held = self.ctx.open_files.holder_inside(&self.shown).is_some();
        // Looked at after the holders: one may have written and closed.
        let ours = self
            .look(&self.temporary)
            .is_ok_and(|now| now.same_contents(clone))
            && given.is_none_or(|given| self.describe(&self.temporary).is_ok_and(|d| d == *given));
        if held || !ours {
            return self.left(false);
        }
        let removal = remove_file_at(
            self.dir.as_fd(),
            &self.temporary,
            clone.identity,
            &self.shown,
        );
        if removal.is_complete() {
            None
        } else {
            self.left(true)
        }
    }

    fn swap(&self) -> io::Result<()> {
        self.ctx
            .volume
            .swap(self.dir.as_fd(), &self.temporary, &self.name)
    }
}

fn share_one(
    planned: &PlannedShare,
    ctx: &ShareContext<'_>,
    result: &mut ShareResult,
) -> Result<(), End> {
    let path = planned.path.as_path();
    go_on(ctx)?;
    ctx.open_files.forget();
    check(
        &PlannedMove {
            path: planned.path.clone(),
            fingerprint: planned.fingerprint.clone(),
            must_remain: Some((planned.keeper.clone(), planned.keeper_fingerprint.clone())),
            must_stay_unpacked: None,
            folder: None,
            package: None,
        },
        &MoveChecks {
            home: ctx.home,
            roots: ctx.roots,
            open_files: ctx.open_files,
            cancel: ctx.cancel,
            policy: ctx.policy,
        },
    )
    .map_err(skip)?;

    let (dir, name) = open_parent(path).map_err(|e| fail("open the folder", &e))?;
    let temporary = temporary_name();
    let shown = path.with_file_name(temporary.to_string_lossy().into_owned());
    let place = Place {
        dir,
        name,
        temporary,
        path,
        shown,
        ctx,
    };

    let copy = open_at(place.dir.as_fd(), &place.name).map_err(|e| fail("open the copy", &e))?;
    let copy_meta = copy.metadata().map_err(|e| fail("read the copy", &e))?;
    if PathFingerprint::of(&copy_meta) != planned.fingerprint {
        return Err(skip(SkipReason::Changed));
    }
    let keeper = open_keeper(&planned.keeper).map_err(|_| skip(SkipReason::KeeperChanged))?;
    let keeper_meta = keeper.metadata().map_err(|e| fail("read the keeper", &e))?;
    if PathFingerprint::of(&keeper_meta) != planned.keeper_fingerprint {
        return Err(skip(SkipReason::KeeperChanged));
    }
    let copy_seen = Seen::of(&copy_meta);
    if copy_seen.links != 1 {
        return Err(ShareSkip::HardLinked.into());
    }
    // SAFETY: geteuid has no preconditions and cannot fail.
    if copy_meta.uid() != unsafe { libc::geteuid() } || copy_meta.mode() & 0o6000 != 0 {
        return Err(ShareSkip::NotOwned.into());
    }
    if let Some(reason) = ctx.volume.refuses(Role::Copy, path, &copy, &copy_meta) {
        return Err(reason.into());
    }
    let kept = planned.keeper.as_path();
    if let Some(reason) = ctx
        .volume
        .refuses(Role::Keeper, kept, &keeper, &keeper_meta)
    {
        return Err(ShareSkip::Keeper(Box::new(reason)).into());
    }

    let mut entry = ctx
        .journal
        .begin(path, &place.shown)
        .map_err(|e| fail("record the change", &e))?;
    let cloned = ctx
        .volume
        .clone_file(&keeper, place.dir.as_fd(), &place.temporary);
    drop(keeper);
    let done = match cloned {
        Err(e) => Err(unsupported(e, "clone the kept file")),
        Ok(()) => replace(&place, copy, &copy_meta, &mut entry, result),
    };
    // The entry stays while a file does, so the next launch can name it.
    match &done {
        Err(End::Fail {
            left: Some(left), ..
        }) => ctx.journal.settle(&mut entry, left.safe_to_delete),
        _ => ctx.journal.end(entry),
    }
    done
}

/// Steps 3 to 7 on a clone just made.
fn replace(
    place: &Place<'_>,
    copy: File,
    copy_meta: &Metadata,
    entry: &mut Entry,
    result: &mut ShareResult,
) -> Result<(), End> {
    let copy_seen = Seen::of(copy_meta);
    let made = match prepare_clone(place, copy, &copy_seen) {
        Ok(clone) => clone,
        Err(stopped) => {
            let (end, clone) = *stopped;
            // Nothing took the copy's place yet: the clone alone goes. No
            // one else knew of it, so it is safe to delete whatever stops us.
            let left = match clone.or_else(|| place.look(&place.temporary).ok()) {
                Some(clone) => place.discard_clone(&clone, None),
                None => place.left(true),
            };
            return Err(with_left(end, unseen(left)));
        }
    };
    let abandon = |end: End| with_left(end, unseen(place.discard_clone(&made.seen, None)));
    let journal = place.ctx.journal;
    if let Err(e) = journal.swapping(entry, Mark::of(copy_meta), made.mark) {
        return Err(abandon(fail("record the change", &e)));
    }
    // Writing the record took a moment; a tag or a mode set in it moves the
    // file's change time and nothing else.
    if !place.look(&place.name).is_ok_and(|now| now == copy_seen) {
        return Err(abandon(skip(SkipReason::Changed)));
    }
    finish(place, &copy_seen, &made, result)
}

/// A clone that stayed and never was at the copy's path: nothing of the
/// user's is in it, whatever kept it.
fn unseen(left: Option<Left>) -> Option<Left> {
    left.map(|left| Left {
        safe_to_delete: true,
        ..left
    })
}

/// A clone ready to take the copy's place, as it was before it did.
struct Made {
    seen: Seen,
    mark: Mark,
    given: Description,
}

/// Why a clone was given up, and the clone as last seen when it was.
type Abandoned = (End, Option<Seen>);

/// Steps 3 to 5 on a clone just made. On an error, the clone as last seen
/// when it was looked at.
fn prepare_clone(place: &Place<'_>, copy: File, copy_seen: &Seen) -> Result<Made, Box<Abandoned>> {
    let ctx = place.ctx;
    let early = |end| Box::new((end, None));
    let clone = open_clone(place).map_err(|e| early(fail("open the clone", &e)))?;
    let look = |file: &File| file.metadata().map(|m| Seen::of(&m));
    let made = look(&clone).map_err(|e| early(fail("read the clone", &e)))?;
    if !made.regular || made.identity == copy_seen.identity {
        return Err(early(fail(
            "read the clone",
            &io::Error::other("another file"),
        )));
    }
    match same_bytes(&copy, &clone, copy_seen.length, ctx.cancel) {
        Ok(Some(true)) => {}
        Ok(Some(false)) => return Err(early(ShareSkip::Differs.into())),
        Ok(None) => return Err(early(End::Stop(StopReason::Cancelled))),
        Err(e) => return Err(early(fail("compare the files", &e))),
    }
    ctx.volume
        .copy_metadata(&copy, &clone)
        .map_err(|e| early(ShareSkip::MetadataNotKept(e.to_string()).into()))?;
    // The clone must be on the disk before the copy's own blocks go.
    clone
        .sync_all()
        .map_err(|e| early(fail("save the clone", &e)))?;
    let clone_meta = clone
        .metadata()
        .map_err(|e| early(fail("read the clone", &e)))?;
    let clone_seen = Seen::of(&clone_meta);
    let late = |end| Box::new((end, Some(clone_seen)));
    let given = ctx
        .volume
        .describe(&clone)
        .map_err(|e| late(fail("read the clone", &e)))?;
    drop((clone, copy));

    // The slow part is over: nothing below may rest on what it was before.
    go_on(ctx).map_err(late)?;
    ctx.open_files.forget();
    if let Some(holder) = ctx.open_files.holder_inside(place.path) {
        return Err(late(skip(SkipReason::InUse { holder })));
    }
    if !place.still_there() || !place.look(&place.name).is_ok_and(|now| now == *copy_seen) {
        return Err(late(skip(SkipReason::Changed)));
    }
    Ok(Made {
        seen: clone_seen,
        mark: Mark::of(&clone_meta),
        given,
    })
}

/// Steps 6 and 7: the swap, then the old file's deletion or the way back.
fn finish(
    place: &Place<'_>,
    copy_seen: &Seen,
    made: &Made,
    result: &mut ShareResult,
) -> Result<(), End> {
    if let Err(e) = place.swap() {
        let end = unsupported(e, "swap the files");
        // A refused swap changed nothing; look rather than trust it.
        return Err(with_left(end, place.discard_clone(&made.seen, None)));
    }
    result.replaced = true;
    // Both files as the swap left them. From here a change to either moves
    // its change time, whatever it touches.
    let clone_after = place
        .look(&place.name)
        .ok()
        .filter(|now| now.same_contents(&made.seen));
    let old_after = place
        .look(&place.temporary)
        .ok()
        .filter(|now| now.same_contents(copy_seen));
    // A tag set right before the swap leaves the contents and their times
    // alone, so the old file is compared with what the clone was given, and
    // not with the clone, which the user may have tagged since.
    let old_kept = place
        .describe(&place.temporary)
        .is_ok_and(|old| old.lost_in(&made.given).is_none());
    let mut why = (old_after.is_none() || !old_kept).then_some(SkipReason::Changed);
    let old_untouched = || old_after.is_some() && place.look(&place.temporary).ok() == old_after;
    if why.is_none() {
        let open_files = place.ctx.open_files;
        open_files.forget();
        // Looked at again after the holders: one may have written and closed.
        why = match open_files.holder_inside(&place.shown) {
            Some(holder) => Some(SkipReason::InUse { holder }),
            None if place.still_there() && old_untouched() => None,
            None => Some(SkipReason::Changed),
        };
    }
    // What was done to the path since the swap was done to the clone and
    // stays with it: only the old file decides.
    if let Some(why) = why {
        return Err(swap_back(place, clone_after, made, skip(why), result));
    }
    let removal = remove_file_at(
        place.dir.as_fd(),
        &place.temporary,
        copy_seen.identity,
        &place.shown,
    );
    match removal.failures.first() {
        None => {
            result.bytes_shared = removal.freed;
            Ok(())
        }
        Some(failure) => Err(with_left(
            fail("delete the old copy", &failure.error),
            place.left(old_untouched()),
        )),
    }
}

/// Puts the user's file back at its path: someone changed or opened it
/// around the swap, and what they wrote must be what the path shows.
/// `clone_after` is the clone as the swap put it at the path.
fn swap_back(
    place: &Place<'_>,
    clone_after: Option<Seen>,
    made: &Made,
    end: End,
    result: &mut ShareResult,
) -> End {
    if clone_after.is_none() || place.look(&place.name).ok() != clone_after {
        // The path changed too, so it holds no clone of ours any more. Both
        // files stay: neither is ours to choose.
        result.replaced = false;
        return with_left(end, place.left(false));
    }
    if let Err(e) = place.swap() {
        return with_left(fail("put the file back", &e), place.left(false));
    }
    result.replaced = false;
    // A tag set at the path before this swap went with the clone.
    with_left(end, place.discard_clone(&made.seen, Some(&made.given)))
}

/// `end`, turned into a failure when it leaves a file behind.
fn with_left(end: End, left: Option<Left>) -> End {
    let Some(left) = left else {
        return end;
    };
    let error = match end {
        End::Fail { error, .. } => error,
        End::Skip(reason) => format!("{reason:?}"),
        End::Stop(reason) => format!("{reason:?}"),
    };
    End::Fail {
        error,
        left: Some(left),
    }
}

fn go_on(ctx: &ShareContext<'_>) -> Result<(), End> {
    if is_cancelled(ctx.cancel) {
        return Err(End::Stop(StopReason::Cancelled));
    }
    policy_unchanged(ctx.policy).map_err(End::Stop)
}

fn is_cancelled(cancel: Option<&AtomicBool>) -> bool {
    cancel.is_some_and(|flag| flag.load(Ordering::Acquire))
}

fn unsupported(error: io::Error, step: &str) -> End {
    match error.raw_os_error() {
        Some(libc::ENOTSUP | libc::EXDEV | libc::EINVAL | libc::ENOSYS) => {
            ShareSkip::NotSupported.into()
        }
        _ => fail(step, &error),
    }
}

/// Whether both files hold the same `length` bytes and nothing after them;
/// `None` when cancelled.
fn same_bytes(
    a: &File,
    b: &File,
    length: u64,
    cancel: Option<&AtomicBool>,
) -> io::Result<Option<bool>> {
    let (mut a, mut b) = (a, b);
    let mut left = vec![0u8; CHUNK_BYTES];
    let mut right = vec![0u8; CHUNK_BYTES];
    let mut total = 0u64;
    loop {
        if is_cancelled(cancel) {
            return Ok(None);
        }
        let (n, m) = (fill(&mut a, &mut left)?, fill(&mut b, &mut right)?);
        if left[..n] != right[..m] {
            return Ok(Some(false));
        }
        total += n as u64;
        if n < CHUNK_BYTES {
            return Ok(Some(total == length));
        }
    }
}

/// Reads until `buffer` is full or the file ends.
fn fill(file: &mut &File, buffer: &mut [u8]) -> io::Result<usize> {
    let mut at = 0;
    while at < buffer.len() {
        match file.read(&mut buffer[at..]) {
            Ok(0) => break,
            Ok(n) => at += n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Err(e) => return Err(e),
        }
    }
    Ok(at)
}

/// A name nothing in the folder has: the clone call refuses one in use.
fn temporary_name() -> CString {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    let n = NEXT.fetch_add(1, Ordering::Relaxed);
    let name = format!("{TEMPORARY_PREFIX}{}-{nanos:x}-{n}", std::process::id());
    CString::new(name).unwrap_or_default()
}

fn openat(dir: BorrowedFd<'_>, name: &CStr, flags: libc::c_int) -> io::Result<File> {
    // Never waits on a pipe put at the name, and never follows a symlink.
    let flags = flags | libc::O_NOFOLLOW | libc::O_CLOEXEC | libc::O_NONBLOCK;
    // SAFETY: `dir` is live, `name` is NUL-terminated, and no O_CREAT is set.
    let fd = unsafe { libc::openat(dir.as_raw_fd(), name.as_ptr(), flags) };
    if fd < 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: a successful openat returns a descriptor nobody else owns.
    Ok(unsafe { File::from_raw_fd(fd) })
}

fn open_at(dir: BorrowedFd<'_>, name: &CStr) -> io::Result<File> {
    openat(dir, name, libc::O_RDONLY)
}

fn open_keeper(path: &Path) -> io::Result<File> {
    let (dir, name) = open_parent(path)?;
    open_at(dir.as_fd(), &name)
}

/// Opens the clone for reading and writing. It starts with the keeper's
/// mode, which may refuse that; the copy's own mode is set later.
fn open_clone(place: &Place<'_>) -> io::Result<File> {
    // SAFETY: the folder is live and the name NUL-terminated; the name was
    // made by this run a moment ago, and a symlink is not followed.
    let rc = unsafe {
        libc::fchmodat(
            place.dir.as_raw_fd(),
            place.temporary.as_ptr(),
            0o600,
            system::CHMOD_NOFOLLOW,
        )
    };
    if rc != 0 {
        return Err(io::Error::last_os_error());
    }
    openat(place.dir.as_fd(), &place.temporary, libc::O_RDWR)
}

#[cfg(test)]
mod tests;
