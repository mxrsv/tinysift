//! Build the active provider list from CLI options and run discovery.
//!
//! Risk gating:
//! - `--category` overrides risk filtering. Naming a category counts as
//!   explicit consent; `--include-*` flags are ignored when `--category` is
//!   set.
//! - Otherwise: Safe by default; `--include-review` adds Review;
//!   `--include-destructive` adds Destructive.

use crate::error::Result;
use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;
use std::sync::{mpsc, Arc};

use super::freed_size::SharedBlocks;
use super::fs_safe::{dir_size_checked, PathFingerprint};
use super::process::{AppProbe, PgrepChecker, ProcessChecker};
use super::providers::project_activity::BUILD_OUTPUT_SAFE_DAYS;
use super::providers::{all_providers, all_providers_with, refusal_needs_access, CleanProvider};
use super::scan_context::{LockedCache, ScanContext, Unreadable};
use super::trash_plan::protected_reason;
use super::types::{CleanItem, RiskLevel};
use crate::options::CleanOptions as CleanOpts;
use crate::progress::ScanPlace;
use crate::runner::CommandRunner;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CategoryGroup {
    pub id: String,
    pub label: String,
    pub risk: RiskLevel,
    pub items: Vec<CleanItem>,
    pub total_size: u64,
    /// What the scan saw of the items on disk. Execution checks each path
    /// against it, so a group without it removes no path.
    #[serde(skip)]
    pub seen: SeenAtScan,
}

/// What a scan saw of one category's items on disk, compared again right
/// before each is removed.
#[derive(Debug, Clone, Default)]
pub struct SeenAtScan {
    /// Each path as it was; a tool's placeholder and a path that could not
    /// be read have none.
    pub fingerprints: HashMap<PathBuf, PathFingerprint>,
    /// Directories discovery listed or walked for the category.
    pub roots: Vec<PathBuf>,
}

impl SeenAtScan {
    /// Reads `items` now. `listing` also remembers when a folder's entries
    /// changed (`PathFingerprint::of_listing`), for the Trash row.
    pub fn of(items: &[CleanItem], roots: Vec<PathBuf>, listing: bool) -> Self {
        let fingerprints = items
            .iter()
            .filter(|item| item.path.is_absolute())
            .filter_map(|item| {
                let meta = std::fs::symlink_metadata(&item.path).ok()?;
                let fingerprint = match listing {
                    true => PathFingerprint::of_listing(&meta),
                    false => PathFingerprint::of(&meta),
                };
                Some((item.path.clone(), fingerprint))
            })
            .collect();
        Self {
            fingerprints,
            roots,
        }
    }
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiscoveryReport {
    pub groups: Vec<CategoryGroup>,
    pub skipped_running: Vec<(String, String)>, // (category_id, app)
}

/// A discovered item plus what its size walk could not read; with
/// `unreadable` set, `item.size` is a lower bound.
#[derive(Debug, Clone)]
pub struct CheckedItem {
    pub item: CleanItem,
    pub unreadable: Option<Unreadable>,
    /// The volume could not tell which blocks other files share, so
    /// `item.size` counts them all: deleting frees at most that.
    pub size_is_upper_bound: bool,
    /// Blocks the item shares with files outside it, which `item.size`
    /// leaves out; several items removed together may free them.
    pub shared: SharedBlocks,
}

/// A cache folder left out because its app runs. It is never a candidate:
/// only a scan after the app quits can offer it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HeldCache {
    pub path: PathBuf,
    /// The process name found running.
    pub process: String,
    /// What the folder held at the scan. The app may still be writing to it.
    /// 0 when the scan did not measure held folders (`CleanOptions::measure_held`).
    pub size: u64,
}

