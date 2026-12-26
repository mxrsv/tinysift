//! Share Space on temp-dir fixtures. `FakeVolume` copies bytes in place of
//! cloning and can fail or meddle at each step, so the order of the steps is
//! checked on any volume; the macOS tests at the end use real APFS clones.
//! Nothing here reads or changes a file outside the fixture.

use std::cell::{Cell, RefCell};
use std::fs;
use std::os::fd::AsRawFd;
use std::os::unix::fs::PermissionsExt;
use std::sync::atomic::AtomicBool;
use std::time::SystemTime;

use tempfile::TempDir;

use super::*;
use crate::clean::fs_safe::fingerprint;
use crate::clean::open_files::{HeldPaths, NoOpenFiles, Running};
use crate::clean::protection::RuleScope;
use crate::clean::protection_store::ProtectionStore;

const SIZE: usize = 3 * CHUNK_BYTES / 2;

struct Fixture {
    _dir: TempDir,
    home: PathBuf,
    store: ProtectionStore,
    journal: ShareJournal,
}

impl Fixture {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        // The checks refuse a path through a symlink such as macOS's /var.
        let base = dir.path().canonicalize().unwrap();
        let home = base.join("home");
        fs::create_dir_all(home.join("Movies")).unwrap();
        fs::create_dir_all(home.join("Downloads")).unwrap();
        Self {
            _dir: dir,
            store: ProtectionStore::at(base.join("support/rules")),
            journal: ShareJournal::in_folder(&base.join("support")),
            home,
        }
    }

    fn file(&self, relative: &str, seed: u8) -> PathBuf {
        let path = self.home.join(relative);
        fs::write(&path, bytes(seed)).unwrap();
        path
    }

    /// The keeper, and a copy with its own mode and an older date.
    fn pair(&self) -> (PathBuf, PathBuf) {
        let keeper = self.file("Movies/holiday.mov", 1);
        let copy = self.file("Downloads/holiday.mov", 1);
        fs::set_permissions(&copy, fs::Permissions::from_mode(0o640)).unwrap();
        let old = SystemTime::now() - Duration::from_secs(90_000);
        File::options()
            .write(true)
            .open(&copy)
            .unwrap()
            .set_modified(old)
            .unwrap();
        (keeper, copy)
    }

    fn run(&self, plan: &[PlannedShare], volume: &dyn ShareVolume) -> ShareReport {
        self.run_with(plan, volume, &NoOpenFiles, None, &|| None)
    }

    fn run_with(
        &self,
        plan: &[PlannedShare],
        volume: &dyn ShareVolume,
        open_files: &dyn OpenFiles,
        cancel: Option<&AtomicBool>,
        free_bytes: &dyn Fn() -> Option<u64>,
    ) -> ShareReport {
        let lease = self.store.lease().unwrap();
        share_space(
            plan,
            &ShareContext {
                home: &self.home,
                roots: std::slice::from_ref(&self.home),
                volume,
                journal: &self.journal,
                open_files,
                free_bytes,
                cancel,
                progress: None,
                policy: &lease,
            },
        )
    }

    /// The temporary files anywhere in the home.
    fn temporaries(&self) -> Vec<PathBuf> {
        ["Movies", "Downloads"]
            .iter()
            .flat_map(|dir| fs::read_dir(self.home.join(dir)).unwrap())
            .map(|entry| entry.unwrap().path())
            .filter(|path| {
                let name = path.file_name().unwrap().to_string_lossy();
                name.starts_with(TEMPORARY_PREFIX)
            })
            .collect()
    }
}

fn bytes(seed: u8) -> Vec<u8> {
    (0..SIZE).map(|i| (i % 251) as u8 ^ seed).collect()
}

fn planned(keeper: &Path, copy: &Path) -> PlannedShare {
    PlannedShare {
        path: copy.to_path_buf(),
        fingerprint: fingerprint(copy).unwrap(),
        keeper: keeper.to_path_buf(),
        keeper_fingerprint: fingerprint(keeper).unwrap(),
    }
}

fn inode(path: &Path) -> u64 {
    fs::symlink_metadata(path).unwrap().ino()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Step {
    Clone,
    Metadata,
    Swap,
    /// The second swap of one copy.
    SwapBack,
}

type Hook<'a> = Box<dyn Fn(Step) -> io::Result<()> + 'a>;

/// Runs `before` ahead of each step and `after` once it is done; an error
/// from either is the step's.
struct FakeVolume<'a> {
    before: Hook<'a>,
    after: Hook<'a>,
    refuse: Option<(Role, ShareSkip)>,
    swaps: Cell<u32>,
}

impl<'a> FakeVolume<'a> {
    fn new() -> Self {
        Self {
            before: Box::new(|_| Ok(())),
            after: Box::new(|_| Ok(())),
            refuse: None,
            swaps: Cell::new(0),
        }
    }

