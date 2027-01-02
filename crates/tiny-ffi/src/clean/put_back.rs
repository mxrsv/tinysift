//! Put Back over FFI: what each cleanup of this session left in the Trash, and
//! the write that returns it. Swift names a run and its items by ID, never by
//! path; core ([`put_back`](tiny_core::clean::put_back)) decides and moves.

use std::collections::BTreeSet;
use std::time::{SystemTime, UNIX_EPOCH};

use tiny_core::clean::checked_execute::CheckedExecReport;
use tiny_core::clean::process::{AppProbe, RunnerProbe};
use tiny_core::clean::providers::{all_providers_with, CleanProvider};
use tiny_core::clean::put_back::store::{KeptItem, KeptRun, PutBackStore, KEPT_FOR};
use tiny_core::clean::put_back::{in_trash, put_back, InTrash, PutBackOutcome};
use tiny_core::clean::trash_plan::PlannedItem;
use tiny_core::clean::undo::UndoOutcome;
use tiny_core::options::CleanOptions;

use super::{app_runner, CleanState};
use crate::{FfiError, TinySession};

/// How many runs a session remembers, its own and the listed ones of earlier
/// sessions (`PutBackStore` keeps up to 200); the oldest goes first.
const KEPT_RUNS: usize = 250;

/// The moves of one run, in memory until the session ends or `KEPT_RUNS`
/// later ones.
#[derive(Clone)]
pub(super) struct StoredRun {
    pub(super) kept: KeptRun,
    /// Smart Clean's own: listed among the past cleans, and kept on disk when
    /// the app asked for that.
    listed: bool,
}

