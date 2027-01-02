//! Running a preview. A preview built by `clean_preview_with_mode` runs
//! through `clean_remove`, which reports deleted, emptied and moved items
//! apart. `clean_execute` and its report stay as they were for previews
//! that only move to the Trash.

use std::collections::{BTreeSet, HashMap};
use std::path::Path;
use std::sync::Arc;
use std::time::{Instant, SystemTime};

use tiny_core::clean::checked_execute::{
    execute_checked, CheckedExecReport, ExecContext, ItemOutcome,
};
use tiny_core::clean::elevated_delete::{ElevatedDelete, ElevatedError, OsascriptDelete};
use tiny_core::clean::finder_trash::Trash;
use tiny_core::clean::fs_safe::{Delete, SafeDelete};
use tiny_core::clean::native_trash::NativeTrash;
use tiny_core::clean::open_files::{OpenFiles, ProcessOpenFiles};
use tiny_core::clean::process::{AppProbe, RunnerProbe};
use tiny_core::clean::protection::PolicySnapshot;
use tiny_core::clean::providers::{all_providers_with, CleanProvider};
use tiny_core::clean::trash_plan::{can_skip_trash, PlannedItem, Removal};
use tiny_core::options::CleanOptions;

use super::protection::protection_error;
use super::{
    app_runner, unselected_covers, FfiExecReport, FfiItemResult, ProviderFactory, Slot,
    StoredCandidate,
};
use crate::session::CancellationToken;
use crate::{FfiError, ProgressListener, TinySession};

mod report;

use report::removal_report;
pub use report::*;

/// What one run acts through: the real routes, or test fakes.
pub(super) struct Run<'a> {
    providers: ProviderFactory<'a>,
    probe: &'a dyn AppProbe,
    open_files: &'a dyn OpenFiles,
    trash: &'a dyn Trash,
    delete: &'a dyn Delete,
    elevated: &'a dyn ElevatedDelete,
    /// `clean_execute`, whose report cannot show a permanent removal.
    trash_only: bool,
    /// The items `clean_remove_for_good` was asked to delete for good.
    for_good: &'a [String],
}

/// Builds a call's reply from the preview's items, what ran, and the run's
/// name for Put Back (`FfiRemovalReport.put_back_run`).
type ReportOf<R> = fn(&[(String, PlannedItem)], CheckedExecReport, Option<String>) -> R;