    fn before(step: Step, act: impl Fn() -> io::Result<()> + 'a) -> Self {
        Self {
            before: Box::new(move |at| if at == step { act() } else { Ok(()) }),
            ..Self::new()
        }
    }

    fn after(step: Step, act: impl Fn() -> io::Result<()> + 'a) -> Self {
        Self {
            after: Box::new(move |at| if at == step { act() } else { Ok(()) }),
            ..Self::new()
        }
    }

    fn step(&self, step: Step, act: impl FnOnce() -> io::Result<()>) -> io::Result<()> {
        (self.before)(step)?;
        act()?;
        (self.after)(step)
    }
}

impl ShareVolume for FakeVolume<'_> {
    fn refuses(&self, role: Role, _: &Path, _: &File, _: &Metadata) -> Option<ShareSkip> {
        let (refused, reason) = self.refuse.as_ref()?;
        (*refused == role).then(|| reason.clone())
    }

    fn clone_file(&self, keeper: &File, dir: BorrowedFd<'_>, name: &CStr) -> io::Result<()> {
        self.step(Step::Clone, || {
            let flags = libc::O_WRONLY | libc::O_CREAT | libc::O_EXCL;
            // SAFETY: the folder is live, the name NUL-terminated.
            let fd = unsafe { libc::openat(dir.as_raw_fd(), name.as_ptr(), flags, 0o600) };
            if fd < 0 {
                return Err(io::Error::last_os_error());
            }
            // SAFETY: a fresh descriptor nobody else owns.
            let mut to = unsafe { File::from_raw_fd(fd) };
            io::copy(&mut &*keeper, &mut to).map(|_| ())
        })
    }

    fn copy_metadata(&self, from: &File, to: &File) -> io::Result<()> {
        self.step(Step::Metadata, || {
            let meta = from.metadata()?;
            to.set_permissions(meta.permissions())?;
            to.set_modified(meta.modified()?)
        })
    }

    fn describe(&self, file: &File) -> io::Result<Description> {
        Ok(Description {
            mode: file.metadata()?.mode(),
            ..Description::default()
        })
    }

    fn swap(&self, dir: BorrowedFd<'_>, a: &CStr, b: &CStr) -> io::Result<()> {
        self.swaps.set(self.swaps.get() + 1);
        let step = match self.swaps.get() {
            1 => Step::Swap,
            _ => Step::SwapBack,
        };
        self.step(step, || {
            #[cfg(target_os = "macos")]
            return SystemVolume.swap(dir, a, b);
            #[cfg(target_os = "linux")]
            {
                let fd = dir.as_raw_fd();
                // SAFETY: the folder is live, both names NUL-terminated.
                let rc = unsafe {
                    libc::syscall(
                        libc::SYS_renameat2,
                        fd,
                        a.as_ptr(),
                        fd,
                        b.as_ptr(),
                        libc::RENAME_EXCHANGE,
                    )
                };
                if rc == 0 {
                    Ok(())
                } else {
                    Err(io::Error::last_os_error())
                }
            }
        })
    }
}

fn broken() -> io::Result<()> {
    Err(io::Error::from_raw_os_error(libc::ENOSPC))
}

/// The copy is byte for byte and inode for inode what it was, and the run
/// left nothing beside it or in the journal.
fn assert_untouched(fixture: &Fixture, copy: &Path, was: u64) {
    assert_eq!(inode(copy), was);
    assert_eq!(fs::read(copy).unwrap(), bytes(1));
    assert_eq!(fs::metadata(copy).unwrap().mode() & 0o777, 0o640);
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
    assert!(fixture.journal.interrupted().unwrap().is_empty());
}

fn outcome(report: &ShareReport) -> &ShareOutcome {
    &report.results[0].outcome
}

#[test]
fn a_copy_is_replaced_in_place_with_its_own_mode_and_date() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let (was, date) = (
        inode(&copy),
        fs::metadata(&copy).unwrap().modified().unwrap(),
    );
    let report = fixture.run(&[planned(&keeper, &copy)], &FakeVolume::new());
    assert_eq!(*outcome(&report), ShareOutcome::Shared);
    assert!(report.results[0].replaced);
    assert!(report.bytes_shared() >= SIZE as u64);
    let meta = fs::metadata(&copy).unwrap();
    assert_ne!(meta.ino(), was);
    assert_eq!(meta.mode() & 0o777, 0o640);
    assert_eq!(meta.modified().unwrap(), date);
    assert_eq!(fs::read(&copy).unwrap(), bytes(1));
    assert_eq!(fs::read(&keeper).unwrap(), bytes(1));
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
    assert!(fixture.journal.interrupted().unwrap().is_empty());
}

