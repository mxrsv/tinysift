//! `sift clean`'s executor: paths go through the desktop's checked executor
//! ([`execute_checked`]), a tool category through its provider's `execute`.
//!
//! Translates the user-facing `CleanAction` into provider-specific
//! `ExecAction`s:
//! - `CleanAction::Trash` → `ExecAction::Trash` for every provider.
//!   Trash provider rejects this; we therefore refuse `Trash` whenever a
//!   `trash` group is in the plan (the user must pick Hard delete instead).
//! - `CleanAction::HardDelete` → `ExecAction::EmptyTrash` for the Trash
//!   provider, `ExecAction::HardDelete` for everyone else.

use std::cell::Cell;
use std::collections::HashSet;
use std::ops::ControlFlow;
use std::path::{Path, PathBuf};

use crate::engine_error;
use crate::error::Result;

use crate::options::CleanOptions as CleanOpts;

use super::checked_execute::{
    ancestors_are_real_dirs, execute_checked, ExecContext, ItemOutcome, StopReason,
};
use super::discover::{CategoryGroup, SeenAtScan};
use super::elevated_delete::{ElevatedDelete, ElevatedError};
use super::finder_trash::{FinderTrash, Trash, TrashError};
use super::freed_size::SharedBlocks;
use super::fs_safe::{Delete, SafeDelete};
use super::open_files::{OpenFiles, ProcessOpenFiles};
use super::process::{AppProbe, RunnerProbe};
use super::protection::{Matcher, PolicySnapshot};
use super::protection_store::{ProtectionStore, StoreLease};
use super::providers::{all_providers, trash_in_every_mode, CleanProvider, NEEDS_ADMIN};
use super::trash_plan::{inside_system, trusted_account_home, PlannedItem, Removal};
use super::types::{CleanAction, CleanItem, ExecAction, ExecReport};
use crate::runner::RealRunner;

mod observed;
mod outcome;

use observed::execute_observed_in;
pub use observed::{GroupOutcome, ObservedRun};

const TRASH_ID: &str = "trash";

/// The order a run takes its groups in: the Trash is emptied first, before
/// another category (an AI model under Hard delete) moves something there
/// that must not go for good, and that would make the Trash differ from what
/// the scan listed. The rest keep their order.
fn run_order<'a>(groups: &[&'a CategoryGroup]) -> Vec<&'a CategoryGroup> {
    let mut groups = groups.to_vec();
    groups.sort_by_key(|group| group.id != TRASH_ID);
    groups
}

/// The paths unticked during review, and the rule the executor applies to
/// them: an item is kept when it is one of them, lies inside one, or contains
/// one. Anything that shows the size of a plan must apply the same rule.
pub struct ReviewExclusion<'a> {
    excluded: &'a HashSet<PathBuf>,
    /// Every unticked path and every folder above one.
    ancestors: HashSet<&'a Path>,
}

impl<'a> ReviewExclusion<'a> {
    pub fn new(excluded: &'a HashSet<PathBuf>) -> Self {
        Self {
            excluded,
            ancestors: excluded.iter().flat_map(|path| path.ancestors()).collect(),
        }
    }

    /// The executor keeps `path`: it was unticked, or it overlaps an unticked path.
    pub fn keeps(&self, path: &Path) -> bool {
        self.ancestors.contains(path) || path.ancestors().any(|above| self.excluded.contains(above))
    }

    fn is_unticked(&self, path: &Path) -> bool {
        self.excluded.contains(path)
    }
}

pub fn execute(
    groups: &[&CategoryGroup],
    action: CleanAction,
    excluded_paths: &HashSet<PathBuf>,
    opts: &CleanOpts,
) -> Result<ExecReport> {
    execute_observed(groups, action, excluded_paths, opts, &mut |_| {
        ControlFlow::Continue(())
    })
    .map(|run| run.report)
}

