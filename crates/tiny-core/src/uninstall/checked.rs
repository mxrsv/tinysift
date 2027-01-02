//! Checked uninstall: the app bundle and its reviewed leftovers are
//! revalidated immediately before each removal.
//!
//! Counterpart of [`execute_checked`](crate::clean::checked_execute::execute_checked)
//! for uninstall. Execution never takes a path from the caller: it takes the
//! [`CheckedPlan`] built at discovery plus a set of item indexes. There is no
//! retry or replay. The desktop wrapper only moves to Trash; the CLI may
//! supply a permanent-deletion sink under the same guards.

use std::collections::BTreeSet;
use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use super::{ItemKind, Ownership, Plan, NAMED_KEPT_REASON};
use crate::clean::checked_execute::{
    ancestors_are_real_dirs, home_device, policy_unchanged, protection_skip, ItemOutcome,
    SkipReason, StopReason as CleanStop,
};
use crate::clean::finder_trash::{Trash, TrashError};
use crate::clean::fs_safe::{Delete, PathFingerprint};
use crate::clean::open_files::OpenFiles;
use crate::clean::process::AppProbe;
use crate::clean::protection_store::StoreLease;
use crate::clean::trash_plan::protected_reason;
use crate::progress::ProgressCallback;
use crate::uninstall::Consent;

mod leftovers;

pub use leftovers::{execute_checked_leftovers, CheckedLeftovers, LeftoversContext, StillGone};

/// Progress operation name.
const OPERATION: &str = "uninstall";

/// One item as discovery saw it, with the container it must stay inside.
#[derive(Debug, Clone)]
pub struct CheckedItem {
    path: PathBuf,
    size: u64,
    kind: ItemKind,
    ownership: Ownership,
    /// Taken at discovery with `symlink_metadata`. An item that could not
    /// be read then keeps the reason and is skipped at execution.
    fingerprint: Result<PathFingerprint, SkipReason>,
    /// The path must lie strictly inside this folder: the installed-app root
    /// for the bundle, `<home>/Library` for a leftover.
    container: PathBuf,
}

impl CheckedItem {
    pub fn path(&self) -> &Path {
        &self.path
    }
    pub fn size(&self) -> u64 {
        self.size
    }
    pub fn kind(&self) -> ItemKind {
        self.kind
    }
    pub fn ownership(&self) -> &Ownership {
        &self.ownership
    }
}

/// What execution is allowed to act on. Items are addressed by their index.
#[derive(Debug, Clone)]
pub struct CheckedPlan {
    /// The app's process name (`CFBundleExecutable`), read at discovery.
    /// `None` makes every run refuse: the running-app check cannot be named.
    executable: Option<String>,
    target: CheckedItem,
    items: Vec<CheckedItem>,
}

impl CheckedPlan {
    /// The process name a running copy is matched by, if it is known.
    pub fn executable(&self) -> Option<&str> {
        self.executable.as_deref()
    }

    pub fn items(&self) -> &[CheckedItem] {
        &self.items
    }

    /// Whether the app runs (`App::running`), or `None` when its process name
    /// could not be read.
    pub fn app_running(&self, probe: &dyn AppProbe) -> Option<Result<bool, String>> {
        self.app().map(|app| app.running(probe))
    }

    fn app(&self) -> Option<App<'_>> {
        Some(App {
            name: self.executable.as_deref()?,
            bundle: &self.target.path,
        })
    }
}

/// The app a running-app check asks about.
#[derive(Clone, Copy)]
struct App<'p> {
    /// `CFBundleExecutable`, named in a refusal.
    name: &'p str,
    bundle: &'p Path,
}

impl App<'_> {
    /// A process whose executable lies inside the bundle (the app, or a
    /// helper it ships under another name), else a process with the app's
    /// name (a copy started from elsewhere). Unknown is an error, never "not
    /// running".
    fn running(self, probe: &dyn AppProbe) -> Result<bool, String> {
        Ok(probe.probe_bundle(self.bundle)? || probe.probe(self.name)?)
    }
}