#[test]
fn a_failure_before_or_at_the_swap_leaves_the_copy_as_it_was() {
    for step in [Step::Clone, Step::Metadata, Step::Swap] {
        let fixture = Fixture::new();
        let (keeper, copy) = fixture.pair();
        let was = inode(&copy);
        let report = fixture.run(
            &[planned(&keeper, &copy)],
            &FakeVolume::before(step, broken),
        );
        assert!(
            matches!(
                outcome(&report),
                ShareOutcome::Failed { left: None, .. }
                    | ShareOutcome::Skipped(ShareSkip::MetadataNotKept(_))
            ),
            "{step:?}: {report:?}"
        );
        assert!(!report.results[0].replaced);
        assert_untouched(&fixture, &copy, was);
    }
}

#[test]
fn a_volume_that_cannot_clone_or_swap_is_a_skip() {
    for step in [Step::Clone, Step::Swap] {
        let fixture = Fixture::new();
        let (keeper, copy) = fixture.pair();
        let was = inode(&copy);
        let volume = FakeVolume::before(step, || Err(io::Error::from_raw_os_error(libc::ENOTSUP)));
        let report = fixture.run(&[planned(&keeper, &copy)], &volume);
        assert_eq!(
            *outcome(&report),
            ShareOutcome::Skipped(ShareSkip::NotSupported)
        );
        assert_untouched(&fixture, &copy, was);
    }
}

/// The scan's word is never enough: same length and date, other bytes.
#[test]
fn a_copy_whose_bytes_differ_is_skipped() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let date = fs::metadata(&copy).unwrap().modified().unwrap();
    let mut other = bytes(1);
    *other.last_mut().unwrap() ^= 1;
    fs::write(&copy, &other).unwrap();
    let file = File::options().write(true).open(&copy).unwrap();
    file.set_modified(date).unwrap();
    let report = fixture.run(&[planned(&keeper, &copy)], &FakeVolume::new());
    assert_eq!(*outcome(&report), ShareOutcome::Skipped(ShareSkip::Differs));
    assert_eq!(fs::read(&copy).unwrap(), other);
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
}

#[test]
fn a_keeper_written_after_the_clone_changes_nothing_shared() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let volume = FakeVolume::after(Step::Clone, || fs::write(&keeper, b"new"));
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert_eq!(*outcome(&report), ShareOutcome::Shared);
    assert_eq!(fs::read(&copy).unwrap(), bytes(1));
    drop(volume);
    assert_eq!(fs::read(&keeper).unwrap(), b"new");
}

#[test]
fn an_edit_between_the_comparison_and_the_swap_survives() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let volume = FakeVolume::after(Step::Metadata, || fs::write(&copy, b"edited"));
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert_eq!(
        *outcome(&report),
        ShareOutcome::Skipped(ShareSkip::Check(SkipReason::Changed))
    );
    assert_eq!(fs::read(&copy).unwrap(), b"edited");
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
}

/// Written after the last look and before the names change.
#[test]
fn an_edit_right_before_the_swap_is_put_back() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let volume = FakeVolume::before(Step::Swap, || fs::write(&copy, b"edited"));
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert_eq!(volume.swaps.get(), 2);
    assert_eq!(
        *outcome(&report),
        ShareOutcome::Skipped(ShareSkip::Check(SkipReason::Changed))
    );
    assert!(!report.results[0].replaced);
    assert_eq!(fs::read(&copy).unwrap(), b"edited");
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
    assert!(fixture.journal.interrupted().unwrap().is_empty());
}

/// An app that saves by writing a new file and renaming it over the path.
#[test]
fn a_file_saved_over_the_path_right_before_the_swap_is_put_back() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let saved = fixture.home.join("Movies/save");
    let volume = FakeVolume::before(Step::Swap, || {
        fs::write(&saved, b"saved")?;
        fs::rename(&saved, &copy)
    });
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert!(matches!(outcome(&report), ShareOutcome::Skipped(_)));
    assert_eq!(fs::read(&copy).unwrap(), b"saved");
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
}

/// Both sides were written around the swap: neither is TinySift's to drop.
#[test]
fn when_both_files_changed_around_the_swap_both_stay_and_are_named() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let volume = FakeVolume {
        before: Box::new(|step| match step {
            Step::Swap => fs::write(&copy, b"before"),
            _ => Ok(()),
        }),
        after: Box::new(|step| match step {
            Step::Swap => fs::write(&copy, b"after"),
            _ => Ok(()),
        }),
        ..FakeVolume::new()
    };
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    let ShareOutcome::Failed {
        left: Some(left), ..
    } = outcome(&report)
    else {
        panic!("{report:?}");
    };
    assert!(!report.results[0].replaced);
    assert_eq!(fs::read(&copy).unwrap(), b"after");
    assert_eq!(fs::read(&left.path).unwrap(), b"before");
    assert!(!left.safe_to_delete);
    let named = Interrupted {
        path: copy.clone(),
        temporary: left.path.clone(),
        safe_to_delete: false,
    };
    assert_eq!(fixture.journal.interrupted().unwrap(), [named]);
}

