//! Share Space: a picked copy keeps its place, its name and its metadata,
//! and becomes an APFS clone of its group's keeper, so both use the blocks
//! of one. No file of the user goes away; what is deleted is the copy's old
//! inode, after its clone was read back and found equal byte for byte.
//!
//! One copy, in order. Before the swap any failure deletes the clone and
//! leaves the copy as it was; the path is never without a file:
//!
//! 1. Large Files' per-item checks, then the refusals of [`ShareSkip`].
//! 2. Clone the keeper, from its open descriptor, to a new name in the
//!    copy's own folder.
//! 3. Read the clone and the copy to the end and compare them. The clone is
//!    a snapshot, so a later write to the keeper changes nothing checked.
//! 4. Give the clone the copy's metadata and read it back.
//! 5. The copy must still be the inode, length and times of step 3, and no
//!    process may hold it.
//! 6. Record both names in the [`journal`], then swap them in one step.
//! 7. The old file, now under the temporary name, must still be what step 5
//!    saw and held by nobody; otherwise the names are swapped back. Then it
//!    is deleted, pinned to its inode.
//!
//! What this cannot see: a write through a memory map can leave the times
//! as they were, and a map with no descriptor is not listed as a holder.

mod journal;
mod system;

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
use crate::clean::open_files::OpenFiles;
use crate::clean::protection_store::StoreLease;
use crate::progress::ProgressCallback;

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