/// `execute`, reporting each group to `on_group` as soon as it ran. The run
/// holds one kept-paths lease for every group; `Break` stops it before the
/// next group, which is then reported in `ObservedRun::not_run`. A group in
/// progress always finishes: nothing is stopped inside one.
pub fn execute_observed(
    groups: &[&CategoryGroup],
    action: CleanAction,
    excluded_paths: &HashSet<PathBuf>,
    opts: &CleanOpts,
    on_group: &mut dyn FnMut(&GroupOutcome) -> ControlFlow<()>,
) -> Result<ObservedRun> {
    let has_trash = groups.iter().any(|g| g.id == TRASH_ID);
    if has_trash && matches!(action, CleanAction::Trash) {
        return Err(engine_error!(
            "trash category requires --hard (cannot 'move trash to trash')"
        ));
    }

    // Always keep rules are saved by the desktop app; unreadable rules stop the run.
    let store =
        ProtectionStore::for_account().map_err(|e| engine_error!("cannot open kept paths: {e}"))?;
    let home = trusted_account_home().map_err(|e| engine_error!("home folder: {e}"))?;
    let providers = all_providers(opts);
    let routes = Routes {
        providers: &providers,
        home: &home,
        probe: &RunnerProbe(&RealRunner),
        open_files: &ProcessOpenFiles::new(),
        // Finder's Put Back knows what `sift` moved.
        trash: &FinderTrash,
        delete: &SafeDelete,
    };
    execute_observed_in(&store, groups, action, excluded_paths, &routes, on_group)
}

/// What a run acts through: the real routes, or test fakes.
pub(crate) struct Routes<'a> {
    pub providers: &'a [Box<dyn CleanProvider>],
    /// The home folder checked paths must share a volume with.
    pub home: &'a Path,
    pub probe: &'a dyn AppProbe,
    pub open_files: &'a dyn OpenFiles,
    pub trash: &'a dyn Trash,
    pub delete: &'a dyn Delete,
}

/// `sift` never deletes as administrator: `execute_group` refuses such a
/// category, and no plan here asks for it.
struct NoElevation;

impl ElevatedDelete for NoElevation {
    fn delete(&self, _: &[&Path]) -> std::result::Result<(), ElevatedError> {
        Err(ElevatedError::Failed(NEEDS_ADMIN.into()))
    }
}

fn policy_failure(items: &[CleanItem], error: &crate::error::Error) -> ExecReport {
    ExecReport {
        failed: items
            .iter()
            .map(|item| (item.path.clone(), error.to_string()))
            .collect(),
        ..ExecReport::default()
    }
}

/// One reviewed group and what the whole run hands over, which its folders
/// may carry along.
struct GroupRun<'a> {
    items: &'a [CleanItem],
    seen: &'a SeenAtScan,
    handed: &'a [&'a CleanItem],
    action: CleanAction,
    so_far: &'a RunSoFar,
}

/// What an earlier group of the run means for the ones after it.
#[derive(Default)]
struct RunSoFar {
    /// The saved rules changed or could not be read again: nothing more goes
    /// in this run.
    rules_lost: Cell<bool>,
    /// Emptying the Trash failed or timed out, so Finder may still be at it
    /// and would take what the run moves there. `execute_checked` holds the
    /// same rule inside one plan.
    emptying_failed: Cell<bool>,
}

fn execute_group(
    provider: &dyn CleanProvider,
    group: &GroupRun<'_>,
    routes: &Routes<'_>,
    lease: &StoreLease<'_>,
    unchanged: &dyn Fn() -> Result<()>,
) -> Result<ExecReport> {
    let action = map_action(group.action, provider.id())?;
    // The CLI never runs sudo, and Finder would ask for the password itself.
    if provider.needs_admin() {
        let reason = format!("kept: {NEEDS_ADMIN}");
        return Ok(ExecReport {
            failed: group
                .items
                .iter()
                .map(|item| (item.path.clone(), reason.clone()))
                .collect(),
            ..ExecReport::default()
        });
    }
    if provider.desktop_trash_paths() || provider.desktop_empties_trash() {
        return Ok(remove_paths(provider, group, action, routes, lease));
    }
    // A tool keeps its batch semantics (for example one Docker prune).
    execute_guarded(
        provider,
        group.items,
        action,
        routes.probe,
        lease.snapshot(),
        unchanged,
    )
}