#[test]
fn a_swap_back_that_fails_names_the_file_it_left() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let volume = FakeVolume {
        before: Box::new(|step| match step {
            Step::Swap => fs::write(&copy, b"edited"),
            Step::SwapBack => broken(),
            _ => Ok(()),
        }),
        ..FakeVolume::new()
    };
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    let ShareOutcome::Failed {
        left: Some(left), ..
    } = outcome(&report)
    else {
        panic!("{report:?}");
    };
    assert_eq!(fs::read(&left.path).unwrap(), b"edited");
    assert!(!left.safe_to_delete);
    let named = fixture.journal.interrupted().unwrap();
    assert_eq!(named.len(), 1);
    assert!(!named[0].safe_to_delete);
    // Taken away by hand, it needs no naming, and a later run starts clean.
    fs::remove_file(&left.path).unwrap();
    assert!(fixture.journal.interrupted().unwrap().is_empty());
}

/// Answers from a list that a test changes, naming paths as they are asked.
struct Holding<'a>(&'a dyn Fn(&Path) -> bool);

impl OpenFiles for Holding<'_> {
    fn holder_inside(&self, path: &Path) -> Option<String> {
        (self.0)(path).then(|| "Preview".to_string())
    }

    fn running_from(&self, _: &Path) -> Running {
        Running::Nobody
    }

    fn held_by(&self, _: &Path, _: &[&str]) -> Running {
        Running::Nobody
    }
}

#[test]
fn a_copy_an_app_holds_is_left_before_and_after_the_swap() {
    let held = ShareOutcome::Skipped(ShareSkip::Check(SkipReason::InUse {
        holder: "Preview".into(),
    }));
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let was = inode(&copy);
    let plan = [planned(&keeper, &copy)];
    let by_path = HeldPaths::new([(copy.clone(), "Preview".to_string())]);
    let report = fixture.run_with(&plan, &FakeVolume::new(), &by_path, None, &|| None);
    assert_eq!(*outcome(&report), held);
    assert_untouched(&fixture, &copy, was);

    // Opened while the files were compared: seen by the second look.
    let asked = Cell::new(0);
    let later = |path: &Path| path == copy && asked.replace(asked.get() + 1) == 1;
    let volume = FakeVolume::new();
    let report = fixture.run_with(&plan, &volume, &Holding(&later), None, &|| None);
    assert_eq!(*outcome(&report), held);
    assert_eq!(volume.swaps.get(), 0);
    assert_untouched(&fixture, &copy, was);

    // Opened right before the swap: the old file is held under its new name.
    let asked = Cell::new(0);
    let old_name = |path: &Path| path != copy && asked.replace(asked.get() + 1) == 0;
    let volume = FakeVolume::new();
    let report = fixture.run_with(&plan, &volume, &Holding(&old_name), None, &|| None);
    assert_eq!(*outcome(&report), held);
    assert_eq!(volume.swaps.get(), 2);
    assert_untouched(&fixture, &copy, was);
}

#[test]
fn what_the_checks_or_the_volume_refuse_is_never_cloned() {
    let cloned = || panic!("nothing may be cloned");
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let was = inode(&copy);

    // The reason names the file it is about.
    for (role, said) in [
        (Role::Copy, ShareSkip::Locked),
        (Role::Keeper, ShareSkip::Keeper(Box::new(ShareSkip::Locked))),
    ] {
        let volume = FakeVolume {
            refuse: Some((role, ShareSkip::Locked)),
            ..FakeVolume::before(Step::Clone, cloned)
        };
        let report = fixture.run(&[planned(&keeper, &copy)], &volume);
        assert_eq!(*outcome(&report), ShareOutcome::Skipped(said));
        assert_untouched(&fixture, &copy, was);
    }

    let volume = FakeVolume::before(Step::Clone, cloned);
    let stale = planned(&keeper, &copy);
    fs::write(&keeper, bytes(2)).unwrap();
    let report = fixture.run(&[stale], &volume);
    assert_eq!(
        *outcome(&report),
        ShareOutcome::Skipped(ShareSkip::Check(SkipReason::KeeperChanged))
    );
    fs::write(&keeper, bytes(1)).unwrap();

    let mut lease = fixture.store.lease().unwrap();
    let revision = lease.snapshot().revision;
    lease.add(revision, &copy, RuleScope::File).unwrap();
    drop(lease);
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert!(matches!(
        outcome(&report),
        ShareOutcome::Skipped(ShareSkip::Check(SkipReason::Kept { .. }))
    ));
    assert_untouched(&fixture, &copy, was);
}