/// A run that was refused before anything moved.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum UninstallRefusal {
    #[error("{0}")]
    Blocked(String),
    #[error("cannot read {path}: {error}")]
    Unreadable { path: PathBuf, error: String },
    #[error("the plan is inconsistent: {0}")]
    InconsistentPlan(String),
    #[error("nothing is selected")]
    NothingSelected,
    #[error("item {0} is not in the plan")]
    UnknownItem(usize),
    #[error("item {index} cannot be removed: {reason}")]
    NotSelectable { index: usize, reason: String },
    #[error("the app's process name is unknown, so a running copy cannot be ruled out")]
    ExecutableUnknown,
    #[error("{0} is running")]
    AppRunning(String),
    /// A program that is not the app uses a selected folder found by name.
    #[error("{holder} is using {path}")]
    FolderInUse { path: PathBuf, holder: String },
    #[error("running-app check for {name} failed: {error}")]
    AppCheckFailed { name: String, error: String },
}

/// Freezes `plan` for execution. `executable` is the app's process name, read
/// by the caller with `read_bundle_executable` (an unreadable one is `None`).
/// `applications_root` is the installed-app folder the bundle must sit in.
/// Every plan item keeps its index; a leftover that cannot be read now is
/// skipped at execution, never guessed at. Build only from a `Plan` core
/// built at discovery, never from client input.
pub fn build_checked_plan(
    plan: &Plan,
    home: &Path,
    applications_root: &Path,
    executable: Option<String>,
) -> Result<CheckedPlan, UninstallRefusal> {
    if let Some(reason) = &plan.blocked {
        return Err(UninstallRefusal::Blocked(reason.clone()));
    }
    ensure_consistent(plan)?;
    let library = home.join("Library");
    let mut items = Vec::new();
    for item in &plan.items {
        let container = match item.kind {
            ItemKind::AppBundle => applications_root,
            ItemKind::Leftover => library.as_path(),
        };
        let fingerprint = match item.kind {
            ItemKind::AppBundle => match fs::symlink_metadata(&item.path) {
                Ok(meta) => Ok(PathFingerprint::of(&meta)),
                Err(error) => {
                    return Err(UninstallRefusal::Unreadable {
                        path: item.path.clone(),
                        error: error.to_string(),
                    })
                }
            },
            ItemKind::Leftover => leftover_fingerprint(&item.path),
        };
        items.push(CheckedItem {
            path: item.path.clone(),
            size: item.size,
            kind: item.kind,
            ownership: item.ownership.clone(),
            fingerprint,
            container: container.to_path_buf(),
        });
    }
    let executable = executable
        .map(|name| name.trim().to_string())
        .filter(|name| !name.is_empty() && !name.contains(['/', '\0']));
    let target = CheckedItem {
        path: plan.app.path.clone(),
        size: plan.app.size,
        kind: ItemKind::AppBundle,
        ownership: Ownership::AppBundle,
        container: applications_root.to_path_buf(),
        fingerprint: fs::symlink_metadata(&plan.app.path)
            .map(|meta| PathFingerprint::of(&meta))
            .map_err(|error| SkipReason::SafetyCheckFailed(error.to_string())),
    };
    Ok(CheckedPlan {
        executable,
        target,
        items,
    })
}

/// A leftover's identity now, or why it will be skipped.
fn leftover_fingerprint(path: &Path) -> Result<PathFingerprint, SkipReason> {
    match fs::symlink_metadata(path) {
        Ok(meta) => Ok(PathFingerprint::of(&meta)),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Err(SkipReason::Missing),
        Err(error) => Err(SkipReason::SafetyCheckFailed(error.to_string())),
    }
}

/// One bundle at most, and `AppBundle` ownership exactly on bundle items.
fn ensure_consistent(plan: &Plan) -> Result<(), UninstallRefusal> {
    let bundles = plan
        .items
        .iter()
        .filter(|i| i.kind == ItemKind::AppBundle)
        .count();
    let mismatch = plan
        .items
        .iter()
        .any(|i| (i.kind == ItemKind::AppBundle) != (i.ownership == Ownership::AppBundle));
    match (bundles > 1, mismatch) {
        (true, _) => Err(UninstallRefusal::InconsistentPlan(
            "more than one app bundle".into(),
        )),
        (_, true) => Err(UninstallRefusal::InconsistentPlan(
            "an item's kind and ownership disagree".into(),
        )),
        _ => Ok(()),
    }
}

/// Everything execution needs besides the plan and the selection.
pub struct UninstallContext<'a> {
    /// The home folder (`trash_plan::trusted_home` in the app).
    pub home: &'a Path,
    pub probe: &'a dyn AppProbe,
    pub trash: &'a dyn Trash,
    /// Which running program uses a folder that was found by name.
    pub open_files: &'a dyn OpenFiles,
    pub cancel: Option<&'a AtomicBool>,
    pub progress: ProgressCallback<'a>,
    /// The saved "always keep" rules, locked for the whole run.
    pub policy: &'a StoreLease<'a>,
}