#[derive(Debug, Clone)]
pub enum CategoryOutcome {
    Found {
        items: Vec<CheckedItem>,
        /// Listing/search paths with unreadable entries, outside any item.
        unreadable: Vec<(PathBuf, Unreadable)>,
        /// Directories discovery listed or walked for this category.
        roots: Vec<PathBuf>,
        /// Paths left out, with why: they must never be cleaned (desktop
        /// discovery only, `trash_plan::protected_reason`), or a safety
        /// check could not answer (`ScanContext::note_refused`).
        refused: Vec<(PathBuf, String)>,
        /// Folders left out because their app runs, without the empty ones: a
        /// measured scan leaves out those with no bytes, an unmeasured one
        /// those that list nothing.
        held: Vec<HeldCache>,
        /// Caches named with why nothing can clean them safely now
        /// (`ScanContext::note_locked`). None is a candidate.
        locked: Vec<LockedCache>,
    },
    /// The owning app is running, so the category was not scanned.
    AppRunning { app: String },
    /// A required tool or safety probe is unavailable.
    Unavailable { reason: String },
    /// The provider failed; other categories are unaffected.
    Failed { error: String },
}

#[derive(Debug, Clone)]
pub struct CheckedCategory {
    pub id: String,
    pub label: String,
    /// Why the category's items are candidates (`CleanProvider::inclusion_reason`).
    pub inclusion_reason: String,
    pub risk: RiskLevel,
    pub outcome: CategoryOutcome,
}

#[derive(Debug, Clone)]
pub struct CheckedDiscovery {
    pub categories: Vec<CheckedCategory>,
    /// Discovery stopped early; `categories` is incomplete.
    pub cancelled: bool,
}

/// Returns the providers selected by the CLI options. Filtering rules from
/// the plan flag matrix. Categories that need administrator rights come
/// only when named: the CLI never runs `sudo` and refuses their items.
pub fn select_providers(opts: &CleanOpts) -> Vec<Box<dyn CleanProvider>> {
    let mut providers = filter_providers(opts, all_providers(opts));
    if opts.category.is_empty() {
        providers.retain(|p| !p.needs_admin());
    }
    providers
}

/// `select_providers` with an explicit runner for tool-backed providers.
pub fn select_providers_with(
    opts: &CleanOpts,
    runner: Arc<dyn CommandRunner>,
) -> Vec<Box<dyn CleanProvider>> {
    filter_providers(opts, all_providers_with(opts, runner))
}

fn filter_providers(
    opts: &CleanOpts,
    all: Vec<Box<dyn CleanProvider>>,
) -> Vec<Box<dyn CleanProvider>> {
    let all = all.into_iter().filter(|p| p.allowed_by(opts));
    if !opts.category.is_empty() {
        return all
            .filter(|p| opts.category.iter().any(|c| c == p.id()))
            .collect();
    }
    all.filter(|p| match p.risk() {
        RiskLevel::Safe => true,
        RiskLevel::Review => opts.include_review,
        RiskLevel::Destructive => {
            opts.include_destructive || (opts.include_trash && p.desktop_empties_trash())
        }
    })
    .collect()
}

pub fn validate_options(opts: &CleanOpts) -> Result<()> {
    if opts.idle_days == 0 {
        return Err(crate::error::Error::InvalidInput(
            "idleDays must be greater than zero".into(),
        ));
    }
    // Fewer days would make build output Safe sooner than the default does.
    if opts.build_output_safe_days < BUILD_OUTPUT_SAFE_DAYS {
        return Err(crate::error::Error::InvalidInput(format!(
            "buildOutputSafeDays must be at least {BUILD_OUTPUT_SAFE_DAYS}"
        )));
    }
    Ok(())
}

/// CLI diagnostics kept outside the legacy serialized report shape.
pub struct CliDiscovery {
    pub report: DiscoveryReport,
    pub diagnostics: Vec<String>,
    pub failed: bool,
    /// Each category that set `failed`, with its diagnostic after the id.
    pub failed_categories: Vec<(String, String)>,
}

pub fn discover_for_cli(opts: &CleanOpts) -> Result<CliDiscovery> {
    discover_for_cli_with(opts, None, None)
}

/// `discover_for_cli` with per-category progress and a cancel flag. A
/// stopped discovery lists only the categories read before it stopped, so
/// it counts as failed: nothing may be cleaned from it.
pub fn discover_for_cli_with(
    opts: &CleanOpts,
    progress: crate::progress::ProgressCallback<'_>,
    cancel: Option<&AtomicBool>,
) -> Result<CliDiscovery> {
    validate_options(opts)?;
    let providers = select_providers(opts);
    let probe = super::process::RunnerProbe(&crate::runner::RealRunner);
    Ok(cli_discovery_of(&providers, opts, &probe, progress, cancel))
}