#[test]
fn a_copy_with_another_hard_link_or_borrowed_rights_is_skipped() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let link = fixture.home.join("Movies/link.mov");
    fs::hard_link(&copy, &link).unwrap();
    let report = fixture.run(&[planned(&keeper, &copy)], &FakeVolume::new());
    assert_eq!(
        *outcome(&report),
        ShareOutcome::Skipped(ShareSkip::HardLinked)
    );
    fs::remove_file(&link).unwrap();
    fs::set_permissions(&copy, fs::Permissions::from_mode(0o4755)).unwrap();
    let report = fixture.run(&[planned(&keeper, &copy)], &FakeVolume::new());
    assert_eq!(
        *outcome(&report),
        ShareOutcome::Skipped(ShareSkip::NotOwned)
    );
}

#[test]
fn stop_keeps_the_copy_being_compared_and_the_rest() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let second = fixture.file("Downloads/second.mov", 1);
    let was = inode(&copy);
    let cancel = AtomicBool::new(false);
    let volume = FakeVolume::after(Step::Clone, || {
        cancel.store(true, Ordering::Release);
        Ok(())
    });
    let plan = [planned(&keeper, &copy), planned(&keeper, &second)];
    let report = fixture.run_with(&plan, &volume, &NoOpenFiles, Some(&cancel), &|| None);
    assert_eq!(report.stopped, Some(StopReason::Cancelled));
    assert!(report
        .results
        .iter()
        .all(|r| r.outcome == ShareOutcome::NotAttempted));
    assert_untouched(&fixture, &copy, was);
}

#[test]
fn a_change_that_cannot_be_recorded_is_not_made() {
    let mut fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let was = inode(&copy);
    // A folder where the journal's file would be.
    let blocked = fixture.home.join("Movies");
    fs::create_dir(blocked.join("share-space.jsonl")).unwrap();
    let journal = std::mem::replace(&mut fixture.journal, ShareJournal::in_folder(&blocked));
    let volume = FakeVolume::new();
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert!(matches!(outcome(&report), ShareOutcome::Failed { .. }));
    assert_eq!(volume.swaps.get(), 0);
    fixture.journal = journal;
    assert_untouched(&fixture, &copy, was);
}

/// A tag, a mode or an access rule set right before the swap: the contents
/// and their times say nothing of it.
#[test]
fn a_change_to_the_metadata_alone_right_before_the_swap_is_put_back() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let was = inode(&copy);
    let volume = FakeVolume::before(Step::Swap, || {
        fs::set_permissions(&copy, fs::Permissions::from_mode(0o600))
    });
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert_eq!(
        *outcome(&report),
        ShareOutcome::Skipped(ShareSkip::Check(SkipReason::Changed))
    );
    assert_eq!(volume.swaps.get(), 2);
    assert_eq!(inode(&copy), was);
    assert_eq!(fs::metadata(&copy).unwrap().mode() & 0o777, 0o600);
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
}

/// After the swap the path is the clone: what the user does there stays, and
/// the old file, which nobody touched, goes.
#[test]
fn a_change_at_the_path_right_after_the_swap_stays() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let plan = [planned(&keeper, &copy)];
    let asked = Cell::new(false);
    // The holders are asked about the old file once both were looked at.
    let tag = |path: &Path| {
        if path != copy && !asked.replace(true) {
            fs::set_permissions(&copy, fs::Permissions::from_mode(0o600)).unwrap();
        }
        false
    };
    let report = fixture.run_with(&plan, &FakeVolume::new(), &Holding(&tag), None, &|| None);
    assert_eq!(*outcome(&report), ShareOutcome::Shared);
    assert_eq!(fs::metadata(&copy).unwrap().mode() & 0o777, 0o600);
    assert_eq!(fs::read(&copy).unwrap(), bytes(1));
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());

    // Both sides changed in other ways than their contents: both stay.
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let plan = [planned(&keeper, &copy)];
    let both = |path: &Path| {
        if path == copy {
            return false;
        }
        fs::set_permissions(&copy, fs::Permissions::from_mode(0o600)).unwrap();
        true
    };
    let report = fixture.run_with(&plan, &FakeVolume::new(), &Holding(&both), None, &|| None);
    let ShareOutcome::Failed {
        left: Some(left), ..
    } = outcome(&report)
    else {
        panic!("{report:?}");
    };
    assert!(!left.safe_to_delete);
    assert_eq!(fs::metadata(&copy).unwrap().mode() & 0o777, 0o600);
    // The old file is as it was recorded, and an app still holds it: the
    // journal repeats what the run said and never more.
    assert!(!fixture.journal.interrupted().unwrap()[0].safe_to_delete);
}

fn set_mode(path: &Path, mode: u32) -> io::Result<()> {
    fs::set_permissions(path, fs::Permissions::from_mode(mode))
}

