//! Moving the startup files of removed apps to the Trash, in two steps.
//!
//! The preview freezes the files behind the item IDs Swift names and is used
//! once, like an uninstall preview. The move takes only that preview's ID: core
//! reads everything again under the operation gate and moves a file only when
//! it is the one that was shown and its app is still gone.

use std::time::{Instant, SystemTime};

use tiny_core::clean::finder_trash::Trash;
use tiny_core::clean::native_trash::NativeTrash;
use tiny_core::clean::protection::PolicySnapshot;
use tiny_core::login_items::startup_files::{
    freeze, move_to_trash, MoveContext, StartupFile, StartupFileResult,
};
use tiny_core::login_items::{Env, GuardedFolders, LoginItemsList, SessionList};
use tiny_core::runner::{CommandRunner, RealRunner};

use crate::clean::{protection_error, FfiItemOutcome, FfiStopReason, PREVIEW_TTL};
use crate::session::ScanSlot;
use crate::{lossy, FfiError, TinySession};

/// One file a move would take.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStartupFile {
    /// The Login Items row it belongs to.
    pub id: String,
    /// The removed app's name, else its bundle id.
    pub app: String,
    /// For display; never accepted back.
    pub path: String,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStartupFilesPreview {
    pub preview_id: String,
    /// In the order asked for.
    pub files: Vec<FfiStartupFile>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStartupFileResult {
    pub id: String,
    pub path: String,
    pub outcome: FfiItemOutcome,
    /// It moved, and launchd keeps the job it had loaded, or may, until the
    /// person logs out.
    pub still_loaded: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStartupFilesReport {
    /// One entry per file, in preview order.
    pub results: Vec<FfiStartupFileResult>,
    pub moved_count: u64,
    pub stopped: Option<FfiStopReason>,
}

/// The preview the session holds for one move.
pub(super) struct StoredStartupFiles {
    id: String,
    files: Vec<StartupFile>,
    /// Both clocks, as for an uninstall preview.
    expires_at: Instant,
    expires_at_wall: SystemTime,
    policy: PolicySnapshot,
}

/// What the calls touch besides the session: injected in tests.
struct Seams<'a> {
    runner: &'a dyn CommandRunner,
    list: &'a dyn LoginItemsList,
    trash: &'a dyn Trash,
}

#[uniffi::export]
impl TinySession {
    /// Freezes the startup files behind `ids`, each a row whose `removable` is
    /// true, and replaces the previous preview. `InvalidInput` when one of
    /// them may not be moved now, or none is named.
    pub fn login_items_startup_preview(
        &self,
        ids: Vec<String>,
    ) -> Result<FfiStartupFilesPreview, FfiError> {
        let trash = NativeTrash::default();
        self.startup_preview(
            &ids,
            &Seams {
                runner: &RealRunner,
                list: &SessionList,
                trash: &trash,
            },
        )
    }

    /// Moves a preview's files to the Trash, then has launchd forget the jobs
    /// it had loaded from them. Takes the gate; the preview is spent whatever
    /// comes of it, and nothing is retried. An unknown, used or expired
    /// preview is `PreviewInvalid`, a changed rule set `ProtectionChanged`.
    pub fn login_items_move_startup_files(
        &self,
        preview_id: String,
    ) -> Result<FfiStartupFilesReport, FfiError> {
        let trash = NativeTrash::default();
        self.move_startup_files(
            &preview_id,
            &Seams {
                runner: &RealRunner,
                list: &SessionList,
                trash: &trash,
            },
        )
    }
}

impl TinySession {
    fn startup_preview(
        &self,
        ids: &[String],
        seams: &Seams<'_>,
    ) -> Result<FfiStartupFilesPreview, FfiError> {
        let _gate = self.begin_scan(ScanSlot::LoginItems)?;
        self.login_items_state().startup = None;
        let invalid = |detail: String| FfiError::InvalidInput { detail };
        if ids.is_empty() {
            return Err(invalid("nothing is selected".into()));
        }
        if ids
            .iter()
            .enumerate()
            .any(|(at, id)| ids[..at].contains(id))
        {
            return Err(invalid("an item is selected twice".into()));
        }
        let home = self.clean_home()?;
        let mut env = Env::for_home(&home, seams.runner, seams.list);
        env.guarded = GuardedFolders::for_home(&home);
        let files = freeze(&env, ids).map_err(|error| invalid(error.to_string()))?;
        // Rules are read without the state lock (lock order).
        let policy = self.load_policy()?;
        let mut state = self.login_items_state();
        state.previews += 1;
        let preview = FfiStartupFilesPreview {
            preview_id: format!("s{}", state.previews),
            files: files
                .iter()
                .map(|file| FfiStartupFile {
                    id: file.id.clone(),
                    app: file.app.clone(),
                    path: lossy(&file.path),
                })
                .collect(),
        };
        state.startup = Some(StoredStartupFiles {
            id: preview.preview_id.clone(),
            files,
            expires_at: Instant::now() + PREVIEW_TTL,
            expires_at_wall: SystemTime::now() + PREVIEW_TTL,
            policy,
        });
        Ok(preview)
    }

    /// The saved rules stay locked until the report is built, and the lease is
    /// taken before the preview is spent.
    fn move_startup_files(
        &self,
        preview_id: &str,
        seams: &Seams<'_>,
    ) -> Result<FfiStartupFilesReport, FfiError> {
        let home = self.clean_home()?;
        let _gate = self.begin()?;
        let store = self.protection_store(&home);
        let policy = store.lease().map_err(protection_error)?;
        self.remember_policy(policy.snapshot())
            .map_err(protection_error)?;
        let files = self.spend_startup(preview_id, policy.snapshot())?;
        let mut env = Env::for_home(&home, seams.runner, seams.list);
        env.guarded = GuardedFolders::for_home(&home);
        let ctx = MoveContext {
            home: &home,
            trash: seams.trash,
            policy: &policy,
        };
        let report = move_to_trash(&env, &files, &ctx);
        let results: Vec<FfiStartupFileResult> = report.results.into_iter().map(result).collect();
        Ok(FfiStartupFilesReport {
            moved_count: results
                .iter()
                .filter(|one| one.outcome == FfiItemOutcome::MovedToTrash)
                .count() as u64,
            results,
            stopped: report.stopped.map(Into::into),
        })
    }

    /// Takes the preview out of the session; only another ID leaves it there.
    fn spend_startup(
        &self,
        preview_id: &str,
        policy: &PolicySnapshot,
    ) -> Result<Vec<StartupFile>, FfiError> {
        let invalid = |detail: &str| FfiError::PreviewInvalid {
            detail: detail.into(),
        };
        let stored = self
            .login_items_state()
            .startup
            .take_if(|stored| stored.id == preview_id)
            .ok_or_else(|| invalid("unknown, used or replaced preview"))?;
        if Instant::now() >= stored.expires_at || SystemTime::now() >= stored.expires_at_wall {
            return Err(invalid("preview expired"));
        }
        if stored.policy != *policy {
            return Err(FfiError::ProtectionChanged);
        }
        Ok(stored.files)
    }
}

fn result(result: StartupFileResult) -> FfiStartupFileResult {
    FfiStartupFileResult {
        id: result.id,
        path: lossy(&result.path),
        outcome: result.outcome.into(),
        still_loaded: result.still_loaded,
    }
}

#[cfg(all(test, target_os = "macos"))]
mod tests;