/// A scan for `sift clean`: it leaves out what the executor would refuse
/// (`protected_reason`), such as npm's cache outside the home folder, so no
/// plan offers it. A cache its own tool empties (uv, pnpm) stays listed. Without an absolute `HOME` no provider finds anything.
fn cli_context<'a>(cancel: Option<&'a AtomicBool>, probe: &'a dyn AppProbe) -> ScanContext<'a> {
    let ctx = ScanContext::new(cancel, probe);
    match std::env::var_os("HOME").map(PathBuf::from) {
        Some(home) if home.is_absolute() => ctx
            .refusing_protected_paths(home)
            .letting_tools_reach_outside_home(),
        _ => ctx,
    }
}

/// The CLI's checked discovery of `providers`, so tests can pass fixtures.
fn cli_discovery_of(
    providers: &[Box<dyn CleanProvider>],
    opts: &CleanOpts,
    probe: &dyn AppProbe,
    progress: crate::progress::ProgressCallback<'_>,
    cancel: Option<&AtomicBool>,
) -> CliDiscovery {
    let ctx = cli_context(cancel, probe);
    let checked = discover_checked(providers, &ctx, progress);
    let cancelled = checked.cancelled;
    let mut found = cli_discovery(checked, opts, providers);
    if cancelled {
        found.failed = true;
        found
            .diagnostics
            .push("discovery stopped before every category was read".into());
    }
    found
}

fn cli_discovery(
    checked: CheckedDiscovery,
    opts: &CleanOpts,
    providers: &[Box<dyn CleanProvider>],
) -> CliDiscovery {
    let mut diagnostics = Vec::new();
    let mut failed_categories = Vec::new();
    for category in &checked.categories {
        let mut note = |fails: bool, text: String| {
            if fails {
                failed_categories.push((category.id.clone(), text.clone()));
            }
            diagnostics.push(format!("{}: {text}", category.id));
        };
        match &category.outcome {
            CategoryOutcome::Failed { error } => note(true, format!("scan failed: {error}")),
            CategoryOutcome::Unavailable { reason } => {
                let optional_tool_missing = providers
                    .iter()
                    .find(|provider| provider.id() == category.id)
                    .and_then(|provider| provider.required_tool())
                    .is_some_and(|tool| reason == &format!("{tool} was not found"));
                note(
                    !opts.category.is_empty() || !optional_tool_missing,
                    format!("unavailable: {reason}"),
                );
            }
            CategoryOutcome::AppRunning { app } if !opts.category.is_empty() => {
                note(true, format!("not scanned: {app} is running"));
            }
            CategoryOutcome::Found {
                unreadable,
                refused,
                items,
                held,
                ..
            } => {
                let running: std::collections::BTreeSet<&str> =
                    held.iter().map(|folder| folder.process.as_str()).collect();
                for app in running {
                    note(false, format!("left out while {app} is running"));
                }
                let partial = unreadable.len()
                    + items
                        .iter()
                        .filter(|item| item.unreadable.is_some())
                        .count();
                if partial > 0 {
                    note(true, format!("{partial} paths could not be fully read"));
                }
                let (private, unsafe_paths): (Vec<_>, Vec<_>) = refused
                    .iter()
                    .partition(|(_, reason)| refusal_needs_access(reason));
                if !unsafe_paths.is_empty() {
                    note(
                        false,
                        format!("{} paths refused by safety checks", unsafe_paths.len()),
                    );
                }
                if let Some((_, reason)) = private.first() {
                    note(false, format!("some folders left out: {reason}"));
                }
            }
            _ => {}
        }
    }
    CliDiscovery {
        report: legacy_report(checked, providers),
        diagnostics,
        failed: !failed_categories.is_empty(),
        failed_categories,
    }
}

pub fn discover(opts: &CleanOpts) -> Result<DiscoveryReport> {
    discover_with_progress(opts, None)
}