/// The same, before the run has looked at anything the swap left.
#[test]
fn a_change_at_the_path_before_the_first_look_stays() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let volume = FakeVolume::after(Step::Swap, || set_mode(&copy, 0o600));
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert_eq!(*outcome(&report), ShareOutcome::Shared);
    assert_eq!(volume.swaps.get(), 1);
    assert_eq!(fs::metadata(&copy).unwrap().mode() & 0o777, 0o600);
    assert_eq!(fixture.temporaries(), Vec::<PathBuf>::new());
}

/// The old file must go back, and the clone took a tag or a mode while it
/// was at the path: it stays, and is not called safe to delete.
#[test]
fn a_clone_changed_at_the_path_is_not_deleted_after_the_way_back() {
    // Before the run first looks at the clone, and after its last look.
    for tagged_at in [Step::Swap, Step::SwapBack] {
        let fixture = Fixture::new();
        let (keeper, copy) = fixture.pair();
        let tag = |step: Step| match step == tagged_at {
            true => set_mode(&copy, 0o600),
            false => Ok(()),
        };
        let volume = FakeVolume {
            before: Box::new(|step| match step {
                Step::Swap => fs::write(&copy, b"edited"),
                Step::SwapBack => tag(step),
                _ => Ok(()),
            }),
            after: Box::new(|step| match step {
                Step::Swap => tag(step),
                _ => Ok(()),
            }),
            ..FakeVolume::new()
        };
        let report = fixture.run(&[planned(&keeper, &copy)], &volume);
        let ShareOutcome::Failed {
            left: Some(left), ..
        } = outcome(&report)
        else {
            panic!("{tagged_at:?}: {report:?}");
        };
        assert_eq!(volume.swaps.get(), 2);
        assert_eq!(fs::read(&copy).unwrap(), b"edited");
        assert_eq!(fs::metadata(&left.path).unwrap().mode() & 0o777, 0o600);
        assert!(!left.safe_to_delete);
        assert!(!fixture.journal.interrupted().unwrap()[0].safe_to_delete);
    }
}

/// A clone may take the keeper's mark; the copy may not have one to lose.
#[test]
fn saved_versions_are_lost_only_from_the_copy() {
    let plain = Description::default();
    let versions = Description {
        has_versions: true,
        ..Description::default()
    };
    assert_eq!(plain.lost_in(&versions), None);
    assert_eq!(versions.lost_in(&plain), Some("the saved versions"));
    assert_eq!(versions.lost_in(&versions), Some("the saved versions"));
}

/// Holders are listed by path: in a folder renamed meanwhile an app that has
/// the file open would not be seen.
#[test]
fn a_folder_renamed_during_the_run_keeps_its_file() {
    for (step, swaps) in [(Step::Metadata, 0), (Step::Swap, 2)] {
        let fixture = Fixture::new();
        let (keeper, copy) = fixture.pair();
        let was = inode(&copy);
        let (from, to) = (
            fixture.home.join("Downloads"),
            fixture.home.join("Downloads 2"),
        );
        let volume = FakeVolume::before(step, || fs::rename(&from, &to));
        let report = fixture.run(&[planned(&keeper, &copy)], &volume);
        assert_eq!(
            *outcome(&report),
            ShareOutcome::Skipped(ShareSkip::Check(SkipReason::Changed)),
            "{step:?}"
        );
        assert_eq!(volume.swaps.get(), swaps);
        fs::rename(&to, &from).unwrap();
        assert_untouched(&fixture, &copy, was);
    }
}

/// What a crash leaves at each step, and what the journal says of it then.
#[test]
fn the_journal_names_the_clone_from_before_it_is_made() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let seen = RefCell::new(Vec::new());
    let look = || {
        seen.borrow_mut().extend(fixture.journal.interrupted()?);
        Ok(())
    };
    let volume = FakeVolume::after(Step::Clone, look);
    fixture.run(&[planned(&keeper, &copy)], &volume);
    let seen = seen.borrow();
    assert_eq!(seen.len(), 1);
    assert_eq!(seen[0].path, copy);
    assert!(seen[0].safe_to_delete);
}

/// A crash after an app saved over the path right before the swap: the file
/// under the temporary name is neither the old one nor the clone, and holds
/// the save.
#[test]
fn a_file_the_journal_never_saw_is_named_and_not_called_safe() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let saved = fixture.home.join("Movies/save");
    let seen = RefCell::new(Vec::new());
    let volume = FakeVolume {
        before: Box::new(|step| match step {
            Step::Swap => {
                fs::write(&saved, b"saved")?;
                fs::rename(&saved, &copy)
            }
            _ => Ok(()),
        }),
        after: Box::new(|step| {
            if step == Step::Swap {
                *seen.borrow_mut() = fixture.journal.interrupted()?;
            }
            Ok(())
        }),
        ..FakeVolume::new()
    };
    fixture.run(&[planned(&keeper, &copy)], &volume);
    let seen = seen.borrow();
    assert_eq!(seen.len(), 1);
    assert!(!seen[0].safe_to_delete);
}

