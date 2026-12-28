//! The group loop of `execute`, with an observer called after each group.
//! `execute` is this loop with an observer that never stops it.

use std::collections::HashSet;
use std::ops::ControlFlow;
use std::path::PathBuf;

use crate::engine_error;
use crate::error::Result;

use super::super::discover::CategoryGroup;
use super::super::protection_store::ProtectionStore;
use super::super::types::{CleanAction, CleanItem, ExecReport};
use super::{
    execute_group, policy_failure, reviewed_items, run_order, GroupRun, ReviewExclusion, Routes,
    RunSoFar,
};

/// What one group did, handed to `execute_observed`'s observer right after
/// the group ran: the paths it removed, the removals it requested, the
/// paths it kept or failed with their reasons, and the app that kept it.
#[derive(Debug, Clone)]
pub struct GroupOutcome {
    pub category_id: String,
    pub report: ExecReport,
    /// The engine stopped inside this group with this error, which the run
    /// then returns. What the group did before it stopped is not in `report`,
    /// so the group may be partly done.
    pub stopped: Option<String>,
}

/// The result of `execute_observed`: every group's report merged, and the
/// categories a `Break` left unrun, in `run_order`. A group that did not run
/// is neither removed nor failed.
#[derive(Debug, Default, Clone)]
pub struct ObservedRun {
    pub report: ExecReport,
    pub not_run: Vec<String>,
}

/// `execute_observed` against `store` and `routes`, so tests can hold its
/// lock and fake every removal.
pub(super) fn execute_observed_in(
    store: &ProtectionStore,
    groups: &[&CategoryGroup],
    action: CleanAction,
    excluded_paths: &HashSet<PathBuf>,
    routes: &Routes<'_>,
    on_group: &mut dyn FnMut(&GroupOutcome) -> ControlFlow<()>,
) -> Result<ObservedRun> {
    let lease = store.lease().map_err(|e| {
        engine_error!(
            "cannot read the kept paths saved by the TinySift app, so nothing was cleaned: {e}"
        )
    })?;
    let mut run = ObservedRun::default();
    let so_far = RunSoFar::default();
    let unchanged = || {
        if so_far.rules_lost.get() {
            return Err(engine_error!(
                "kept paths changed or unavailable; run stopped"
            ));
        }
        lease.ensure_unchanged().map_err(|e| {
            so_far.rules_lost.set(true);
            engine_error!("kept paths changed or unavailable: {e}")
        })
    };
    let review = ReviewExclusion::new(excluded_paths);
    let groups = run_order(groups);
    let handed: Vec<&CleanItem> = groups
        .iter()
        .flat_map(|group| &group.items)
        .filter(|item| !review.keeps(&item.path))
        .collect();
    for (index, group) in groups.iter().enumerate() {
        let mut report = ExecReport::default();
        let provider = routes
            .providers
            .iter()
            .find(|p| p.id() == group.id)
            .map(|provider| provider.as_ref());
        let ran = match unchanged() {
            Err(error) => {
                report.merge(policy_failure(&group.items, &error));
                Ok(())
            }
            Ok(()) => {
                let items = reviewed_items(
                    &group.items,
                    &review,
                    lease.snapshot(),
                    provider,
                    &mut report,
                );
                let group_run = GroupRun {
                    items: &items,
                    seen: &group.seen,
                    handed: &handed,
                    action,
                    so_far: &so_far,
                };
                match (items.is_empty(), provider) {
                    (true, _) => Ok(()),
                    (false, None) => Err(engine_error!("no provider for {}", group.id)),
                    (false, Some(provider)) => {
                        execute_group(provider, &group_run, routes, &lease, &unchanged)
                            .map(|done| report.merge(done))
                    }
                }
            }
        };
        if let Err(error) = ran {
            // The observer hears which group stopped before the run returns the error.
            let _ = on_group(&GroupOutcome {
                category_id: group.id.clone(),
                report,
                stopped: Some(error.to_string()),
            });
            return Err(error);
        }
        let outcome = GroupOutcome {
            category_id: group.id.clone(),
            report,
            stopped: None,
        };
        let flow = on_group(&outcome);
        run.report.merge(outcome.report);
        if flow.is_break() {
            run.not_run = groups[index + 1..].iter().map(|g| g.id.clone()).collect();
            break;
        }
    }
    Ok(run)
}

#[cfg(test)]
mod tests;