/// Removes the group's paths through the desktop's checked executor
/// (`execute_checked`), so each is checked against what the scan saw right
/// before it goes.
fn remove_paths(
    provider: &dyn CleanProvider,
    group: &GroupRun<'_>,
    action: ExecAction,
    routes: &Routes<'_>,
    lease: &StoreLease<'_>,
) -> ExecReport {
    let mut report = ExecReport::default();
    let mut plan = Vec::new();
    for item in group.items {
        let covers = carried_along(item, group.handed);
        match removal_of(provider, item, &covers, action, routes.providers) {
            Ok(Removal::MoveToTrash) if group.so_far.emptying_failed.get() => {
                let reason = "kept: the Trash was not emptied cleanly, so nothing is moved into it";
                report.failed.push((item.path.clone(), reason.into()));
            }
            Ok(removal) => plan.push(PlannedItem {
                item: item.clone(),
                fingerprint: group.seen.fingerprints.get(&item.path).cloned(),
                roots: group.seen.roots.clone(),
                covers,
                removal,
                size_is_upper_bound: false,
                shared: SharedBlocks::default(),
            }),
            Err(reason) => report.failed.push((item.path.clone(), reason.into())),
        }
    }
    let ran = execute_checked(
        &plan,
        &ExecContext {
            providers: routes.providers,
            home: Some(routes.home),
            probe: routes.probe,
            open_files: routes.open_files,
            trash: routes.trash,
            delete: routes.delete,
            elevated: &NoElevation,
            cancel: None,
            progress: None,
            policy: lease,
        },
    );
    if matches!(
        ran.stopped,
        Some(StopReason::ProtectionChanged | StopReason::ProtectionUnavailable(_))
    ) {
        group.so_far.rules_lost.set(true);
    }
    // A denial means Finder never started emptying.
    if action == ExecAction::EmptyTrash
        && ran.results.iter().any(|result| {
            matches!(&result.outcome, ItemOutcome::Failed { error, .. }
                if !matches!(error, TrashError::AutomationDenied(_)))
        })
    {
        group.so_far.emptying_failed.set(true);
    }
    report.merge(outcome::exec_report(ran));
    report
}

/// The other items of the run at or inside `item`'s path that are still
/// there: removing it takes them too, so their categories' guards must hold.
/// One that cannot be read counts as still there.
fn carried_along(item: &CleanItem, handed: &[&CleanItem]) -> Vec<CleanItem> {
    handed
        .iter()
        .filter(|other| other.path.starts_with(&item.path))
        .filter(|other| other.path != item.path || other.category_id != item.category_id)
        .filter(|other| match std::fs::symlink_metadata(&other.path) {
            Ok(_) => true,
            Err(error) => error.kind() != std::io::ErrorKind::NotFound,
        })
        .map(|other| (*other).clone())
        .collect()
}

/// How `item`, and all it carries along, is removed for `action`. Hard
/// delete moves what goes to the Trash in every mode there instead, and is
/// refused with the reason when only the Trash may take part of it.
fn removal_of(
    provider: &dyn CleanProvider,
    item: &CleanItem,
    covers: &[CleanItem],
    action: ExecAction,
    providers: &[Box<dyn CleanProvider>],
) -> std::result::Result<Removal, &'static str> {
    match action {
        ExecAction::Trash => return Ok(Removal::MoveToTrash),
        ExecAction::EmptyTrash => return Ok(Removal::EmptyTrash),
        ExecAction::HardDelete => {}
    }
    let refusal = provider.hard_delete_refusal(item).or_else(|| {
        covers.iter().find_map(|cover| {
            let owner = providers.iter().find(|p| p.id() == cover.category_id)?;
            owner.hard_delete_refusal(cover)
        })
    });
    if let Some(reason) = refusal {
        return Err(reason);
    }
    let mut taken = std::iter::once(item).chain(covers);
    Ok(match taken.any(|i| trash_in_every_mode(&i.category_id)) {
        true => Removal::MoveToTrash,
        false => Removal::HardDelete,
    })
}

fn reviewed_items(
    items: &[CleanItem],
    review: &ReviewExclusion<'_>,
    policy: &PolicySnapshot,
    provider: Option<&dyn CleanProvider>,
    report: &mut ExecReport,
) -> Vec<CleanItem> {
    let matcher = Matcher::new();
    items
        .iter()
        .filter(|item| !review.is_unticked(&item.path))
        .filter(|item| {
            let reason = if review.keeps(&item.path) {
                "kept: overlaps a path excluded during review"
            } else {
                if provider.is_some_and(|provider| {
                    provider.owns_tool_id(&item.path) && item.category_id == provider.id()
                }) {
                    return true;
                }
                let evaluation = policy.evaluate(&matcher, &item.path);
                if evaluation.allows_move() {
                    return true;
                }
                if evaluation.blocks.is_empty() {
                    "kept: cannot confirm that no Always keep rule covers it"
                } else {
                    "kept: an Always keep rule in the TinySift app covers it"
                }
            };
            report.failed.push((item.path.clone(), reason.into()));
            false
        })
        .cloned()
        .collect()
}