impl UninstallContext<'_> {
    fn is_cancelled(&self) -> bool {
        self.cancel.is_some_and(|flag| flag.load(Ordering::Acquire))
    }
}

/// Why the run stopped before its last item.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StopReason {
    Cancelled,
    AutomationDenied,
    /// The saved rules differ from what this run started with.
    ProtectionChanged,
    /// The saved rules could not be read again.
    ProtectionUnavailable(String),
    /// The app started after the run began.
    AppRunning(String),
    /// The running-app check failed mid-run, so acting would be a guess.
    AppCheckFailed(String),
}

impl From<CleanStop> for StopReason {
    fn from(stop: CleanStop) -> Self {
        match stop {
            // Uninstall never deletes as administrator.
            CleanStop::Cancelled | CleanStop::AuthenticationCancelled => Self::Cancelled,
            CleanStop::AutomationDenied => Self::AutomationDenied,
            CleanStop::ProtectionChanged => Self::ProtectionChanged,
            CleanStop::ProtectionUnavailable(why) => Self::ProtectionUnavailable(why),
        }
    }
}

#[derive(Debug, Clone)]
pub struct ItemResult {
    /// Index into [`CheckedPlan::items`].
    pub index: usize,
    pub path: PathBuf,
    pub kind: ItemKind,
    pub size: u64,
    pub outcome: ItemOutcome,
}

#[derive(Debug, Clone, Default)]
pub struct UninstallReport {
    /// One entry per selected item, in execution order (bundle first).
    pub results: Vec<ItemResult>,
    pub stopped: Option<StopReason>,
}

impl UninstallReport {
    pub fn moved_count(&self) -> usize {
        self.results
            .iter()
            .filter(|r| r.outcome == ItemOutcome::MovedToTrash)
            .count()
    }

    /// Sizes measured at discovery of the items moved to Trash. Moving to
    /// Trash frees no space until Trash is emptied.
    pub fn bytes_moved_to_trash(&self) -> u64 {
        self.results
            .iter()
            .filter(|r| r.outcome == ItemOutcome::MovedToTrash)
            .fold(0, |sum, r| sum.saturating_add(r.size))
    }
}

/// Moves the selected items to Trash, the bundle first so that a failed bundle
/// move stops the run before any leftover is lost. Refuses (and moves nothing)
/// when the selection names a report-only or uncertain item, the app's process
/// name is unknown, the app is running, or a program uses a selected folder
/// found by name. Stops on cancellation, an Automation
/// denial, a change in the saved rules or the app starting.
pub fn execute_checked_uninstall(
    plan: &CheckedPlan,
    selection: &BTreeSet<usize>,
    ctx: &UninstallContext<'_>,
) -> Result<UninstallReport, UninstallRefusal> {
    execute_checked_uninstall_action(plan, selection, ctx, None)
}

/// Chooses Trash or a supplied permanent sink under the common guards.
/// The sink runs only after consent and validation; no fallback is tried.
pub fn execute_checked_uninstall_action(
    plan: &CheckedPlan,
    selection: &BTreeSet<usize>,
    ctx: &UninstallContext<'_>,
    delete: Option<&dyn Delete>,
) -> Result<UninstallReport, UninstallRefusal> {
    execute_selected(plan, selection, ctx, delete, Route::Desktop)
}

/// Preserve the CLI's stop-on-first-failure contract without changing the
/// desktop's per-item continuation behavior.
pub(super) fn execute_cli_uninstall(
    plan: &CheckedPlan,
    selection: &BTreeSet<usize>,
    ctx: &UninstallContext<'_>,
    delete: Option<&dyn Delete>,
) -> Result<UninstallReport, UninstallRefusal> {
    execute_selected(plan, selection, ctx, delete, Route::Cli)
}

/// Whose rules a run follows.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Route {
    /// The review: each item was picked by itself, and one that fails leaves
    /// the others to go on.
    Desktop,
    /// The command: one answer for every item, and it stops at a failure.
    Cli,
}

impl Route {
    fn consent(self) -> Consent {
        match self {
            Self::Desktop => Consent::PerItem,
            Self::Cli => Consent::Explicit,
        }
    }
}