/// A crash between the swap and the deletion: what the journal says then.
#[test]
fn the_journal_names_the_second_file_while_the_names_are_swapped() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let was = inode(&copy);
    let seen = RefCell::new(Vec::new());
    let volume = FakeVolume::after(Step::Swap, || {
        *seen.borrow_mut() = fixture.journal.interrupted()?;
        Ok(())
    });
    let report = fixture.run(&[planned(&keeper, &copy)], &volume);
    assert_eq!(*outcome(&report), ShareOutcome::Shared);
    let seen = seen.borrow();
    assert_eq!(seen.len(), 1);
    assert_eq!(seen[0].path, copy);
    // Nothing had looked at the old file yet.
    assert!(!seen[0].safe_to_delete);
    assert_ne!(inode(&copy), was);
}

#[test]
fn the_freed_figure_is_the_volumes_and_never_above_what_was_shared() {
    let fixture = Fixture::new();
    let (keeper, copy) = fixture.pair();
    let readings = Cell::new(0u64);
    // A lot more came free than this run shared: other programs did that.
    let free = || Some(readings.replace(u64::MAX / 2));
    let plan = [planned(&keeper, &copy)];
    let report = fixture.run_with(&plan, &FakeVolume::new(), &NoOpenFiles, None, &free);
    assert_eq!(report.bytes_freed_now, Some(report.bytes_shared()));
    assert!(report.bytes_shared() > 0);

    // A snapshot holds the blocks: free space does not move.
    let second = fixture.file("Downloads/second.mov", 1);
    let plan = [planned(&keeper, &second)];
    let still = || Some(1_000);
    let report = fixture.run_with(&plan, &FakeVolume::new(), &NoOpenFiles, None, &still);
    assert_eq!(*outcome(&report), ShareOutcome::Shared);
    assert_eq!(report.bytes_freed_now, Some(0));
}

#[cfg(target_os = "macos")]
mod apfs {
    use std::process::Command;

    use super::*;
    use crate::clean::freed_size::{sharing_of, Sharing};
    use crate::clean::open_files::ProcessOpenFiles;

    fn tool(program: &str, args: &[&str], path: &Path) {
        let status = Command::new(program).args(args).arg(path).status().unwrap();
        assert!(status.success(), "{program} {args:?}");
    }

    fn opened(path: &Path) -> File {
        File::open(path).unwrap()
    }

    #[test]
    fn a_real_clone_shares_the_blocks_and_keeps_every_piece_of_metadata() {
        use std::os::macos::fs::MetadataExt as _;
        let fixture = Fixture::new();
        let (keeper, copy) = fixture.pair();
        tool("/usr/bin/xattr", &["-w", "tiny.keeper", "keeper"], &keeper);
        tool("/usr/bin/xattr", &["-w", "tiny.copy", "copy"], &copy);
        tool(
            "/usr/bin/xattr",
            &[
                "-w",
                "com.apple.quarantine",
                "0083;00000000;Safari;00000000-0000-0000-0000-000000000000",
            ],
            &copy,
        );
        tool("/bin/chmod", &["+a", "everyone allow read"], &copy);
        tool("/usr/bin/chflags", &["hidden"], &copy);
        let before = fs::metadata(&copy).unwrap();
        let (names, access) = {
            let file = opened(&copy);
            (
                system::attributes(&file).unwrap(),
                system::access_list(&file).unwrap(),
            )
        };
        let added = system::date_added(&opened(&copy)).unwrap();
        assert!(access.is_some());
        // Date Added must be the copy's, not the moment of the clone.
        std::thread::sleep(Duration::from_millis(1100));

        let plan = [planned(&keeper, &copy)];
        let open_files = ProcessOpenFiles::new();
        let report = fixture.run_with(&plan, &SystemVolume, &open_files, None, &|| None);
        assert_eq!(*outcome(&report), ShareOutcome::Shared, "{report:?}");
        assert!(report.bytes_shared() >= SIZE as u64);

        let after = fs::metadata(&copy).unwrap();
        assert_ne!(after.ino(), before.ino());
        assert_eq!(after.modified().unwrap(), before.modified().unwrap());
        assert_eq!(after.created().unwrap(), before.created().unwrap());
        assert_eq!(after.mode(), before.mode());
        assert_eq!(after.st_flags(), before.st_flags());
        let file = opened(&copy);
        assert_eq!(system::attributes(&file).unwrap(), names);
        assert_eq!(system::access_list(&file).unwrap(), access);
        let now = system::date_added(&file).unwrap();
        assert_eq!(now.tv_sec, added.tv_sec);
        assert_eq!(fs::read(&copy).unwrap(), bytes(1));
        assert!(matches!(
            sharing_of(&copy),
            Sharing::Clone { members: 2, .. }
        ));

        // An edit to one leaves the other alone.
        fs::write(&copy, b"edited").unwrap();
        assert_eq!(fs::read(&keeper).unwrap(), bytes(1));
    }

