//! Session state shared by adapter operations: the operation gate and the
//! cancellation token.
//!
//! The gate has three kinds of claim. A write (anything that moves, deletes,
//! saves a rule or builds a gated preview) holds it alone. A scan holds one
//! [`ScanSlot`]; scans in different slots hold the gate together. Homebrew's
//! own writes (a cask preview, install or update) hold it like a write, except
//! that the scans they cannot disturb run beside them
//! ([`ScanSlot::runs_beside_homebrew`]).

use std::sync::atomic::{AtomicBool, AtomicU16, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use tiny_core::processes::{MachineSampler, PidSampler, Sampler};

use crate::browsers::BrowsersState;
use crate::cask::CaskState;
use crate::clean::CleanState;
use crate::docker::DockerState;
use crate::duplicates::DuplicatesState;
use crate::large_files::LargeFilesState;
use crate::login_items::LoginItemsState;
use crate::uninstall::UninstallState;
use crate::worktrees::WorktreesState;
use crate::FfiError;

/// What a read-only scan covers. One scan per slot at a time; each replaces
/// only its own feature's stored result.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ScanSlot {
    /// `clean_discover` and `clean_discover_in`: Smart Clean's scans.
    Clean,
    /// `clean_discover_page` for the Projects page.
    CleanProjects,
    /// `clean_discover_page` for the Browsers page.
    CleanBrowsers,
    /// `storage_scan`.
    Storage,
    /// `large_files_scan`.
    LargeFiles,
    /// `uninstall_list_apps`.
    Apps,
    /// `cask_catalogue`, `cask_outdated` and `cask_refresh_index`: all run `brew`.
    Casks,
    /// `browsers_scan`.
    Browsers,
    /// `login_items`: the first paint only; `login_item_signatures` takes no slot.
    LoginItems,
    /// `duplicates_scan` and `duplicates_scan_in`.
    Duplicates,
    /// `docker_scan`.
    Docker,
    /// `uninstall_gone_apps`.
    GoneApps,
}

impl ScanSlot {
    const ALL: [Self; 12] = [
        Self::Clean,
        Self::CleanProjects,
        Self::CleanBrowsers,
        Self::Storage,
        Self::LargeFiles,
        Self::Apps,
        Self::Casks,
        Self::Browsers,
        Self::LoginItems,
        Self::Duplicates,
        Self::Docker,
        Self::GoneApps,
    ];

    fn bit(self) -> u16 {
        match self {
            Self::Clean => 1,
            Self::Storage => 1 << 1,
            Self::LargeFiles => 1 << 2,
            Self::Apps => 1 << 3,
            Self::Casks => 1 << 4,
            Self::Browsers => 1 << 5,
            Self::LoginItems => 1 << 6,
            Self::Duplicates => 1 << 7,
            Self::CleanProjects => 1 << 8,
            Self::CleanBrowsers => 1 << 9,
            Self::Docker => 1 << 10,
            Self::GoneApps => 1 << 11,
        }
    }

    /// Whether this scan may run while Homebrew installs or updates apps: it
    /// reads neither the app bundles being replaced nor Homebrew's folders.
    /// One exception: CleanProjects follows the links in Homebrew's `bin` and
    /// the launch jobs, to leave out a folder something installed still needs.
    /// A link missing during an update cannot cost that folder: the Clean reads
    /// them again before it removes anything, and it waits for Homebrew.
    /// Clean sizes Homebrew's cache and runs `brew cleanup --dry-run`; Storage,
    /// Apps, GoneApps and LoginItems read the apps; Casks runs `brew`.
    fn runs_beside_homebrew(self) -> bool {
        match self {
            Self::LargeFiles
            | Self::Duplicates
            | Self::CleanProjects
            | Self::Browsers
            | Self::CleanBrowsers
            | Self::Docker => true,
            Self::Clean
            | Self::Storage
            | Self::Apps
            | Self::Casks
            | Self::LoginItems
            | Self::GoneApps => false,
        }
    }
}

/// The gate's bit for a write. Never set together with a scan bit.
const WRITE: u16 = 1 << 15;

/// The gate's bit for a Homebrew preview or run. Set together only with the
/// bits of scans that [`ScanSlot::runs_beside_homebrew`].
const HOMEBREW: u16 = 1 << 14;