pub fn discover_with_checker(
    opts: &CleanOpts,
    checker: &dyn ProcessChecker,
) -> Result<DiscoveryReport> {
    discover_inner(opts, checker, None)
}

pub fn discover_with_progress(
    opts: &CleanOpts,
    progress: crate::progress::ProgressCallback<'_>,
) -> Result<DiscoveryReport> {
    validate_options(opts)?;
    discover_inner(opts, &PgrepChecker, progress)
}

/// Lenient probe for the compatibility path: a checker that cannot fail.
struct Lenient<'a>(&'a dyn ProcessChecker);

impl AppProbe for Lenient<'_> {
    fn probe(&self, name: &str) -> std::result::Result<bool, String> {
        Ok(self.0.is_running(name))
    }
}

/// The CLI's discovery. Unavailable and failed categories are dropped,
/// which is what the CLI showed before failures were reported.
fn discover_inner(
    opts: &CleanOpts,
    checker: &dyn ProcessChecker,
    progress: crate::progress::ProgressCallback<'_>,
) -> Result<DiscoveryReport> {
    let providers = select_providers(opts);
    let probe = Lenient(checker);
    let ctx = cli_context(None, &probe);
    let checked = discover_checked(&providers, &ctx, progress);
    Ok(legacy_report(checked, &providers))
}

/// Maps checked discovery to the CLI's report: unavailable, failed and
/// empty categories are dropped, as the CLI showed nothing for them before.
fn legacy_report(
    checked: CheckedDiscovery,
    providers: &[Box<dyn CleanProvider>],
) -> DiscoveryReport {
    let mut report = DiscoveryReport {
        groups: Vec::new(),
        skipped_running: Vec::new(),
    };
    for category in checked.categories {
        match category.outcome {
            CategoryOutcome::Found { items, roots, .. } if !items.is_empty() => {
                let items: Vec<CleanItem> = items.into_iter().map(|c| c.item).collect();
                let total_size = items
                    .iter()
                    .fold(0u64, |sum, item| sum.saturating_add(item.size));
                let listing = providers
                    .iter()
                    .any(|p| p.id() == category.id && p.desktop_empties_trash());
                report.groups.push(CategoryGroup {
                    seen: SeenAtScan::of(&items, roots, listing),
                    id: category.id,
                    label: category.label,
                    risk: category.risk,
                    items,
                    total_size,
                });
            }
            CategoryOutcome::AppRunning { app } => {
                report.skipped_running.push((category.id, app));
            }
            _ => {}
        }
    }
    report
}

/// Runs every provider, isolating failures: a provider that errors, lacks
/// its tool or cannot check its app becomes a typed entry and the rest
/// still run. Stops between and inside providers once `ctx` is cancelled.
/// The progress figure counts every category found.
pub fn discover_checked(
    providers: &[Box<dyn CleanProvider>],
    ctx: &ScanContext<'_>,
    progress: crate::progress::ProgressCallback<'_>,
) -> CheckedDiscovery {
    discover_checked_counting(providers, ctx, progress, &|_| true)
}

/// `discover_checked` whose progress figure (`found_bytes`) counts only the
/// categories `counts` accepts, so a client leaves out what it can never
/// free for sure (report-only categories, requested removals, prunes).
pub fn discover_checked_counting(
    providers: &[Box<dyn CleanProvider>],
    ctx: &ScanContext<'_>,
    progress: crate::progress::ProgressCallback<'_>,
    counts: &dyn Fn(&dyn CleanProvider) -> bool,
) -> CheckedDiscovery {
    let cancel = ctx.cancel_flag();
    std::thread::scope(|scope| {
        // Held folders are measured beside the providers, so a large one (a
        // browser's cache) does not hold up the categories after it.
        let (held, to_size) = mpsc::channel::<(usize, HeldFolders)>();
        let sizing = ctx.measures_held().then(|| {
            scope.spawn(move || {
                to_size
                    .into_iter()
                    .map(|(category, folders)| (category, sized_held(folders, cancel)))
                    .collect::<Vec<_>>()
            })
        });
        let mut discovery = discover_each(providers, ctx, progress, counts, &held);
        drop(held);
        if discovery.sizing && !discovery.cancelled {
            // Every category is read; the wait is for the held folders alone.
            let total = providers.len() as u64;
            discovery.so_far.report(
                progress,
                total.saturating_sub(1),
                total,
                MEASURING_HELD,
                None,
            );
        }
        let sized = match sizing.map(|thread| thread.join()) {
            Some(Ok(sized)) => sized,
            Some(Err(panic)) => std::panic::resume_unwind(panic),
            None => Vec::new(),
        };
        for (category, folders) in sized {
            if let CategoryOutcome::Found { held, .. } = &mut discovery.categories[category].outcome
            {
                *held = folders;
            }
        }
        discovery.cancelled |= ctx.is_cancelled();
        if !discovery.cancelled {
            let total = providers.len() as u64;
            discovery
                .so_far
                .report(progress, total, total, "Discovery complete", None);
        }
        CheckedDiscovery {
            categories: discovery.categories,
            cancelled: discovery.cancelled,
        }
    })
}