/// Where an item of a run is now.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiPutBackState {
    InTrash,
    /// TinySift put it back.
    PutBack,
    /// Emptied, renamed or taken out of the Trash by hand.
    Gone,
    /// Something else has its name in the Trash, or it changed there.
    Replaced,
    /// macOS did not let TinySift look in the Trash: never read as gone.
    Unreadable,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPutBackItem {
    pub item_id: String,
    pub category_id: String,
    /// Where it was, and where it goes back to.
    pub path: String,
    /// Discovery-time size, as the run's report gives it.
    pub size_bytes: u64,
    pub state: FfiPutBackState,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPutBackRun {
    pub run_id: String,
    /// When the run ended, in seconds since 1970.
    pub at: u64,
    /// What it moved to the Trash, in the order it moved.
    pub items: Vec<FfiPutBackItem>,
}

/// How one item ended. Whatever it says but `PutBack`, both places are as
/// they were.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiPutBackOutcome {
    PutBack,
    /// Something exists at the original path now; it was left alone.
    OriginalExists,
    /// The folder it was in is gone, or is a link now.
    FolderMissing,
    /// The Trash no longer holds it.
    NotInTrash,
    /// Something else has its name in the Trash, or it changed there.
    Replaced,
    /// This app is open; the item can go back once it quits.
    AppRunning {
        app: String,
    },
    /// macOS refused to read the Trash or to write the folder.
    NoPermission {
        detail: String,
    },
    Failed {
        detail: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPutBackResult {
    pub item_id: String,
    pub outcome: FfiPutBackOutcome,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPutBackReport {
    /// One entry per item asked for, in the run's order.
    pub results: Vec<FfiPutBackResult>,
    /// The run as it is now.
    pub run: FfiPutBackRun,
}

#[uniffi::export]
impl TinySession {
    /// Whether Smart Clean's runs are also kept on disk, for 30 days
    /// ([`PutBackStore`]). Off until the app asks for it. On drops what the
    /// file no longer needs; off empties it, for every TinySift of the
    /// account, so the app says it only when the person turned it off.
    pub fn clean_keep_put_back(&self, on: bool) {
        self.clean_state().keeps_put_back = on;
        if let Some(store) = self.put_back_store() {
            // A file that takes no writes shows no list either.
            let _ = match on {
                true => store.prune(SystemTime::now()),
                false => store.clear(),
            };
        }
    }

    /// Smart Clean's runs of the last 30 days that may still have something
    /// in the Trash, newest first: this session's, and the kept ones of
    /// earlier sessions. A file that cannot be read adds none. Read-only,
    /// outside the gate.
    pub fn clean_put_back_runs(&self) -> Vec<FfiPutBackRun> {
        let now = SystemTime::now();
        let mut runs: Vec<KeptRun> = self
            .put_back_store()
            .and_then(|store| store.runs(now).ok())
            .unwrap_or_default();
        for run in &self.clean_state().put_back {
            // This session's own word on a run wins: it knows what went back.
            runs.retain(|kept| kept.id != run.kept.id);
            let old = now
                .duration_since(run.kept.at)
                .is_ok_and(|age| age > KEPT_FOR);
            if run.listed && !old {
                runs.push(run.kept.clone());
            }
        }
        runs.sort_by_key(|run| std::cmp::Reverse(run.at));
        let may_be_there = |item: &FfiPutBackItem| {
            !matches!(item.state, FfiPutBackState::PutBack | FfiPutBackState::Gone)
        };
        runs.into_iter()
            .filter_map(|kept| {
                let run = run_now(kept.clone());
                let listed = run.items.iter().any(may_be_there);
                // Held from here on: the file forgets what leaves the Trash,
                // and a list on screen still has to say what became of it.
                listed.then(|| self.adopt(StoredRun { kept, listed: true }))?;
                Some(run)
            })
            .collect()
    }

    /// What a run (`FfiRemovalReport.put_back_run`) moved to the Trash, each
    /// item looked for there now. `None` for a run this session does not
    /// know. Read-only, outside the gate.
    pub fn clean_put_back_run(&self, run_id: String) -> Option<FfiPutBackRun> {
        self.stored_run(&run_id).map(|run| run_now(run.kept))
    }

    /// Puts items of a run back where they were. Nothing is replaced and no
    /// folder is created; an item that cannot go back stays in the Trash, says
    /// why and never stops the others. An unknown run or item refuses the
    /// whole call with nothing moved.
    pub fn clean_put_back(
        &self,
        run_id: String,
        item_ids: Vec<String>,
    ) -> Result<FfiPutBackReport, FfiError> {
        let runner = app_runner();
        let providers = all_providers_with(&CleanOptions::default(), runner.clone());
        let probe = RunnerProbe(runner.as_ref());
        self.put_back_with(&run_id, &item_ids, &providers, &probe)
    }
}

impl TinySession {
    /// `clean_put_back` with injected providers and probe (the test seam).
    pub(super) fn put_back_with(
        &self,
        run_id: &str,
        item_ids: &[String],
        providers: &[Box<dyn CleanProvider>],
        probe: &dyn AppProbe,
    ) -> Result<FfiPutBackReport, FfiError> {
        let _gate = self.begin()?;
        let unknown = |detail: &str| FfiError::InvalidInput {
            detail: detail.into(),
        };
        let mut run = self
            .stored_run(run_id)
            .ok_or_else(|| unknown("no such cleanup to put back from"))?;
        let mut asked: BTreeSet<&str> = item_ids.iter().map(String::as_str).collect();
        let items: Vec<KeptItem> = run
            .kept
            .items
            .clone()
            .into_iter()
            .filter(|item| asked.remove(item.id.as_str()))
            .collect();
        if !asked.is_empty() {
            return Err(unknown("an item is not one this cleanup moved"));
        }
        self.adopt(run.clone());
        let mut results = Vec::with_capacity(items.len());
        let mut back = Vec::new();
        for item in items {
            // One at a time, each remembered at once: the list never offers
            // again what already went back.
            let outcome = match item.put_back {
                true => FfiPutBackOutcome::PutBack,
                false => put_back(std::slice::from_ref(&item.trashed), providers, probe)
                    .remove(0)
                    .into(),
            };
            if outcome == FfiPutBackOutcome::PutBack {
                self.remember_put_back(run_id, &item.id);
                back.push(item.id.clone());
            }
            results.push(FfiPutBackResult {
                item_id: item.id,
                outcome,
            });
        }
        if let Some(store) = self.put_back_store() {
            // Once for all of them; an item the file still names reads as gone
            // from the Trash.
            let _ = store.forget(run_id, &back, SystemTime::now());
        }
        // From this call's own copy: a list read meanwhile may have pushed the
        // run out of the session, and what moved is always reported.
        for item in &mut run.kept.items {
            item.put_back |= back.contains(&item.id);
        }
        Ok(FfiPutBackReport {
            results,
            run: run_now(run.kept),
        })
    }

    /// Keeps what a run left in the Trash. Returns the run's ID, or `None`
    /// when there is nothing to put back. `listed`: the run is Smart Clean's
    /// own.
    pub(super) fn remember_moves(
        &self,
        listed: bool,
        items: &[(String, PlannedItem)],
        executed: &CheckedExecReport,
    ) -> Option<String> {
        let moved: Vec<KeptItem> = items
            .iter()
            .zip(&executed.results)
            .filter_map(|((id, _), result)| {
                Some(KeptItem {
                    id: id.clone(),
                    category_id: result.item.category_id.clone(),
                    size: result.item.size,
                    trashed: result.trashed.clone()?,
                    put_back: false,
                })
            })
            .collect();
        if moved.is_empty() {
            // The run may have emptied the Trash: the file forgets with it.
            let keeps = self.clean_state().keeps_put_back;
            if let Some(store) = keeps.then(|| self.put_back_store()).flatten() {
                let _ = store.prune(SystemTime::now());
            }
            return None;
        }
        let at = SystemTime::now();
        let since = at.duration_since(UNIX_EPOCH).unwrap_or_default();
        let (kept, keeps) = {
            let mut state = self.clean_state();
            let kept = KeptRun {
                // Unique among every run on this Mac, other sessions' too.
                id: format!(
                    "b{:x}-{}-{}",
                    since.as_nanos(),
                    std::process::id(),
                    state.next_id()
                ),
                at,
                items: moved,
            };
            state.remember(StoredRun {
                kept: kept.clone(),
                listed,
            });
            (kept, listed && state.keeps_put_back)
        };
        if let Some(store) = keeps.then(|| self.put_back_store()).flatten() {
            // The clean is done and reported whatever happens here (a full
            // disk, a file that takes no writes); without the file this
            // session still puts the items back.
            let _ = store.add(&kept, at);
            // Turned off meanwhile: this run must not be the one that stays.
            if !self.clean_state().keeps_put_back {
                let _ = store.clear();
            }
        }
        Some(kept.id)
    }

    fn put_back_store(&self) -> Option<PutBackStore> {
        let home = self.clean_home().ok()?;
        Some(match self.clean_state().protection_dir.clone() {
            Some(dir) => PutBackStore::at(dir.with_file_name("put-back.json"), &home),
            None if cfg!(test) => return None,
            None => PutBackStore::for_home(&home),
        })
    }

    /// A run of this session, or a kept one of an earlier session.
    fn stored_run(&self, run_id: &str) -> Option<StoredRun> {
        let own = |run: &&StoredRun| run.kept.id == run_id;
        if let Some(run) = self.clean_state().put_back.iter().find(own) {
            return Some(run.clone());
        }
        let runs = self.put_back_store()?.runs(SystemTime::now()).ok()?;
        let kept = runs.into_iter().find(|run| run.id == run_id)?;
        Some(StoredRun { kept, listed: true })
    }

    /// Holds an earlier session's run in this one, so its rows can say what
    /// became of them after the file has forgotten it.
    fn adopt(&self, run: StoredRun) {
        let mut state = self.clean_state();
        if !state.put_back.iter().any(|own| own.kept.id == run.kept.id) {
            // Before this session's own: it is older, and goes first, but not
            // while the caller is about to use it.
            state.put_back.insert(0, run);
            if state.put_back.len() > KEPT_RUNS {
                state.put_back.remove(1);
            }
        }
    }

    fn remember_put_back(&self, run_id: &str, item_id: &str) {
        let mut state = self.clean_state();
        let run = state.put_back.iter_mut().find(|run| run.kept.id == run_id);
        for item in run.into_iter().flat_map(|run| &mut run.kept.items) {
            item.put_back |= item.id == item_id;
        }
    }
}

impl CleanState {
    fn remember(&mut self, run: StoredRun) {
        self.put_back.push(run);
        let extra = self.put_back.len().saturating_sub(KEPT_RUNS);
        self.put_back.drain(..extra);
    }
}

fn run_now(run: KeptRun) -> FfiPutBackRun {
    let at = run.at.duration_since(UNIX_EPOCH).unwrap_or_default();
    FfiPutBackRun {
        run_id: run.id,
        at: at.as_secs(),
        items: run.items.into_iter().map(item_now).collect(),
    }
}

fn item_now(item: KeptItem) -> FfiPutBackItem {
    let state = match item.put_back {
        true => FfiPutBackState::PutBack,
        false => match in_trash(&item.trashed) {
            InTrash::Yes => FfiPutBackState::InTrash,
            InTrash::No => FfiPutBackState::Gone,
            InTrash::Replaced => FfiPutBackState::Replaced,
            InTrash::Unreadable => FfiPutBackState::Unreadable,
        },
    };
    FfiPutBackItem {
        item_id: item.id,
        category_id: item.category_id,
        path: item.trashed.moved.original.to_string_lossy().into_owned(),
        size_bytes: item.size,
        state,
    }
}

impl From<PutBackOutcome> for FfiPutBackOutcome {
    fn from(outcome: PutBackOutcome) -> Self {
        match outcome {
            PutBackOutcome::AppRunning(app) => Self::AppRunning { app },
            PutBackOutcome::AppCheckFailed(detail) => Self::Failed { detail },
            PutBackOutcome::Moved(moved) => match moved {
                UndoOutcome::Restored => Self::PutBack,
                UndoOutcome::OriginalExists => Self::OriginalExists,
                UndoOutcome::FolderMissing => Self::FolderMissing,
                UndoOutcome::NotInTrash | UndoOutcome::UnknownLocation => Self::NotInTrash,
                UndoOutcome::Replaced => Self::Replaced,
                UndoOutcome::NoPermission(detail) => Self::NoPermission { detail },
                UndoOutcome::Failed(detail) => Self::Failed { detail },
            },
        }
    }
}