/// One per app session. A write overlaps nothing; scans in different slots
/// overlap each other, and some overlap Homebrew. An overlap that is not
/// allowed is rejected, never queued or merged. Process queries and `process_terminate` bypass the
/// gate, so a scan never holds up Quit.
#[derive(Default, uniffi::Object)]
pub struct TinySession {
    /// `WRITE`, or one bit per held [`ScanSlot`] with or without `HOMEBREW`,
    /// or zero.
    gate: AtomicU16,
    sampler: Mutex<Sampler>,
    pid_sampler: Mutex<PidSampler>,
    listeners_sampler: Mutex<PidSampler>,
    machine: Mutex<MachineSampler>,
    pub(crate) clean: Mutex<CleanState>,
    pub(crate) uninstall: Mutex<UninstallState>,
    pub(crate) large_files: Mutex<LargeFilesState>,
    /// Folders Smart Clean, Large Files and Duplicates leave alone.
    pub(crate) left_out: Mutex<Vec<std::path::PathBuf>>,
    pub(crate) duplicates: Mutex<DuplicatesState>,
    /// The last Docker scan, kept as the consent basis of a removal.
    pub(crate) docker: Mutex<DockerState>,
    pub(crate) cask: Mutex<CaskState>,
    /// The last Browsers scan, kept as the consent basis of a privacy write.
    pub(crate) browsers: Mutex<BrowsersState>,
    /// Agent worktrees' last listing and size cache; read-only work, outside the gate.
    pub(crate) worktrees: Mutex<WorktreesState>,
    /// The last Login Items read and the signature cache.
    pub(crate) login_items: Mutex<LoginItemsState>,
}

#[uniffi::export]
impl TinySession {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self::default())
    }

    /// Whether a write or any scan currently holds the gate.
    pub fn is_busy(&self) -> bool {
        self.gate.load(Ordering::Acquire) != 0
    }
}

impl TinySession {
    /// Claims the gate for a write: `Busy` while another write or any scan
    /// holds it. The returned guard releases it on drop, including while
    /// unwinding from a panic.
    pub fn begin(&self) -> Result<OperationGuard<'_>, FfiError> {
        self.gate
            .compare_exchange(0, WRITE, Ordering::AcqRel, Ordering::Acquire)
            .map_err(|_| FfiError::Busy)?;
        Ok(OperationGuard {
            gate: &self.gate,
            held: WRITE,
        })
    }

    /// Claims the gate for a Homebrew preview, install or update: `Busy` while
    /// a write, another Homebrew claim or a scan that cannot run beside it
    /// holds the gate. Every write is refused while the guard lives.
    pub(crate) fn begin_homebrew(&self) -> Result<OperationGuard<'_>, FfiError> {
        let refused_by = ScanSlot::ALL
            .iter()
            .filter(|slot| !slot.runs_beside_homebrew())
            .fold(WRITE | HOMEBREW, |bits, slot| bits | slot.bit());
        self.claim(HOMEBREW, refused_by)
    }

    /// Claims `slot` for a read-only scan: `Busy` while a write holds the
    /// gate or the same slot is held, or while Homebrew works and this scan
    /// cannot run beside it. Scans in other slots do not refuse it.
    /// The guard releases only this slot, on drop.
    pub(crate) fn begin_scan(&self, slot: ScanSlot) -> Result<OperationGuard<'_>, FfiError> {
        let homebrew = if slot.runs_beside_homebrew() {
            0
        } else {
            HOMEBREW
        };
        self.claim(slot.bit(), WRITE | homebrew | slot.bit())
    }

    /// Adds `bit` to the gate unless a bit of `refused_by` is held.
    fn claim(&self, bit: u16, refused_by: u16) -> Result<OperationGuard<'_>, FfiError> {
        let mut held = self.gate.load(Ordering::Acquire);
        loop {
            if held & refused_by != 0 {
                return Err(FfiError::Busy);
            }
            // Another claim may be taken or released in between.
            match self.gate.compare_exchange_weak(
                held,
                held | bit,
                Ordering::AcqRel,
                Ordering::Acquire,
            ) {
                Ok(_) => break,
                Err(now) => held = now,
            }
        }
        Ok(OperationGuard {
            gate: &self.gate,
            held: bit,
        })
    }

    /// The sampler holds no invariant a panic could break, so a poisoned lock
    /// is recovered rather than failing every later query.
    pub(crate) fn sampler(&self) -> MutexGuard<'_, Sampler> {
        self.sampler.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Separate lock for targeted PID reads so the detail panel never queues
    /// behind a full `process_list` walk.
    pub(crate) fn pid_sampler(&self) -> MutexGuard<'_, PidSampler> {
        self.pid_sampler
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    /// Dedicated PID-set sampler for `process_listeners`, kept apart from both
    /// `sampler` (full process table) and `pid_sampler` (detail panel's followed PIDs).
    pub(crate) fn listeners_sampler(&self) -> MutexGuard<'_, PidSampler> {
        self.listeners_sampler
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    /// The whole-machine sampler, kept apart so its reads never touch process CPU intervals.
    pub(crate) fn machine(&self) -> MutexGuard<'_, MachineSampler> {
        self.machine.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// A held claim on the gate: the write bit, Homebrew's or one scan slot's.