/// The progress message while only the held folders are left to measure.
const MEASURING_HELD: &str = "Measuring caches held by open apps";

/// The held folders of one category, each with the process that holds it.
type HeldFolders = BTreeMap<PathBuf, String>;

/// What `discover_each` found, before the held folders have their sizes.
struct Discovering {
    categories: Vec<CheckedCategory>,
    so_far: FoundSoFar,
    /// Some held folders were sent to be measured.
    sizing: bool,
    cancelled: bool,
}

/// Runs the providers one after another. Each category's held folders go to
/// `sizing` with the category's index when the scan measures them, and into
/// the category without a size otherwise.
fn discover_each(
    providers: &[Box<dyn CleanProvider>],
    ctx: &ScanContext<'_>,
    progress: crate::progress::ProgressCallback<'_>,
    counts: &dyn Fn(&dyn CleanProvider) -> bool,
    sizing: &mpsc::Sender<(usize, HeldFolders)>,
) -> Discovering {
    let total = providers.len() as u64;
    let mut categories = Vec::new();
    let mut so_far = FoundSoFar::new(providers);
    let mut sent = false;
    for (index, provider) in providers.iter().enumerate() {
        if ctx.is_cancelled() {
            return Discovering {
                categories,
                so_far,
                sizing: sent,
                cancelled: true,
            };
        }
        so_far.report(
            progress,
            index as u64,
            total,
            provider.label(),
            Some(provider.id()),
        );
        let outcome = discover_one(provider.as_ref(), ctx);
        let mut findings = ctx.take_findings();
        let outcome = match outcome {
            Some(Ok(items)) => Some(Ok(without_left_out(
                provider.as_ref(),
                ctx,
                items,
                &mut findings,
            ))),
            other => other,
        };
        if ctx.is_cancelled() {
            // The provider's walk stopped early; its result is partial.
            return Discovering {
                categories,
                so_far,
                sizing: sent,
                cancelled: true,
            };
        }
        // An open app's folders are named here and sized later, so the category's
        // figure is not all it holds.
        let mut holds_back = false;
        let outcome = match outcome {
            Some(Ok(items)) => {
                let inside_home_only = provider.roots_from_tool_output()
                    && (provider.desktop_trash_paths() || !ctx.tools_reach_outside_home());
                let protected = |path: &Path| {
                    let home = ctx.protected_home()?;
                    protected_reason(path, Some(home), inside_home_only)
                };
                let mut folders = std::mem::take(&mut findings.held);
                folders.retain(|path, _| protected(path).is_none());
                holds_back = !folders.is_empty();
                let held = if ctx.measures_held() {
                    if !folders.is_empty() {
                        sent = true;
                        // The sizing thread listens until the sender drops.
                        let _ = sizing.send((categories.len(), folders));
                    }
                    Vec::new()
                } else {
                    unsized_held(folders)
                };
                found(items, findings, held, protected)
            }
            Some(Err(outcome)) => outcome,
            None => {
                so_far.skip(index);
                continue;
            }
        };
        let missing_tool =
            matches!(outcome, CategoryOutcome::Unavailable { .. }) && !provider.available();
        so_far.add(
            index,
            &outcome,
            counts(provider.as_ref()),
            holds_back,
            missing_tool,
        );
        // Empty categories stay: the desktop lists what was checked and found nothing.
        categories.push(CheckedCategory {
            id: provider.id().to_string(),
            label: provider.label().to_string(),
            inclusion_reason: provider.inclusion_reason(),
            risk: provider.risk(),
            outcome,
        });
    }
    Discovering {
        categories,
        so_far,
        sizing: sent,
        cancelled: false,
    }
}

