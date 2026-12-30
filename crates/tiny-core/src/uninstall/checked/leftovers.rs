//! Checked move of what gone apps left behind: apps no longer on this Mac, as
//! [`find_gone_apps`](crate::uninstall::find_gone_apps) lists them.
//!
//! There is no bundle to ask about, so a run asks for a new scan
//! ([`LeftoversContext::still_gone`]): an app that is back, was used, or whose
//! items are no longer exactly the ones listed keeps everything. The path, rule
//! and volume checks are the uninstall's own. Trash only: no permanent route.

use std::collections::BTreeSet;
use std::ops::Range;
use std::rc::Rc;

use super::*;
use crate::uninstall::{GoneApp, LeftoverClass, PresentApps};

/// The apps of one listing with every item they left, frozen when listed.
#[derive(Debug, Clone, Default)]
pub struct CheckedLeftovers {
    items: Vec<CheckedItem>,
    apps: Vec<LeftoverApp>,
}

#[derive(Debug, Clone)]
struct LeftoverApp {
    bundle_id: String,
    last_changed: i64,
    items: Range<usize>,
}

impl CheckedLeftovers {
    /// Takes each item's identity now. Build it right after the scan that
    /// found `apps`, never from client input.
    pub fn freeze(apps: &[GoneApp], home: &Path) -> Self {
        let library = home.join("Library");
        let mut plan = Self::default();
        for app in apps {
            let first = plan.items.len();
            plan.items.extend(app.items.iter().map(|item| CheckedItem {
                path: item.path.clone(),
                size: item.size,
                kind: ItemKind::Leftover,
                ownership: Ownership::Owned {
                    class: LeftoverClass::DataRisk,
                },
                fingerprint: leftover_fingerprint(&item.path),
                container: library.clone(),
            }));
            plan.apps.push(LeftoverApp {
                bundle_id: app.bundle_id.clone(),
                last_changed: app.last_changed,
                items: first..plan.items.len(),
            });
        }
        plan
    }

    /// Every app's items; [`ItemResult::index`] counts through them.
    pub fn items(&self) -> &[CheckedItem] {
        &self.items
    }

    /// The items of the app at `index` in the listing.
    pub fn items_of(&self, index: usize) -> Option<&[CheckedItem]> {
        Some(&self.items[self.apps.get(index)?.items.clone()])
    }
}

/// What a scan made for a run found.
#[derive(Debug, Default)]
pub struct StillGone {
    pub apps: Vec<GoneApp>,
    pub present: PresentApps,
}

/// Everything a run needs besides the listing and the selection.
pub struct LeftoversContext<'a> {
    pub home: &'a Path,
    pub trash: &'a dyn Trash,
    /// A scan made during this run, asked for before every item: the caller
    /// makes it again once it is old, since Finder can hold one item for
    /// minutes. An error ends the run.
    pub still_gone: &'a dyn Fn() -> Result<Rc<StillGone>, StopReason>,
    pub open_files: &'a dyn OpenFiles,
    pub cancel: Option<&'a AtomicBool>,
    pub progress: ProgressCallback<'a>,
    /// The saved "always keep" rules, locked for the whole run.
    pub policy: &'a StoreLease<'a>,
}