pub struct OperationGuard<'a> {
    gate: &'a AtomicU16,
    held: u16,
}

impl Drop for OperationGuard<'_> {
    fn drop(&mut self) {
        self.gate.fetch_and(!self.held, Ordering::AcqRel);
    }
}

/// Cooperative cancellation shared between Swift and a running operation.
#[derive(Debug, Default, uniffi::Object)]
pub struct CancellationToken {
    cancelled: AtomicBool,
}

#[uniffi::export]
impl CancellationToken {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self::default())
    }

    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Release);
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Acquire)
    }
}

impl CancellationToken {
    /// The flag core operations poll between and inside work units.
    pub(crate) fn flag(&self) -> &AtomicBool {
        &self.cancelled
    }

    /// Checkpoint between work units and before every mutation.
    pub fn check(&self) -> Result<(), FfiError> {
        if self.is_cancelled() {
            Err(FfiError::Cancelled)
        } else {
            Ok(())
        }
    }
}

/// Test hook: panics while holding the gate so Swift tests can prove panics
/// surface as failures and release the gate. Never built into the shipped app.
#[cfg(feature = "test-hooks")]
#[uniffi::export]
pub fn debug_panic(session: Arc<TinySession>) -> Result<(), FfiError> {
    let _gate = session.begin()?;
    panic!("debug_panic test hook");
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::panic::{catch_unwind, AssertUnwindSafe};

    #[test]
    fn overlapping_operation_is_rejected() {
        let session = TinySession::new();
        let first = session.begin().expect("first operation starts");
        assert!(session.is_busy());
        assert!(matches!(session.begin(), Err(FfiError::Busy)));
        drop(first);
        assert!(!session.is_busy());
        assert!(session.begin().is_ok());
    }

    #[test]
    fn scans_in_different_slots_hold_the_gate_together() {
        let session = TinySession::new();
        let held: Vec<_> = ScanSlot::ALL
            .iter()
            .map(|slot| session.begin_scan(*slot).expect("each slot starts"))
            .collect();
        assert!(session.is_busy());
        drop(held);
        assert!(!session.is_busy());
    }

    #[test]
    fn a_slot_refuses_a_second_scan_of_its_own() {
        let session = TinySession::new();
        for slot in ScanSlot::ALL {
            let _held = session.begin_scan(slot).expect("the slot starts");
            assert!(matches!(session.begin_scan(slot), Err(FfiError::Busy)));
        }
    }

    #[test]
    fn a_write_is_refused_while_any_scan_runs() {
        let session = TinySession::new();
        for slot in ScanSlot::ALL {
            let scan = session.begin_scan(slot).expect("the slot starts");
            assert!(matches!(session.begin(), Err(FfiError::Busy)));
            drop(scan);
            assert!(session.begin().is_ok());
        }
    }

    #[test]
    fn every_scan_is_refused_while_a_write_runs() {
        let session = TinySession::new();
        let write = session.begin().expect("the write starts");
        for slot in ScanSlot::ALL {
            assert!(matches!(session.begin_scan(slot), Err(FfiError::Busy)));
        }
        drop(write);
        assert!(!session.is_busy(), "a refused scan leaves nothing held");
        for slot in ScanSlot::ALL {
            assert!(session.begin_scan(slot).is_ok());
        }
    }

    /// The scans that run beside Homebrew, named here so that a slot cannot
    /// join them unnoticed.
    const BESIDE_HOMEBREW: [ScanSlot; 6] = [
        ScanSlot::LargeFiles,
        ScanSlot::Duplicates,
        ScanSlot::CleanProjects,
        ScanSlot::Browsers,
        ScanSlot::CleanBrowsers,
        ScanSlot::Docker,
    ];

    #[test]
    fn homebrew_runs_beside_the_scans_it_cannot_disturb_and_no_other() {
        let session = TinySession::new();
        for slot in ScanSlot::ALL {
            let beside = BESIDE_HOMEBREW.contains(&slot);
            let brew = session.begin_homebrew().expect("homebrew starts");
            assert_eq!(session.begin_scan(slot).is_ok(), beside, "{slot:?} second");
            drop(brew);
            let scan = session.begin_scan(slot).expect("the slot starts");
            assert_eq!(session.begin_homebrew().is_ok(), beside, "{slot:?} first");
            drop(scan);
            assert!(!session.is_busy());
        }
    }

    #[test]
    fn homebrew_refuses_every_write_and_a_second_homebrew() {
        let session = TinySession::new();
        let brew = session.begin_homebrew().expect("homebrew starts");
        assert!(matches!(session.begin(), Err(FfiError::Busy)));
        assert!(matches!(session.begin_homebrew(), Err(FfiError::Busy)));
        let scans: Vec<_> = BESIDE_HOMEBREW
            .iter()
            .map(|slot| session.begin_scan(*slot).expect("runs beside homebrew"))
            .collect();
        assert!(matches!(
            session.begin_scan(ScanSlot::LargeFiles),
            Err(FfiError::Busy)
        ));
        drop(brew);
        assert!(
            matches!(session.begin(), Err(FfiError::Busy)),
            "the scans outlive homebrew and still hold a write up"
        );
        drop(scans);
        let write = session.begin().expect("the gate is free");
        assert!(matches!(session.begin_homebrew(), Err(FfiError::Busy)));
        drop(write);
        assert!(!session.is_busy());
    }

    #[test]
    fn ending_one_scan_leaves_the_others_held() {
        let session = TinySession::new();
        let clean = session.begin_scan(ScanSlot::Clean).expect("clean starts");
        let storage = session
            .begin_scan(ScanSlot::Storage)
            .expect("storage starts");
        drop(clean);
        assert!(session.is_busy());
        assert!(matches!(session.begin(), Err(FfiError::Busy)));
        assert!(matches!(
            session.begin_scan(ScanSlot::Storage),
            Err(FfiError::Busy)
        ));
        assert!(session.begin_scan(ScanSlot::Clean).is_ok());
        drop(storage);
        assert!(!session.is_busy());
        assert!(session.begin().is_ok());
    }

    #[test]
    fn a_scan_slot_is_released_after_panic() {
        let session = TinySession::new();
        let other = session
            .begin_scan(ScanSlot::Storage)
            .expect("storage starts");
        let outcome = catch_unwind(AssertUnwindSafe(|| {
            let _slot = session.begin_scan(ScanSlot::Clean).expect("clean starts");
            panic!("simulated failure mid-scan");
        }));
        assert!(outcome.is_err());
        assert!(session.begin_scan(ScanSlot::Clean).is_ok());
        drop(other);
        assert!(!session.is_busy());
    }

    /// Two threads racing for one slot, and a write racing scans: exactly
    /// the allowed claims succeed, whatever the interleaving.
    #[test]
    fn racing_claims_never_overlap_a_write() {
        use std::sync::atomic::AtomicUsize;
        let session = TinySession::new();
        let writes = AtomicUsize::new(0);
        let scans = AtomicUsize::new(0);
        std::thread::scope(|scope| {
            for index in 0..8 {
                let (session, writes, scans) = (&session, &writes, &scans);
                scope.spawn(move || {
                    for _ in 0..2_000 {
                        if index % 2 == 0 {
                            if let Ok(_gate) = session.begin() {
                                writes.fetch_add(1, Ordering::SeqCst);
                                assert_eq!(scans.load(Ordering::SeqCst), 0);
                                assert_eq!(writes.load(Ordering::SeqCst), 1);
                                writes.fetch_sub(1, Ordering::SeqCst);
                            }
                        } else if let Ok(_gate) =
                            session.begin_scan(ScanSlot::ALL[index % ScanSlot::ALL.len()])
                        {
                            scans.fetch_add(1, Ordering::SeqCst);
                            assert_eq!(writes.load(Ordering::SeqCst), 0);
                            scans.fetch_sub(1, Ordering::SeqCst);
                        }
                    }
                });
            }
        });
        assert!(!session.is_busy());
    }

    #[test]
    fn gate_is_released_after_panic() {
        let session = TinySession::new();
        let outcome = catch_unwind(AssertUnwindSafe(|| {
            let _gate = session.begin().expect("operation starts");
            panic!("simulated failure mid-operation");
        }));
        assert!(outcome.is_err());
        assert!(!session.is_busy());
        assert!(session.begin().is_ok());
    }

    #[test]
    fn cancellation_is_observed_at_checkpoints() {
        let token = CancellationToken::new();
        assert!(token.check().is_ok());
        token.cancel();
        assert!(token.is_cancelled());
        assert!(matches!(token.check(), Err(FfiError::Cancelled)));
    }
}