/// Bytes found by the counted categories finished so far, for scan
/// progress. A path listed by several categories counts once; a path inside
/// another listed path counts in both, so this can exceed what a Clean
/// would free.
struct FoundSoFar {
    bytes: u64,
    paths: std::collections::HashSet<PathBuf>,
    last_category: Option<String>,
    /// One per provider, in scan order.
    places: Vec<ScanPlace>,
}

impl FoundSoFar {
    fn new(providers: &[Box<dyn CleanProvider>]) -> Self {
        let places = providers
            .iter()
            .map(|provider| ScanPlace {
                category: provider.id().to_string(),
                found_bytes: None,
                more: false,
                upper_bound: false,
            })
            .collect();
        Self {
            bytes: 0,
            paths: std::collections::HashSet::new(),
            last_category: None,
            places,
        }
    }

    /// The category at `index` does not apply on this Mac: read, and empty.
    fn skip(&mut self, index: usize) {
        self.places[index].found_bytes = Some(0);
    }

    /// `holds_back`: an open app keeps some of the category's folders.
    /// `missing_tool`: the category's tool is not on this Mac, so there is
    /// nothing of it to find.
    fn add(
        &mut self,
        index: usize,
        outcome: &CategoryOutcome,
        counted: bool,
        holds_back: bool,
        missing_tool: bool,
    ) {
        let before = self.bytes;
        let mut more = holds_back;
        let mut upper_bound = false;
        match outcome {
            CategoryOutcome::Found {
                items,
                unreadable,
                refused,
                locked,
                ..
            } => {
                for checked in items {
                    if counted && self.paths.insert(checked.item.path.clone()) {
                        self.bytes = self.bytes.saturating_add(checked.item.size);
                        more |= checked.unreadable.is_some();
                        upper_bound |= checked.size_is_upper_bound;
                    } else {
                        more = true;
                    }
                }
                more |= !unreadable.is_empty()
                    || !locked.is_empty()
                    || refused
                        .iter()
                        .any(|(_, reason)| refusal_needs_access(reason));
            }
            CategoryOutcome::Unavailable { .. } => more |= !missing_tool,
            CategoryOutcome::AppRunning { .. } | CategoryOutcome::Failed { .. } => more = true,
        }
        let place = &mut self.places[index];
        place.found_bytes = Some(self.bytes - before);
        place.more = more;
        place.upper_bound = upper_bound;
        self.last_category = Some(place.category.clone());
    }

    fn report(
        &self,
        progress: crate::progress::ProgressCallback<'_>,
        completed: u64,
        total: u64,
        message: &str,
        current: Option<&str>,
    ) {
        crate::progress::report_scan(
            progress,
            completed,
            total,
            message,
            self.bytes,
            self.last_category.as_deref(),
            current,
            &self.places,
        );
    }
}

/// `None`: the provider does not apply here (nothing to report).
fn discover_one(
    provider: &dyn CleanProvider,
    ctx: &ScanContext<'_>,
) -> Option<std::result::Result<Vec<CleanItem>, CategoryOutcome>> {
    if !provider.available() {
        let tool = provider.required_tool()?;
        return Some(Err(CategoryOutcome::Unavailable {
            reason: format!("{tool} was not found"),
        }));
    }
    for app in provider.quit_apps() {
        match ctx.app_running(app) {
            Ok(false) => {}
            Ok(true) => {
                if ctx.measures_held() {
                    let folders = provider.folders_while_open();
                    if !folders.is_empty() {
                        for folder in &folders {
                            ctx.note_held(folder, app);
                        }
                        return Some(Ok(Vec::new()));
                    }
                }
                return Some(Err(CategoryOutcome::AppRunning {
                    app: app.to_string(),
                }));
            }
            Err(e) => {
                return Some(Err(CategoryOutcome::Unavailable {
                    reason: e.to_string(),
                }))
            }
        }
    }
    Some(provider.discover(ctx).map_err(|e| CategoryOutcome::Failed {
        error: e.to_string(),
    }))
}