fn execute_guarded(
    provider: &dyn CleanProvider,
    items: &[CleanItem],
    action: ExecAction,
    probe: &dyn AppProbe,
    policy: &PolicySnapshot,
    unchanged: &dyn Fn() -> Result<()>,
) -> Result<ExecReport> {
    if let Err(error) = unchanged() {
        return Ok(policy_failure(items, &error));
    }
    let mut report = ExecReport::default();
    let allowed: Vec<_> = items
        .iter()
        .filter(|item| {
            match check_item(provider, item, probe).and_then(|()| {
                if provider.owns_tool_id(&item.path) {
                    return keeps_tool_paths(provider, policy);
                }
                if policy.evaluate(&Matcher::new(), &item.path).allows_move() {
                    Ok(())
                } else {
                    Err("an Always keep rule covers this path, or protection is uncertain".into())
                }
            }) {
                Ok(()) => true,
                Err(reason) => {
                    report
                        .failed
                        .push((item.path.clone(), format!("kept: {reason}")));
                    false
                }
            }
        })
        .cloned()
        .collect();
    if !allowed.is_empty() {
        if let Err(error) = unchanged() {
            report.merge(policy_failure(&allowed, &error));
            return Ok(report);
        }
        report.merge(provider.execute(&allowed, action)?);
    }
    Ok(report)
}

/// An "Always keep" rule on, inside or above a path the tool deletes holds
/// the whole tool run, as in the app: its item names no path to check.
fn keeps_tool_paths(
    provider: &dyn CleanProvider,
    policy: &PolicySnapshot,
) -> std::result::Result<(), String> {
    if policy.rules.is_empty() {
        return Ok(());
    }
    let matcher = Matcher::new();
    let touched = provider.tool_touches()?;
    match touched
        .iter()
        .find(|path| !policy.evaluate(&matcher, path).allows_move())
    {
        Some(path) => Err(format!(
            "an Always keep rule covers {}, which its tool cleans",
            path.display()
        )),
        None => Ok(()),
    }
}

/// The checks before a tool runs; paths have `checked_execute::validate`.
fn check_item(
    provider: &dyn CleanProvider,
    item: &CleanItem,
    probe: &dyn AppProbe,
) -> std::result::Result<(), String> {
    if item.category_id != provider.id() {
        return Err("item belongs to another provider".into());
    }
    if inside_system(&item.path) {
        return Err("inside /System".into());
    }
    for app in provider.item_apps(&item.path) {
        match probe.probe(&app) {
            Ok(false) => {}
            Ok(true) => return Err(format!("{app} is running")),
            Err(error) => return Err(format!("running-app check for {app} failed: {error}")),
        }
    }
    provider.check_item(&item.path)?;
    if !item.path.is_absolute() {
        if !provider.owns_tool_id(&item.path) {
            return Err("unrecognized relative tool identifier".into());
        }
    } else if !ancestors_are_real_dirs(&item.path)
        || std::fs::symlink_metadata(&item.path).is_ok_and(|m| m.file_type().is_symlink())
    {
        return Err("symlinked or unreadable path ancestors".into());
    }
    Ok(())
}

/// Map a UI action to per-provider `ExecAction`. Visible to tests.
pub fn map_action(action: CleanAction, provider_id: &str) -> Result<ExecAction> {
    match action {
        CleanAction::Trash => {
            if provider_id == TRASH_ID {
                Err(engine_error!("trash provider rejects Trash action"))
            } else {
                Ok(ExecAction::Trash)
            }
        }
        CleanAction::HardDelete => {
            if provider_id == TRASH_ID {
                Ok(ExecAction::EmptyTrash)
            } else {
                Ok(ExecAction::HardDelete)
            }
        }
        CleanAction::DryRun | CleanAction::Cancel => Err(engine_error!(
            "DryRun/Cancel must be handled before execute()"
        )),
    }
}

#[cfg(test)]
mod tests;