fn execute_selected(
    plan: &CheckedPlan,
    selection: &BTreeSet<usize>,
    ctx: &UninstallContext<'_>,
    delete: Option<&dyn Delete>,
    route: Route,
) -> Result<UninstallReport, UninstallRefusal> {
    let order = execution_order(plan, selection, route.consent())?;
    let target = (!order
        .iter()
        .any(|&index| plan.items[index].kind == ItemKind::AppBundle))
    .then_some(&plan.target);
    if target.is_some() {
        check_path(&plan.target, ctx.home).map_err(|reason| {
            UninstallRefusal::InconsistentPlan(format!(
                "the app changed or cannot be validated: {reason:?}"
            ))
        })?;
    }
    let app = plan.app().ok_or(UninstallRefusal::ExecutableUnknown)?;
    match app.running(ctx.probe) {
        Ok(false) => {}
        Ok(true) => return Err(UninstallRefusal::AppRunning(app.name.into())),
        Err(error) => {
            return Err(UninstallRefusal::AppCheckFailed {
                name: app.name.into(),
                error,
            })
        }
    }
    // Asked before the bundle goes: without the app, its folder can no longer
    // be reviewed. Asked again right before the folder's own move.
    for item in order.iter().map(|&index| &plan.items[index]) {
        if let Some(holder) = named_holder(item, ctx) {
            return Err(UninstallRefusal::FolderInUse {
                path: item.path.clone(),
                holder,
            });
        }
    }
    let total = order.len() as u64;
    let mut report = UninstallReport::default();
    let mut blocked = false;
    for (position, &index) in order.iter().enumerate() {
        let item = &plan.items[index];
        let outcome = if report.stopped.is_some() || blocked {
            ItemOutcome::NotAttempted
        } else {
            let shown = item.path.to_string_lossy();
            crate::progress::report(
                ctx.progress,
                OPERATION,
                position as u64,
                Some(total),
                &shown,
            );
            act_on(item, app, ctx, &mut report.stopped, delete, target)
        };
        // The CLI stops at any failure/refusal. Both routes keep leftovers
        // when their bundle could not be removed.
        blocked |= (route == Route::Cli || item.kind == ItemKind::AppBundle)
            && !matches!(outcome, ItemOutcome::MovedToTrash | ItemOutcome::Deleted);
        report.results.push(ItemResult {
            index,
            path: item.path.clone(),
            kind: item.kind,
            size: item.size,
            outcome,
        });
    }
    if report.stopped.is_none() {
        crate::progress::report(ctx.progress, OPERATION, total, Some(total), "Done");
    }
    Ok(report)
}

/// The selected indexes, the bundle first and then plan order. Selecting
/// anything `consent` does not cover refuses the whole run.
fn execution_order(
    plan: &CheckedPlan,
    selection: &BTreeSet<usize>,
    consent: Consent,
) -> Result<Vec<usize>, UninstallRefusal> {
    if selection.is_empty() {
        return Err(UninstallRefusal::NothingSelected);
    }
    for &index in selection {
        let item = plan
            .items
            .get(index)
            .ok_or(UninstallRefusal::UnknownItem(index))?;
        if !item.ownership.allows(consent) {
            let reason = match &item.ownership {
                Ownership::ReportOnly { reason } | Ownership::Uncertain { reason } => {
                    reason.clone()
                }
                Ownership::Named => NAMED_KEPT_REASON.into(),
                _ => "not removable".into(),
            };
            return Err(UninstallRefusal::NotSelectable { index, reason });
        }
    }
    let mut order: Vec<usize> = selection.iter().copied().collect();
    order.sort_by_key(|&i| (plan.items[i].kind != ItemKind::AppBundle, i));
    Ok(order)
}

/// Why one item is not moved: skip it and go on, or end the run.
enum Halt {
    Skip(SkipReason),
    Stop(StopReason),
}

impl From<SkipReason> for Halt {
    fn from(reason: SkipReason) -> Self {
        Self::Skip(reason)
    }
}

fn act_on(
    item: &CheckedItem,
    app: App<'_>,
    ctx: &UninstallContext<'_>,
    stopped: &mut Option<StopReason>,
    delete: Option<&dyn Delete>,
    target: Option<&CheckedItem>,
) -> ItemOutcome {
    match check_item(item, app, ctx, target) {
        Ok(()) => {}
        Err(Halt::Skip(reason)) => return ItemOutcome::Skipped(reason),
        Err(Halt::Stop(reason)) => {
            *stopped = Some(reason);
            return ItemOutcome::NotAttempted;
        }
    }
    if let Some(delete) = delete {
        return match delete.delete(&item.path) {
            Ok(()) => ItemOutcome::Deleted,
            Err(error) => ItemOutcome::DeleteFailed {
                detail: error.to_string(),
                source_present: fs::symlink_metadata(&item.path).is_ok(),
            },
        };
    }
    trash_item(item, ctx.trash, stopped)
}