/// `items` and `findings` without what would take, or only name, something in
/// a folder the user left out.
fn without_left_out(
    provider: &dyn CleanProvider,
    ctx: &ScanContext<'_>,
    mut items: Vec<CleanItem>,
    findings: &mut super::scan_context::ScanFindings,
) -> Vec<CleanItem> {
    let left_out = ctx.left_out();
    if left_out.is_empty() {
        return items;
    }
    // An item that names no file: what its tool may delete, or all of it when
    // the tool cannot say.
    let tool_reaches = std::cell::LazyCell::new(|| match provider.tool_works_in() {
        Ok(paths) => paths.iter().any(|path| left_out.touched_by(path)),
        Err(_) => true,
    });
    items.retain(|item| match item.path.is_absolute() {
        true => !left_out.touched_by(&item.path),
        false => !*tool_reaches,
    });
    findings.held.retain(|path, _| !left_out.touched_by(path));
    findings
        .refused
        .retain(|path, _| !left_out.touched_by(path));
    findings
        .locked
        .retain(|cache| !left_out.touched_by(&cache.path));
    // A folder above one of the list was still read for the rest of it.
    findings.unreadable.retain(|path, _| !left_out.covers(path));
    items
}

fn found(
    items: Vec<CleanItem>,
    findings: super::scan_context::ScanFindings,
    held: Vec<HeldCache>,
    protected: impl Fn(&std::path::Path) -> Option<String>,
) -> CategoryOutcome {
    let mut unreadable = findings.unreadable;
    let mut shared = findings.shared;
    let mut refused: Vec<(PathBuf, String)> = findings.refused.into_iter().collect();
    let mut locked = findings.locked;
    locked.retain(|cache| protected(&cache.path).is_none());
    let mut kept = Vec::new();
    for item in items {
        match protected(&item.path) {
            Some(reason) => refused.push((item.path, reason)),
            None => kept.push(CheckedItem {
                unreadable: unreadable.remove(&item.path),
                size_is_upper_bound: findings.size_upper_bound.contains(&item.path),
                shared: shared.remove(&item.path).unwrap_or_default(),
                item,
            }),
        }
    }
    CategoryOutcome::Found {
        items: kept,
        unreadable: unreadable.into_iter().collect(),
        roots: findings.roots.into_iter().collect(),
        refused,
        held,
        locked,
    }
}

/// The held folders with their sizes. A context of its own reads them, so
/// what one could not read never marks the category as partly read. Empty
/// folders and a cancelled scan's are left out. One after another: the
/// providers' own walks run at the same time.
fn sized_held(folders: HeldFolders, cancel: Option<&AtomicBool>) -> Vec<HeldCache> {
    let ctx = ScanContext::worker(cancel);
    let sized: Vec<HeldCache> = folders
        .into_iter()
        .map(|(path, process)| HeldCache {
            size: dir_size_checked(&path, &ctx),
            path,
            process,
        })
        .filter(|folder| folder.size > 0)
        .collect();
    if ctx.is_cancelled() {
        return Vec::new();
    }
    sized
}

/// The held folders for a scan that does not measure them, without the ones
/// that list nothing.
fn unsized_held(folders: HeldFolders) -> Vec<HeldCache> {
    folders
        .into_iter()
        .filter(|(path, _)| match std::fs::symlink_metadata(path) {
            Ok(meta) if meta.is_dir() => {
                std::fs::read_dir(path).is_ok_and(|mut entries| entries.next().is_some())
            }
            Ok(meta) => meta.is_file() && meta.len() > 0,
            Err(_) => false,
        })
        .map(|(path, process)| HeldCache {
            path,
            process,
            size: 0,
        })
        .collect()
}

#[cfg(test)]
mod cli_with_tests;
#[cfg(test)]
mod tests;