    /// Some macOS versions rewrite a quarantine in every copyfile(3) call:
    /// all the calls together must keep it, on a read-only file too.
    #[test]
    fn a_quarantine_survives_every_step_word_for_word() {
        for mode in [0o640, 0o444] {
            let fixture = Fixture::new();
            let (from, to) = fixture.pair();
            tool(
                "/usr/bin/xattr",
                &["-w", "com.apple.quarantine", "0083;00000000;Safari;"],
                &from,
            );
            set_mode(&from, mode).unwrap();
            let to = File::options().read(true).write(true).open(&to).unwrap();
            SystemVolume.copy_metadata(&opened(&from), &to).unwrap();
            let kept = system::attributes(&to).unwrap();
            assert_eq!(kept, system::attributes(&opened(&from)).unwrap());
            assert_eq!(to.metadata().unwrap().mode() & 0o777, mode);
        }
    }

    /// The same without waiting for a macOS that rewrites one.
    #[test]
    fn a_changed_attribute_is_written_again_and_the_mode_stays() {
        let fixture = Fixture::new();
        let (from, to) = fixture.pair();
        let mark = |value: &str, path: &Path| {
            tool(
                "/usr/bin/xattr",
                &["-w", "com.apple.quarantine", value],
                path,
            );
        };
        mark("0083;00000000;Safari;", &from);
        mark("0083;6b2e41a1;;", &to);
        let file = File::options().read(true).write(true).open(&to).unwrap();
        set_mode(&to, 0o444).unwrap();
        system::restore_attributes(&opened(&from), &file).unwrap();
        assert_eq!(
            system::attributes(&file).unwrap(),
            system::attributes(&opened(&from)).unwrap()
        );
        assert_eq!(fs::metadata(&to).unwrap().mode() & 0o777, 0o444);
    }

    #[test]
    fn locked_denied_and_special_files_are_refused() {
        let refused = |prepare: &dyn Fn(&Path, &Path)| {
            let fixture = Fixture::new();
            let (keeper, copy) = fixture.pair();
            prepare(&keeper, &copy);
            let was = inode(&copy);
            let report = fixture.run(&[planned(&keeper, &copy)], &SystemVolume);
            let _ = Command::new("/usr/bin/chflags")
                .arg("nouchg")
                .args([&keeper, &copy])
                .status();
            let _ = Command::new("/bin/chmod")
                .arg("-N")
                .args([&keeper, &copy])
                .status();
            assert_untouched(&fixture, &copy, was);
            outcome(&report).clone()
        };
        let locked = ShareOutcome::Skipped(ShareSkip::Locked);
        assert_eq!(
            refused(&|_, copy| tool("/usr/bin/chflags", &["uchg"], copy)),
            locked
        );
        assert_eq!(
            refused(&|keeper, _| tool("/usr/bin/chflags", &["uchg"], keeper)),
            ShareOutcome::Skipped(ShareSkip::Keeper(Box::new(ShareSkip::Locked)))
        );
        assert_eq!(
            refused(&|_, copy| tool("/bin/chmod", &["+a", "everyone deny delete"], copy)),
            locked
        );
        assert_eq!(
            refused(&|_, copy| fs::write(copy.join("..namedfork/rsrc"), b"fork").unwrap()),
            ShareOutcome::Skipped(ShareSkip::SpecialStorage)
        );
        assert_eq!(
            refused(&|_, copy| {
                tool(
                    "/usr/bin/xattr",
                    &["-w", "com.apple.fileprovider.test", "1"],
                    copy.parent().unwrap(),
                )
            }),
            ShareOutcome::Skipped(ShareSkip::Cloud)
        );
    }

    /// The holder list must find the old file under its temporary name, or
    /// an app's later save would go to a deleted file.
    #[test]
    fn a_process_that_opened_the_copy_before_the_swap_keeps_its_file() {
        let fixture = Fixture::new();
        let (keeper, copy) = fixture.pair();
        let was = inode(&copy);
        let child = RefCell::new(None);
        let volume = FakeVolume::before(Step::Swap, || {
            let held = Command::new("/bin/sleep")
                .arg("30")
                .stdin(opened(&copy))
                .spawn()?;
            *child.borrow_mut() = Some(held);
            Ok(())
        });
        let open_files = ProcessOpenFiles::new();
        let plan = [planned(&keeper, &copy)];
        let report = fixture.run_with(&plan, &volume, &open_files, None, &|| None);
        if let Some(mut child) = child.borrow_mut().take() {
            let _ = child.kill();
            let _ = child.wait();
        }
        assert!(
            matches!(
                outcome(&report),
                ShareOutcome::Skipped(ShareSkip::Check(SkipReason::InUse { .. }))
            ),
            "{report:?}"
        );
        assert_untouched(&fixture, &copy, was);
    }
}