/// Moves one checked item; an Automation denial ends the run.
fn trash_item(
    item: &CheckedItem,
    trash: &dyn Trash,
    stopped: &mut Option<StopReason>,
) -> ItemOutcome {
    match trash.move_to_trash(&item.path) {
        Ok(()) => ItemOutcome::MovedToTrash,
        Err(error) => {
            if matches!(error, TrashError::AutomationDenied(_)) {
                *stopped = Some(StopReason::AutomationDenied);
            }
            ItemOutcome::Failed {
                error,
                source_present: fs::symlink_metadata(&item.path).is_ok(),
            }
        }
    }
}

/// Everything that must hold immediately before `item` moves.
fn check_item(
    item: &CheckedItem,
    app: App<'_>,
    ctx: &UninstallContext<'_>,
    target: Option<&CheckedItem>,
) -> Result<(), Halt> {
    if ctx.is_cancelled() {
        return Err(Halt::Stop(StopReason::Cancelled));
    }
    policy_unchanged(ctx.policy).map_err(|stop| Halt::Stop(stop.into()))?;
    protection_skip(ctx.policy, &item.path)?;
    match app.running(ctx.probe) {
        Ok(false) => {}
        Ok(true) => return Err(Halt::Stop(StopReason::AppRunning(app.name.into()))),
        Err(error) => return Err(Halt::Stop(StopReason::AppCheckFailed(error))),
    }
    if let Some(target) = target {
        check_path(target, ctx.home)?;
    }
    check_path(item, ctx.home)?;
    if let Some(holder) = named_holder(item, ctx) {
        return Err(SkipReason::InUse { holder }.into());
    }
    policy_unchanged(ctx.policy).map_err(|stop| Halt::Stop(stop.into()))?;
    // The rules can change while the slow checks run.
    protection_skip(ctx.policy, &item.path)?;
    if ctx.is_cancelled() {
        return Err(Halt::Stop(StopReason::Cancelled));
    }
    Ok(())
}

/// The program using `item` when it was found by name. Such a folder can hold
/// programs of its own (a tool the app downloaded), which the running-app
/// check does not see: it asks about the bundle and the app's process name.
/// The other leftovers keep to that check.
fn named_holder(item: &CheckedItem, ctx: &UninstallContext<'_>) -> Option<String> {
    (item.ownership == Ownership::Named)
        .then(|| ctx.open_files.holder_inside(&item.path))
        .flatten()
}

/// The path checks, kept together so they sit right before the move.
fn check_path(item: &CheckedItem, home: &Path) -> Result<(), SkipReason> {
    check_file(&item.path, &item.fingerprint, &item.container, home)
}

/// `path` is still what `fingerprint` was taken of, strictly inside
/// `container` with no link on the way, and on the home folder's volume.
pub(crate) fn check_file(
    path: &Path,
    fingerprint: &Result<PathFingerprint, SkipReason>,
    container: &Path,
    home: &Path,
) -> Result<(), SkipReason> {
    let meta = fs::symlink_metadata(path).map_err(|e| match e.kind() {
        io::ErrorKind::NotFound => SkipReason::Missing,
        _ => SkipReason::SafetyCheckFailed(e.to_string()),
    })?;
    if meta.file_type().is_symlink() {
        return Err(SkipReason::Symlink);
    }
    if fingerprint.as_ref().map_err(Clone::clone)? != &PathFingerprint::of(&meta) {
        return Err(SkipReason::Changed);
    }
    if !ancestors_are_real_dirs(path) || !strictly_inside(path, container) {
        return Err(SkipReason::OutsideRoots);
    }
    if let Some(reason) = protected_reason(path, Some(home), false) {
        return Err(SkipReason::ProtectedPath(reason));
    }
    // Finder may delete permanently on a volume without a Trash, so nothing
    // moves from another volume than the home folder, the bundle included.
    if meta.dev() != home_device(Some(home))? {
        return Err(SkipReason::NotOnHomeVolume);
    }
    Ok(())
}

/// `path` is below `container`, compared one component at a time, and every
/// component after it is a plain name (no `..` or `.`).
fn strictly_inside(path: &Path, container: &Path) -> bool {
    path.strip_prefix(container).is_ok_and(|rest| {
        rest.components().next().is_some()
            && rest.components().all(|c| matches!(c, Component::Normal(_)))
    })
}

#[cfg(test)]
mod tests;