/// What the run asks of the volume; a seam so tests can fail each step.
pub trait ShareVolume {
    /// Why this file cannot take part, from its flags and attributes.
    fn refuses(&self, path: &Path, file: &File, meta: &Metadata) -> Option<ShareSkip>;
    /// Makes `name` in `dir` a clone of `keeper`. Fails when `name` exists.
    fn clone_file(&self, keeper: &File, dir: BorrowedFd<'_>, name: &CStr) -> io::Result<()>;
    /// Gives `to` every piece of `from`'s metadata and reads it back; an
    /// error names what could not be kept.
    fn copy_metadata(&self, from: &File, to: &File) -> io::Result<()>;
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
    /// Its tags, dates, permissions or other metadata could not be kept.
    MetadataNotKept(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ShareOutcome {
    /// The path holds a clone of the keeper; the old inode is gone.
    Shared,
    Skipped(ShareSkip),
    /// A step failed. `left` is a file the run could not take away: a second
    /// copy of the same contents, under a temporary name.
    Failed {
        error: String,
        left: Option<PathBuf>,
    },
    /// The run stopped before this copy, or while it was compared.
    NotAttempted,
}

#[derive(Debug, Clone)]
pub struct ShareResult {
    pub path: PathBuf,
    pub outcome: ShareOutcome,
    /// The path holds the clone now. Also true for a failure after the swap.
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
    Fail {
        error: String,
        left: Option<PathBuf>,
    },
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
    /// `temporary` as a path, for messages.
    shown: PathBuf,
    ctx: &'a ShareContext<'a>,
}

impl Place<'_> {
    fn look(&self, name: &CStr) -> io::Result<Seen> {
        Ok(Seen::of(&open_at(self.dir.as_fd(), name)?.metadata()?))
    }

    /// Deletes the clone this run made while it is still at the temporary
    /// name, unchanged and held by nobody. The path of what stays otherwise.
    fn discard_clone(&self, clone: &Seen) -> Option<PathBuf> {
        let ours = self
            .look(&self.temporary)
            .is_ok_and(|now| now.same_contents(clone));
        self.ctx.open_files.forget();
        if !ours || self.ctx.open_files.holder_inside(&self.shown).is_some() {
            return Some(self.shown.clone());
        }
        let removal = remove_file_at(
            self.dir.as_fd(),
            &self.temporary,
            clone.identity,
            &self.shown,
        );
        (!removal.is_complete()).then(|| self.shown.clone())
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
        },
        &MoveChecks {
            home: ctx.home,
            roots: ctx.roots,
            open_files: ctx.open_files,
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
    for (path, file, meta) in [
        (path, &copy, &copy_meta),
        (planned.keeper.as_path(), &keeper, &keeper_meta),
    ] {
        if let Some(reason) = ctx.volume.refuses(path, file, meta) {
            return Err(reason.into());
        }
    }

    ctx.volume
        .clone_file(&keeper, place.dir.as_fd(), &place.temporary)
        .map_err(|e| unsupported(e, "clone the kept file"))?;
    drop(keeper);
    let clone_seen = match prepare_clone(&place, copy, &copy_seen) {
        Ok(seen) => seen,
        Err((end, clone)) => {
            // Nothing took the copy's place yet: the clone alone goes.
            let left = match clone.or_else(|| place.look(&place.temporary).ok()) {
                Some(clone) => place.discard_clone(&clone),
                None => Some(place.shown.clone()),
            };
            return Err(with_left(end, left));
        }
    };
    let abandon = |end: End| with_left(end, place.discard_clone(&clone_seen));

    let entry = match ctx.journal.begin(&Interrupted {
        path: planned.path.clone(),
        temporary: place.shown.clone(),
        old: copy_seen.identity,
        clone: clone_seen.identity,
    }) {
        Ok(entry) => entry,
        Err(e) => return Err(abandon(fail("record the change", &e))),
    };
    let done = finish(&place, &copy_seen, &clone_seen, result);
    // The entry stays while a file does, so the next launch can name it.
    let left = matches!(&done, Err(End::Fail { left: Some(_), .. }));
    if !left {
        ctx.journal.end(entry);
    }
    done
}

/// Steps 3 to 5 on a clone just made. On an error, the clone as last seen
/// when it was looked at.
fn prepare_clone(
    place: &Place<'_>,
    copy: File,
    copy_seen: &Seen,
) -> Result<Seen, (End, Option<Seen>)> {
    let ctx = place.ctx;
    let early = |end| (end, None);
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
    let clone_seen = look(&clone).map_err(|e| early(fail("read the clone", &e)))?;
    let late = |end| (end, Some(clone_seen));
    drop((clone, copy));

    // The slow part is over: nothing below may rest on what it was before.
    go_on(ctx).map_err(late)?;
    ctx.open_files.forget();
    let path = place.shown.with_file_name(os_name(&place.name));
    if let Some(holder) = ctx.open_files.holder_inside(&path) {
        return Err(late(skip(SkipReason::InUse { holder })));
    }
    if !place.look(&place.name).is_ok_and(|now| now == *copy_seen) {
        return Err(late(skip(SkipReason::Changed)));
    }
    Ok(clone_seen)
}

/// Steps 6 and 7: the swap, then the old file's deletion or the way back.
fn finish(
    place: &Place<'_>,
    copy_seen: &Seen,
    clone_seen: &Seen,
    result: &mut ShareResult,
) -> Result<(), End> {
    if let Err(e) = place.swap() {
        let end = unsupported(e, "swap the files");
        // A refused swap changed nothing; look rather than trust it.
        return Err(with_left(end, place.discard_clone(clone_seen)));
    }
    result.replaced = true;
    let old_unchanged = || {
        place
            .look(&place.temporary)
            .is_ok_and(|now| now.same_contents(copy_seen))
    };
    let open_files = place.ctx.open_files;
    let holder = if old_unchanged() {
        open_files.forget();
        open_files.holder_inside(&place.shown)
    } else {
        None
    };
    // Looked at again after the holders: one may have written and closed.
    if holder.is_some() || !old_unchanged() {
        let why = holder.map_or(SkipReason::Changed, |holder| SkipReason::InUse { holder });
        return Err(swap_back(place, clone_seen, skip(why), result));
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
            Some(place.shown.clone()),
        )),
    }
}

/// Puts the user's file back at its path: someone changed or opened it
/// around the swap, and what they wrote must be what the path shows.
fn swap_back(place: &Place<'_>, clone_seen: &Seen, end: End, result: &mut ShareResult) -> End {
    let clone_there = place
        .look(&place.name)
        .is_ok_and(|now| now.same_contents(clone_seen));
    if !clone_there {
        // The path changed too. Both files stay: neither is ours to choose.
        return with_left(end, Some(place.shown.clone()));
    }
    if let Err(e) = place.swap() {
        return with_left(fail("put the file back", &e), Some(place.shown.clone()));
    }
    result.replaced = false;
    with_left(end, place.discard_clone(clone_seen))
}

/// `end`, turned into a failure when it leaves a file behind.
fn with_left(end: End, left: Option<PathBuf>) -> End {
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

fn os_name(name: &CStr) -> &std::ffi::OsStr {
    use std::os::unix::ffi::OsStrExt;
    std::ffi::OsStr::from_bytes(name.to_bytes())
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