#[uniffi::export]
impl TinySession {
    /// Runs a preview: each item is moved to the Trash, deleted for good,
    /// pruned or removed by its category's own tool (bounded, never through
    /// a shell or elevated) or, for the Trash row, emptied, as the preview
    /// said (`FfiPreviewItem.permanent`). Consumed before the first change, so
    /// it never runs twice. Every guard of `clean_execute` applies to every
    /// item. Items deleted as administrator (`FfiPreviewItem.needs_admin`) go
    /// first, in one batch behind one macOS authentication dialog; cancelling
    /// it stops the run with nothing changed (`authentication_cancelled`).
    /// Other permanent removals and tools come next, so emptying the Trash
    /// never takes what this run moves there. Moves go through
    /// `NSFileManager` (`NativeTrash`), never Finder, so they need no
    /// Automation permission; only Empty Trash goes through Finder. A
    /// cancellation stops the run; any other failure, a denied Empty Trash
    /// included, stays with its item.
    pub fn clean_remove(
        &self,
        preview_id: String,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiRemovalReport, FfiError> {
        self.remove_for_real(&preview_id, &[], &token, progress.as_ref())
    }

    /// `clean_remove`, deleting `for_good` for good instead of moving them to
    /// the Trash: the items the confirmation named and the person ticked.
    /// Each must be one this preview marks `can_skip_trash`; any other ID
    /// refuses the whole call with the preview unspent (`InvalidInput`).
    /// Every other item goes as the preview said, and nothing that was in
    /// the Trash before is touched.
    pub fn clean_remove_for_good(
        &self,
        preview_id: String,
        for_good: Vec<String>,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiRemovalReport, FfiError> {
        self.remove_for_real(&preview_id, &for_good, &token, progress.as_ref())
    }
}

impl TinySession {
    /// The one caller of the real routes, the administrator dialog's among
    /// them; tests use `remove_clean`.
    fn remove_for_real(
        &self,
        preview_id: &str,
        for_good: &[String],
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiRemovalReport, FfiError> {
        if cfg!(test) {
            panic!("a test must run `remove_clean` with fake routes");
        }
        let runner = app_runner();
        let probe = RunnerProbe(runner.as_ref());
        let providers = |options: &CleanOptions| all_providers_with(options, runner.clone());
        let run = Run {
            providers: &providers,
            probe: &probe,
            open_files: &ProcessOpenFiles::new(),
            trash: &NativeTrash::default(),
            delete: &SafeDelete,
            elevated: &OsascriptDelete,
            trash_only: false,
            for_good,
        };
        self.run_preview(preview_id, run, token, progress, removal_report)
    }

    /// `clean_remove_for_good` with injected routes (the test seam).
    #[cfg(test)]
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn remove_clean_for_good(
        &self,
        preview_id: &str,
        for_good: &[String],
        providers: ProviderFactory<'_>,
        probe: &dyn AppProbe,
        sinks: &(impl Trash + Delete + ElevatedDelete),
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiRemovalReport, FfiError> {
        let run = Run {
            providers,
            probe,
            open_files: &tiny_core::clean::open_files::NoOpenFiles,
            trash: sinks,
            delete: sinks,
            elevated: sinks,
            trash_only: false,
            for_good,
        };
        self.run_preview(preview_id, run, token, progress, removal_report)
    }

    /// `clean_remove` with injected providers, probe, Trash, deletion and
    /// deletion as administrator (the test seam).
    #[cfg(test)]
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn remove_clean(
        &self,
        preview_id: &str,
        providers: ProviderFactory<'_>,
        probe: &dyn AppProbe,
        trash: &dyn Trash,
        delete: &dyn Delete,
        elevated: &dyn ElevatedDelete,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiRemovalReport, FfiError> {
        self.remove_clean_holding(
            preview_id,
            providers,
            probe,
            &tiny_core::clean::open_files::NoOpenFiles,
            trash,
            delete,
            elevated,
            token,
            progress,
        )
    }

    /// `remove_clean` while running processes hold what `open_files` says;
    /// `remove_clean` itself runs as if nothing were held.
    #[cfg(test)]
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn remove_clean_holding(
        &self,
        preview_id: &str,
        providers: ProviderFactory<'_>,
        probe: &dyn AppProbe,
        open_files: &dyn OpenFiles,
        trash: &dyn Trash,
        delete: &dyn Delete,
        elevated: &dyn ElevatedDelete,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiRemovalReport, FfiError> {
        let run = Run {
            providers,
            probe,
            open_files,
            trash,
            delete,
            elevated,
            trash_only: false,
            for_good: &[],
        };
        self.run_preview(preview_id, run, token, progress, removal_report)
    }

    /// `clean_execute` with injected providers, probe and Trash (the test
    /// seam).
    #[cfg(test)]
    pub(crate) fn execute_clean(
        &self,
        preview_id: &str,
        providers: ProviderFactory<'_>,
        probe: &dyn AppProbe,
        trash: &dyn Trash,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiExecReport, FfiError> {
        self.execute_clean_holding(
            preview_id,
            providers,
            probe,
            &tiny_core::clean::open_files::NoOpenFiles,
            trash,
            token,
            progress,
        )
    }

    /// `execute_clean` while running processes hold what `open_files` says;
    /// `execute_clean` itself runs as if nothing were held.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn execute_clean_holding(
        &self,
        preview_id: &str,
        providers: ProviderFactory<'_>,
        probe: &dyn AppProbe,
        open_files: &dyn OpenFiles,
        trash: &dyn Trash,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiExecReport, FfiError> {
        let run = Run {
            providers,
            probe,
            open_files,
            trash,
            // Never reached: the preview is refused before it is spent.
            delete: &SafeDelete,
            elevated: &NoElevation,
            trash_only: true,
            for_good: &[],
        };
        self.run_preview(preview_id, run, token, progress, exec_report)
    }

    /// Consumes the preview and runs it. The saved rules stay locked until
    /// `report` has built the reply. The lock is taken before the preview is
    /// consumed, so a busy or unreadable store fails without spending the
    /// preview.
    fn run_preview<R>(
        &self,
        preview_id: &str,
        run: Run<'_>,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
        report: ReportOf<R>,
    ) -> Result<R, FfiError> {
        let home = self.clean_home()?;
        let _gate = self.begin()?;
        let store = self.protection_store(&home);
        let policy = store.lease().map_err(protection_error)?;
        self.remember_policy(policy.snapshot())
            .map_err(protection_error)?;
        let own = self.clean_state().scope_of_preview(preview_id) == super::CleanScope::Home;
        let (items, scanned_with) =
            self.consume_preview(preview_id, policy.snapshot(), run.trash_only, run.for_good)?;
        let providers = providers_scanned_with(run.providers, &scanned_with);
        let plan: Vec<PlannedItem> = items.iter().map(|(_, plan)| plan.clone()).collect();
        let on_progress = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        let ctx = ExecContext {
            providers: &providers,
            home: Some(&home),
            probe: run.probe,
            open_files: run.open_files,
            trash: run.trash,
            delete: run.delete,
            elevated: run.elevated,
            cancel: Some(token.flag()),
            progress: Some(&on_progress),
            policy: &policy,
        };
        let executed = execute_checked(&plan, &ctx);
        let put_back = self.remember_moves(own, &items, &executed);
        Ok(report(&items, executed, put_back))
    }

    /// Marks the preview consumed, under the lock, before any mutation, once
    /// the saved rules are exactly the ones it was authorized against. A
    /// changed policy drops the preview unspent.
    fn consume_preview(
        &self,
        preview_id: &str,
        policy: &PolicySnapshot,
        trash_only: bool,
        for_good: &[String],
    ) -> Result<(Vec<(String, PlannedItem)>, ScannedWith), FfiError> {
        let invalid = |detail: &str| FfiError::PreviewInvalid {
            detail: detail.into(),
        };
        let mut state = self.clean_state();
        let scope = state.scope_of_preview(preview_id);
        let Slot {
            discovery,
            preview: stored,
        } = state.slot_mut(scope);
        let discovery = discovery.as_ref();
        let preview = stored
            .as_mut()
            .filter(|p| p.id == preview_id)
            .ok_or_else(|| invalid("unknown or replaced preview"))?;
        if preview.consumed {
            return Err(invalid("preview already used"));
        }
        if trash_only
            && preview
                .items
                .iter()
                .any(|(_, plan)| plan.removal != Removal::MoveToTrash)
        {
            return Err(FfiError::InvalidInput {
                detail: "this preview removes items for good; run it with clean_remove".into(),
            });
        }
        let deletable = |id: &String| {
            preview.items.iter().any(|(item, plan)| {
                item == id && plan.removal == Removal::MoveToTrash && can_skip_trash(plan)
            })
        };
        if !for_good.iter().all(deletable) {
            return Err(FfiError::InvalidInput {
                detail: "an item asked to be deleted for good only goes to the Trash".into(),
            });
        }
        if Instant::now() >= preview.expires_at || SystemTime::now() >= preview.expires_at_wall {
            return Err(invalid("preview expired"));
        }
        let discovery = discovery.ok_or_else(|| invalid("discovery was replaced"))?;
        // A scan replaces the categories it covers and keeps the IDs of the
        // rest, so a preview is stale only when a candidate it selected is
        // gone, or the set of candidates its paths cover changed. Every scan
        // gives the discovery a new ID, so while it is still the one the
        // preview was built on, nothing changed and that check is skipped.
        let rescanned = discovery.id != preview.discovery_id;
        if rescanned
            && preview
                .selected
                .iter()
                .any(|id| !discovery.candidates.contains_key(id))
        {
            return Err(invalid("a category was rescanned; scan again"));
        }
        let by_path = discovery.by_path();
        for (id, plan) in &preview.items {
            let path = &plan.item.path;
            let covered = by_path.covered(id, path);
            let unchanged = !rescanned
                || preview.covered.get(id).is_some_and(|before| {
                    before
                        .iter()
                        .map(String::as_str)
                        .eq(covered.iter().map(|(other, _)| *other))
                });
            if !unchanged {
                return Err(invalid("a category was rescanned; scan again"));
            }
            // Defense in depth for PC-C3: preview already excluded these.
            if !unselected_covers(&covered, path, &preview.selected).is_empty() {
                return Err(invalid("an item would move an unselected item"));
            }
        }
        if preview.policy != *policy {
            *stored = None;
            return Err(FfiError::ProtectionChanged);
        }
        preview.consumed = true;
        // Every candidate an item carries along is gated by its provider
        // too; the check above made the covered IDs current.
        let mut items = std::mem::take(&mut preview.items);
        for (_, plan) in items.iter_mut().filter(|(id, _)| for_good.contains(id)) {
            plan.removal = Removal::DeleteAsAsked;
        }
        let covered = std::mem::take(&mut preview.covered);
        preview.selected.clear();
        let scanned_with = scanned_with(
            items
                .iter()
                .flat_map(|(id, _)| std::iter::once(id).chain(covered[id].iter()))
                .map(|id| &discovery.candidates[id]),
        );
        Ok((items, scanned_with))
    }
}

/// The options the run's categories were scanned with, one entry per
/// distinct value, each with the categories scanned that way.
type ScannedWith = Vec<(CleanOptions, BTreeSet<String>)>;

fn scanned_with<'a>(candidates: impl Iterator<Item = &'a StoredCandidate>) -> ScannedWith {
    let mut groups: ScannedWith = Vec::new();
    // A scan's candidates share one `Arc`, so each is compared by value once.
    // The candidates outlive the loop, so a pointer names one `Arc` throughout.
    let mut by_arc: HashMap<*const CleanOptions, usize> = HashMap::new();
    for candidate in candidates {
        let index = *by_arc
            .entry(Arc::as_ptr(&candidate.options))
            .or_insert_with(|| {
                // The category list only chose what the scan covered; no
                // provider is built from it, so scans that differ only there
                // share one build.
                let options = CleanOptions {
                    category: Vec::new(),
                    ..candidate.options.as_ref().clone()
                };
                groups
                    .iter()
                    .position(|(other, _)| *other == options)
                    .unwrap_or_else(|| {
                        groups.push((options, BTreeSet::new()));
                        groups.len() - 1
                    })
            });
        // The executor looks providers up by the item's category.
        let categories = &mut groups[index].1;
        if !categories.contains(&candidate.item.category_id) {
            categories.insert(candidate.item.category_id.clone());
        }
    }
    groups
}

/// The providers of the run's categories, each built from the options its
/// category was scanned with (`docs/internals/clean.md`): one build per
/// distinct options, cut to the categories scanned with them, so a category
/// is never judged by another scan's options.
fn providers_scanned_with(
    factory: ProviderFactory<'_>,
    scanned_with: &ScannedWith,
) -> Vec<Box<dyn CleanProvider>> {
    scanned_with
        .iter()
        .flat_map(|(options, categories)| {
            factory(options)
                .into_iter()
                .filter(|provider| categories.contains(provider.id()))
        })
        .collect()
}

pub(super) fn exec_report(
    items: &[(String, PlannedItem)],
    executed: CheckedExecReport,
    _put_back: Option<String>,
) -> FfiExecReport {
    let count = |keep: fn(&ItemOutcome) -> bool| executed.count(keep) as u64;
    let summary = FfiExecReport {
        results: Vec::new(),
        bytes_selected: executed.bytes_selected(),
        bytes_moved_to_trash: executed.bytes_moved_to_trash(),
        moved_count: executed.moved_count() as u64,
        failed_count: count(|o| matches!(o, ItemOutcome::Failed { .. })),
        skipped_count: count(|o| matches!(o, ItemOutcome::Skipped(_))),
        not_attempted_count: count(|o| matches!(o, ItemOutcome::NotAttempted)),
        stopped: executed.stopped.clone().map(Into::into),
    };
    let results = items
        .iter()
        .zip(executed.results)
        .map(|((id, _), result)| FfiItemResult {
            candidate_id: id.clone(),
            category_id: result.item.category_id,
            path: crate::lossy(&result.item.path),
            size_bytes: result.item.size,
            outcome: result.outcome.into(),
        })
        .collect();
    FfiExecReport { results, ..summary }
}

/// `clean_execute` refuses a preview that deletes anything as administrator
/// before spending it, so this never runs; it refuses anyway.
struct NoElevation;

impl ElevatedDelete for NoElevation {
    fn delete(&self, _: &[&Path]) -> Result<(), ElevatedError> {
        Err(ElevatedError::Failed(
            "clean_execute never deletes as administrator".into(),
        ))
    }
}