/// Moves everything the selected apps left to Trash. `selection` holds places
/// in the frozen listing. An app that the run's own scan sees differently, or
/// that a program uses, keeps all its items; one that comes back halfway keeps
/// the rest. Stops on cancellation, an Automation denial, a change in the saved
/// rules or a scan that fails.
pub fn execute_checked_leftovers(
    plan: &CheckedLeftovers,
    selection: &BTreeSet<usize>,
    ctx: &LeftoversContext<'_>,
) -> Result<UninstallReport, UninstallRefusal> {
    if selection.is_empty() {
        return Err(UninstallRefusal::NothingSelected);
    }
    let apps = selection
        .iter()
        .map(|&index| {
            plan.apps
                .get(index)
                .ok_or(UninstallRefusal::UnknownItem(index))
        })
        .collect::<Result<Vec<_>, _>>()?;
    let total: u64 = apps.iter().map(|app| app.items.len() as u64).sum();
    let mut report = UninstallReport::default();
    for app in apps {
        let items = &plan.items[app.items.clone()];
        let mut kept = None;
        for (index, item) in app.items.clone().zip(items) {
            if report.stopped.is_none() && kept.is_none() {
                match (ctx.still_gone)() {
                    Ok(now) if index == app.items.start => {
                        kept = keeps_everything(app, items, &now.apps, ctx);
                    }
                    // Part of it has moved, so only its return is asked.
                    Ok(now) => {
                        let is_back = now.present.claims(&app.bundle_id)
                            || now.present.has_tool_of(&app.bundle_id)
                            || items.iter().any(|item| now.present.claims_path(&item.path));
                        kept = is_back.then_some(SkipReason::Changed);
                    }
                    Err(stop) => report.stopped = Some(stop),
                }
            }
            let outcome = match &kept {
                _ if report.stopped.is_some() => ItemOutcome::NotAttempted,
                Some(reason) => ItemOutcome::Skipped(reason.clone()),
                None => {
                    crate::progress::report(
                        ctx.progress,
                        OPERATION,
                        report.results.len() as u64,
                        Some(total),
                        &item.path.to_string_lossy(),
                    );
                    match check_leftover(item, ctx) {
                        Ok(()) => trash_item(item, ctx.trash, &mut report.stopped),
                        Err(Halt::Skip(reason)) => {
                            // In use since it was asked: the rest stays with it.
                            if matches!(reason, SkipReason::InUse { .. }) {
                                kept = Some(reason.clone());
                            }
                            ItemOutcome::Skipped(reason)
                        }
                        Err(Halt::Stop(reason)) => {
                            report.stopped = Some(reason);
                            ItemOutcome::NotAttempted
                        }
                    }
                }
            };
            report.results.push(ItemResult {
                index,
                path: item.path.clone(),
                kind: item.kind,
                size: item.size,
                outcome,
            });
        }
    }
    if report.stopped.is_none() {
        crate::progress::report(ctx.progress, OPERATION, total, Some(total), "Done");
    }
    Ok(report)
}

/// Why nothing of `app` may move, asked before its first item does: half an
/// app's files are worth less than all of them.
fn keeps_everything(
    app: &LeftoverApp,
    items: &[CheckedItem],
    still_gone: &[GoneApp],
    ctx: &LeftoversContext<'_>,
) -> Option<SkipReason> {
    let listed: BTreeSet<(&Path, u64)> = items
        .iter()
        .map(|item| (item.path.as_path(), item.size))
        .collect();
    let same = still_gone.iter().any(|now| {
        now.bundle_id == app.bundle_id
            && now.last_changed == app.last_changed
            && now
                .items
                .iter()
                .map(|item| (item.path.as_path(), item.size))
                .collect::<BTreeSet<_>>()
                == listed
    });
    if !same {
        return Some(SkipReason::Changed);
    }
    items
        .iter()
        .find_map(|item| ctx.open_files.holder_inside(&item.path))
        .map(|holder| SkipReason::InUse { holder })
}

/// Everything that must hold right before one item moves, its identity last.
fn check_leftover(item: &CheckedItem, ctx: &LeftoversContext<'_>) -> Result<(), Halt> {
    if let Some(holder) = ctx.open_files.holder_inside(&item.path) {
        return Err(SkipReason::InUse { holder }.into());
    }
    if ctx.cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
        return Err(Halt::Stop(StopReason::Cancelled));
    }
    policy_unchanged(ctx.policy).map_err(|stop| Halt::Stop(stop.into()))?;
    protection_skip(ctx.policy, &item.path)?;
    Ok(check_path(item, ctx.home)?)
}
