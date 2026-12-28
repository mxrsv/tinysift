//! Put Back over FFI: what each cleanup of this session left in the Trash, and
//! the write that returns it. Swift names a run and its items by ID, never by
//! path; core ([`put_back`](tiny_core::clean::put_back)) decides and moves.

use std::collections::BTreeSet;
use std::time::{SystemTime, UNIX_EPOCH};

use tiny_core::clean::checked_execute::CheckedExecReport;
use tiny_core::clean::process::{AppProbe, RunnerProbe};
use tiny_core::clean::put_back::{in_trash, put_back, InTrash, PutBackOutcome, TrashedItem};
use tiny_core::clean::trash_plan::PlannedItem;
use tiny_core::clean::types::CleanItem;
use tiny_core::clean::undo::UndoOutcome;

use super::app_runner;
use crate::{FfiError, TinySession};

/// How many runs a session remembers; the oldest goes first.
const KEPT_RUNS: usize = 50;

/// The moves of one run, kept until the session ends or `KEPT_RUNS` later ones.
#[derive(Clone)]
pub(super) struct StoredRun {
    pub(super) id: String,
    at: SystemTime,
    pub(super) items: Vec<StoredItem>,
}

#[derive(Clone)]
pub(super) struct StoredItem {
    /// The candidate ID it was cleaned under: unique within its run.
    id: String,
    item: CleanItem,
    pub(super) trashed: TrashedItem,
    put_back: bool,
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
    /// What a run (`FfiRemovalReport.put_back_run`) moved to the Trash, each
    /// item looked for there now. `None` for a run this session does not
    /// know. Read-only, outside the gate.
    pub fn clean_put_back_run(&self, run_id: String) -> Option<FfiPutBackRun> {
        self.stored_run(&run_id).map(|run| run.now())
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
        self.put_back_with(&run_id, &item_ids, &RunnerProbe(runner.as_ref()))
    }
}

impl TinySession {
    /// `clean_put_back` with an injected probe (the test seam).
    pub(super) fn put_back_with(
        &self,
        run_id: &str,
        item_ids: &[String],
        probe: &dyn AppProbe,
    ) -> Result<FfiPutBackReport, FfiError> {
        let _gate = self.begin()?;
        let unknown = |detail: &str| FfiError::InvalidInput {
            detail: detail.into(),
        };
        let run = self
            .stored_run(run_id)
            .ok_or_else(|| unknown("no such cleanup to put back from"))?;
        let mut asked: BTreeSet<&str> = item_ids.iter().map(String::as_str).collect();
        let items: Vec<StoredItem> = run
            .items
            .into_iter()
            .filter(|item| asked.remove(item.id.as_str()))
            .collect();
        if !asked.is_empty() {
            return Err(unknown("an item is not one this cleanup moved"));
        }
        let mut results = Vec::with_capacity(items.len());
        for item in items {
            // One at a time, each remembered at once: the list never offers
            // again what already went back.
            let outcome = match item.put_back {
                true => FfiPutBackOutcome::PutBack,
                false => put_back(std::slice::from_ref(&item.trashed), probe)
                    .remove(0)
                    .into(),
            };
            if outcome == FfiPutBackOutcome::PutBack {
                self.remember_put_back(run_id, &item.id);
            }
            results.push(FfiPutBackResult {
                item_id: item.id,
                outcome,
            });
        }
        let run = self
            .clean_put_back_run(run_id.into())
            .ok_or_else(|| unknown("no such cleanup to put back from"))?;
        Ok(FfiPutBackReport { results, run })
    }

    /// Keeps what a run left in the Trash. Returns the run's ID, or `None`
    /// when there is nothing to put back.
    pub(super) fn remember_moves(
        &self,
        items: &[(String, PlannedItem)],
        executed: &CheckedExecReport,
    ) -> Option<String> {
        let moved: Vec<StoredItem> = items
            .iter()
            .zip(&executed.results)
            .filter_map(|((id, _), result)| {
                Some(StoredItem {
                    id: id.clone(),
                    item: result.item.clone(),
                    trashed: result.trashed.clone()?,
                    put_back: false,
                })
            })
            .collect();
        if moved.is_empty() {
            return None;
        }
        let mut state = self.clean_state();
        let id = format!("b{}", state.next_id());
        state.put_back.push(StoredRun {
            id: id.clone(),
            at: SystemTime::now(),
            items: moved,
        });
        let extra = state.put_back.len().saturating_sub(KEPT_RUNS);
        state.put_back.drain(..extra);
        Some(id)
    }

    fn stored_run(&self, run_id: &str) -> Option<StoredRun> {
        let state = self.clean_state();
        state.put_back.iter().find(|run| run.id == run_id).cloned()
    }

    fn remember_put_back(&self, run_id: &str, item_id: &str) {
        let mut state = self.clean_state();
        let run = state.put_back.iter_mut().find(|run| run.id == run_id);
        for item in run.into_iter().flat_map(|run| &mut run.items) {
            item.put_back |= item.id == item_id;
        }
    }
}

impl StoredRun {
    fn now(self) -> FfiPutBackRun {
        let at = self.at.duration_since(UNIX_EPOCH).unwrap_or_default();
        FfiPutBackRun {
            run_id: self.id,
            at: at.as_secs(),
            items: self.items.into_iter().map(StoredItem::now).collect(),
        }
    }
}

impl StoredItem {
    fn now(self) -> FfiPutBackItem {
        let state = match self.put_back {
            true => FfiPutBackState::PutBack,
            false => match in_trash(&self.trashed) {
                InTrash::Yes => FfiPutBackState::InTrash,
                InTrash::No => FfiPutBackState::Gone,
                InTrash::Replaced => FfiPutBackState::Replaced,
                InTrash::Unreadable => FfiPutBackState::Unreadable,
            },
        };
        FfiPutBackItem {
            item_id: self.id,
            category_id: self.item.category_id,
            path: self.item.path.to_string_lossy().into_owned(),
            size_bytes: self.item.size,
            state,
        }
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
