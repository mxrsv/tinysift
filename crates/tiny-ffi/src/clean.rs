//! Cleanup discovery, trusted preview and checked execution for the native
//! app.
//!
//! The session keeps what discovery found (paths, fingerprints, roots and
//! the options used). A preview is built only from those candidate IDs, and
//! execution only from a preview ID, so Swift never hands Rust a path to act
//! on. Execution moves each path through the core `Trash` route, deletes it
//! through `fs_safe`, runs the category's own tool command, or empties the
//! Trash through Finder, as the preview decided; it never calls a provider's
//! `execute`.

use std::collections::{BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::sync::{Arc, MutexGuard, PoisonError};
use std::time::{Duration, Instant, SystemTime};

use tiny_core::clean::background_tool::{stop_tool, tool_state};
use tiny_core::clean::discover::{
    discover_checked_counting, select_providers_with, validate_options, CategoryOutcome,
    CheckedCategory,
};
use tiny_core::clean::freed_size::SharedBlocks;
use tiny_core::clean::fs_safe::PathFingerprint;
use tiny_core::clean::native_trash::NativeTrash;
use tiny_core::clean::open_files::{OpenFiles, ProcessOpenFiles};
use tiny_core::clean::process::{AppProbe, RunnerProbe};
use tiny_core::clean::protection::PolicySnapshot;
use tiny_core::clean::protection_store::ProtectionStore;
use tiny_core::clean::providers::{
    all_providers_with, category_family, category_section, comes_back, desktop_report_only,
    folder_scan_allowed, known_category_ids, refusal_needs_access, CleanProvider, DesktopTool,
    ReportOnly,
};
use tiny_core::clean::scan_context::{ScanContext, Unreadable};
use tiny_core::clean::trash_plan::{
    account_home, can_skip_trash, freed_together, partition_overlaps, removal_for, trusted_home,
    DeleteMode, Overlap, PlannedItem, Removal,
};
use tiny_core::clean::types::{CleanItem, RiskLevel};
use tiny_core::options::CleanOptions;
use tiny_core::runner::{CommandRunner, ToolLookup, ToolRunner};

use crate::session::{CancellationToken, ScanSlot};
use crate::{folder_in_home, FfiError, ProgressListener, TinySession};

mod discovery_store;
mod goal;
mod projects;
mod protection;
mod put_back;
mod records;
mod removal;
#[cfg(test)]
mod test_support;
#[cfg(test)]
mod tests;
mod unattended;

pub use goal::*;
pub use projects::*;
pub use protection::*;
pub use put_back::*;
pub use records::*;
pub use removal::*;

use discovery_store::{Scan, StoredCandidate, StoredDiscovery};
use protection::{candidate_scope, split_protected};
use put_back::StoredRun;

/// How long a confirmed preview stays executable.
pub const PREVIEW_TTL: Duration = Duration::from_secs(15 * 60);

/// Which of a feature's two scans a call is about (FS10): the whole home, or
/// the one folder the app shows. Large Files and Duplicates keep one result
/// per scope; Clean has more (`CleanScope`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Scope {
    Home,
    Folder,
}

/// Which of the session's Clean scans a call is about: the whole home, the
/// one folder the app shows (`clean_discover_in`, FS10), or a page that scans
/// its own categories (`clean_discover_page`). Each keeps its own discovery
/// and preview, so one scan never replaces, clears or merges into another's
/// results, and all stay previewable. Every ID comes from one counter, so a
/// candidate or preview ID names its scan.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum CleanScope {
    Home,
    Folder,
    Projects,
    Browsers,
}

impl CleanScope {
    /// The gate slot the scan holds: the home and the folder share Smart
    /// Clean's, so they wait for each other; each page has its own, so its
    /// scan runs beside Smart Clean's (independent page scans, IS1).
    fn scan_slot(self) -> ScanSlot {
        match self {
            Self::Home | Self::Folder => ScanSlot::Clean,
            Self::Projects => ScanSlot::CleanProjects,
            Self::Browsers => ScanSlot::CleanBrowsers,
        }
    }
}

/// A page of the app that scans some Clean categories on its own, beside
/// Smart Clean's scan and apart from its results (`clean_discover_page`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCleanPage {
    /// Project build output (`node-modules`, `rust-targets`, ...).
    Projects,
    /// Browser caches.
    Browsers,
}

impl From<FfiCleanPage> for CleanScope {
    fn from(page: FfiCleanPage) -> Self {
        match page {
            FfiCleanPage::Projects => Self::Projects,
            FfiCleanPage::Browsers => Self::Browsers,
        }
    }
}

/// One scan's results and the preview built on them.
#[derive(Default)]
pub(crate) struct Slot {
    discovery: Option<StoredDiscovery>,
    preview: Option<StoredPreview>,
}

impl Slot {
    /// The scan's stored results, if the scan ran.
    fn discovery_ref(&self) -> Option<&StoredDiscovery> {
        self.discovery.as_ref()
    }
}

impl TinySession {
    /// Drops every scan's list and preview (`set_left_out_folders`).
    pub(crate) fn forget_clean_results(&self) {
        let mut state = self.clean_state();
        let state = &mut *state;
        for slot in [
            &mut state.home,
            &mut state.folder,
            &mut state.projects,
            &mut state.browsers,
        ] {
            *slot = Slot::default();
        }
    }
}

/// Session-held cleanup state. Never locked across provider work, Trash
/// calls or progress callbacks.
#[derive(Default)]
pub(crate) struct CleanState {
    next_id: u64,
    home: Slot,
    folder: Slot,
    projects: Slot,
    browsers: Slot,
    /// Test override for `PREVIEW_TTL`.
    ttl: Option<Duration>,
    /// Test override for (`HOME`, the account home) fed to `trusted_home`.
    home_inputs: Option<(Option<PathBuf>, Option<PathBuf>)>,
    /// Test override for the protection store directory. A test that
    /// executes must set it; see `TinySession::protection_store`.
    protection_dir: Option<PathBuf>,
    /// The saved rules `clean_protection` or the last write handed to Swift.
    /// A write needs the store to still equal them in revision and content.
    seen_policy: Option<PolicySnapshot>,
    /// Sticky across read/write failures and rescans: lost settings are never first use.
    stored_policy_seen: bool,
    /// What each run of this session moved to the Trash, oldest first.
    put_back: Vec<StoredRun>,
    /// Set by the app: Smart Clean's runs are kept on disk too.
    keeps_put_back: bool,
}

struct StoredPreview {
    id: String,
    /// The scan the preview was built on (`StoredDiscovery::id`). While it is
    /// still the latest, no candidate changed since.
    discovery_id: u64,
    /// `(candidate ID, plan)` in execution order.
    items: Vec<(String, PlannedItem)>,
    /// Per item, the other candidates its path covers when the preview was
    /// built. A rescan that changes it, or removes a selected candidate,
    /// makes the preview stale.
    covered: HashMap<String, Vec<String>>,
    /// Both clocks: `Instant` ignores wall-clock changes, `SystemTime`
    /// keeps running while the Mac sleeps, which `Instant` does not.
    expires_at: Instant,
    expires_at_wall: SystemTime,
    /// Kept after use so a replay reports "consumed", not "unknown".
    consumed: bool,
    /// Candidate IDs the user selected, for the execute-time PC-C3 check.
    selected: BTreeSet<String>,
    /// The saved rules this preview was authorized against; execution needs
    /// them unchanged, in revision and content.
    policy: PolicySnapshot,
}

impl CleanState {
    fn next_id(&mut self) -> u64 {
        self.next_id += 1;
        self.next_id
    }

    pub(crate) fn slot(&self, scope: CleanScope) -> &Slot {
        match scope {
            CleanScope::Home => &self.home,
            CleanScope::Folder => &self.folder,
            CleanScope::Projects => &self.projects,
            CleanScope::Browsers => &self.browsers,
        }
    }

    pub(crate) fn slot_mut(&mut self, scope: CleanScope) -> &mut Slot {
        match scope {
            CleanScope::Home => &mut self.home,
            CleanScope::Folder => &mut self.folder,
            CleanScope::Projects => &mut self.projects,
            CleanScope::Browsers => &mut self.browsers,
        }
    }

    /// The scans other than the home's, in the order an ID is looked up.
    const OTHER_SCOPES: [CleanScope; 3] = [
        CleanScope::Folder,
        CleanScope::Projects,
        CleanScope::Browsers,
    ];

    /// The scan whose discovery holds candidate `id`; the home's when no
    /// other scan's does, so an unknown ID fails as it always has.
    pub(crate) fn scope_of_candidate(&self, id: &str) -> CleanScope {
        Self::OTHER_SCOPES
            .into_iter()
            .find(|&scope| {
                self.slot(scope)
                    .discovery
                    .as_ref()
                    .is_some_and(|d| d.candidates.contains_key(id))
            })
            .unwrap_or(CleanScope::Home)
    }

    /// The scan whose preview is `id`; the home's when no other scan's is.
    pub(crate) fn scope_of_preview(&self, id: &str) -> CleanScope {
        Self::OTHER_SCOPES
            .into_iter()
            .find(|&scope| {
                self.slot(scope)
                    .preview
                    .as_ref()
                    .is_some_and(|p| p.id == id)
            })
            .unwrap_or(CleanScope::Home)
    }
}

#[uniffi::export]
impl TinySession {
    /// Scans cleanup categories. Holds Smart Clean's scan slot of the
    /// operation gate, so it returns `Busy` while a write or Smart Clean's
    /// other scan (`clean_discover_in`) runs; other features' scans, a
    /// page's own Clean scan (`clean_discover_page`) included, do not refuse it. A completed scan replaces
    /// the results of the categories in `options.category`; an empty list
    /// scans by the options' risk flags and replaces everything, including
    /// categories scanned earlier by ID. It returns the merged result of all
    /// categories scanned so far; categories not replaced keep their candidate IDs.
    /// A scan that is cancelled or fails changes nothing. A preview stays
    /// valid until a scan replaces a category it uses.
    pub fn clean_discover(
        &self,
        options: FfiCleanOptions,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDiscovery, FfiError> {
        let options = CleanOptions::from(options);
        let runner = app_runner();
        let providers = select_providers_with(&options, runner.clone());
        let probe = RunnerProbe(runner.as_ref());
        self.discover_clean_holding(
            options,
            &providers,
            &probe,
            &ProcessOpenFiles::new(),
            &token,
            progress.as_ref(),
        )
    }

    /// `clean_discover` of one folder of the home (Smart Clean's folder
    /// scan, FS1): only the build-output categories, their project walk
    /// starting at `root`, every rule unchanged. `root` must be an existing
    /// folder inside the home and not a link (`clean_folder_root`); anything
    /// else is `InvalidInput`, and nothing is scanned. The result is kept
    /// apart from the home's (FS10): it replaces only the previous folder
    /// scan, and its candidates go through the same preview and removal.
    pub fn clean_discover_in(
        &self,
        root: String,
        options: FfiCleanOptions,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDiscovery, FfiError> {
        let runner = app_runner();
        let probe = RunnerProbe(runner.as_ref());
        self.discover_clean_in_holding(
            &root,
            options.into(),
            runner.clone(),
            &probe,
            &ProcessOpenFiles::new(),
            &token,
            progress.as_ref(),
        )
    }

    /// `clean_discover` for one page (independent page scans, IS1): Projects
    /// or Browsers scans the categories in `options.category` into a result
    /// of its own, holding its own slot of the operation gate, so it runs
    /// beside Smart Clean's scan and never replaces, clears or merges into
    /// Smart Clean's results, nor Smart Clean's into its. A scan replaces only
    /// the categories it names, as `clean_discover` does. `options.category`
    /// must not be empty (`InvalidInput`): a page scans only its own
    /// categories. Writes still refuse it, and it refuses them (`Busy`).
    pub fn clean_discover_page(
        &self,
        page: FfiCleanPage,
        options: FfiCleanOptions,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiDiscovery, FfiError> {
        let options = CleanOptions::from(options);
        let runner = app_runner();
        let providers = select_providers_with(&options, runner.clone());
        let probe = RunnerProbe(runner.as_ref());
        self.discover_clean_scoped(
            page.into(),
            options,
            &providers,
            &probe,
            &ProcessOpenFiles::new(),
            &token,
            progress.as_ref(),
        )
    }

    /// Forgets the folder scan and its preview (the app's way back to the
    /// whole home). The home's results are untouched; nothing is scanned.
    pub fn clean_discard_folder(&self) {
        let mut state = self.clean_state();
        state.folder = Slot::default();
    }

    /// The categories `clean_discover` would scan with these options, in scan
    /// order, without scanning or taking the operation gate. A scan may omit
    /// one whose tool or folder is absent on this Mac, so this is the most it
    /// can return, not what it will find.
    pub fn clean_places(&self, options: FfiCleanOptions) -> Vec<FfiCleanPlace> {
        let options = CleanOptions::from(options);
        select_providers_with(&options, app_runner())
            .iter()
            .map(|p| FfiCleanPlace {
                id: p.id().to_string(),
                label: p.label().to_string(),
            })
            .collect()
    }

    /// Whether the background tool behind `process` (`FfiHeldCache::process`)
    /// can be stopped now, or whether another process still runs. Read-only, and takes no part of the gate.
    pub fn clean_tool_state(&self, process: String) -> FfiToolState {
        let runner = app_runner();
        let probe = RunnerProbe(runner.as_ref());
        tool_state(&process, runner.as_ref(), &probe).into()
    }

    /// Stops that tool with its own command, never a signal, after checking
    /// again that no build runs. Holds the write gate: `Busy` while a scan or
    /// another write runs. It cleans nothing.
    pub fn clean_stop_tool(&self, process: String) -> Result<FfiToolStop, FfiError> {
        let runner = app_runner();
        let probe = RunnerProbe(runner.as_ref());
        self.stop_clean_tool(&process, runner.as_ref(), &probe)
    }

    /// Builds a preview from candidate IDs of the current discovery. Unknown
    /// or stale IDs are rejected; paths the saved "always keep" rules hold,
    /// and overlapping paths, are listed as excluded. Unreadable saved rules
    /// fail it (`ProtectionUnavailable`) rather than authorize against
    /// unknown rules. Replaces any earlier preview. Every item moves to the
    /// Trash, except a selected Trash row, which is emptied.
    pub fn clean_preview(&self, candidate_ids: Vec<String>) -> Result<FfiPreview, FfiError> {
        self.preview_clean(candidate_ids, DeleteMode::Trash)
    }

    /// `clean_preview` for the app's delete mode: with `Permanent`, items in
    /// Rebuilt automatically and Project build output are deleted for good,
    /// unless they are, or would carry along, a path that only goes to the
    /// Trash (a model, a cache folder no app claims), and a uv or pnpm cache
    /// is pruned by its tool. Each item's route is `FfiPreviewItem.permanent`. Your files always go to the
    /// Trash; a simulator runtime's removal is requested in either mode. Run
    /// it with `clean_remove`.
    pub fn clean_preview_with_mode(
        &self,
        candidate_ids: Vec<String>,
        mode: FfiDeleteMode,
    ) -> Result<FfiPreview, FfiError> {
        self.preview_clean(candidate_ids, mode.into())
    }

    /// Moves the preview's paths to Trash through `NSFileManager`
    /// (`NativeTrash`), never Finder, so no Automation permission is asked.
    /// The preview is consumed before the first move, so it can never run
    /// twice, even after a panic. Always returns the per-item report once
    /// execution starts. A preview that removes anything for good
    /// is refused unspent (`InvalidInput`): run it with `clean_remove`.
    pub fn clean_execute(
        &self,
        preview_id: String,
        token: Arc<CancellationToken>,
        progress: Arc<dyn ProgressListener>,
    ) -> Result<FfiExecReport, FfiError> {
        let runner = app_runner();
        let probe = RunnerProbe(runner.as_ref());
        let providers = |options: &CleanOptions| all_providers_with(options, runner.clone());
        // The real saved rules: execution never runs without them.
        self.execute_clean_holding(
            &preview_id,
            &providers,
            &probe,
            &ProcessOpenFiles::new(),
            &NativeTrash::default(),
            &token,
            progress.as_ref(),
        )
    }
}

impl TinySession {
    fn stop_clean_tool(
        &self,
        process: &str,
        runner: &dyn CommandRunner,
        probe: &dyn AppProbe,
    ) -> Result<FfiToolStop, FfiError> {
        let _guard = self.begin()?;
        Ok(stop_tool(process, runner, probe).into())
    }

    fn preview_clean(
        &self,
        candidate_ids: Vec<String>,
        mode: DeleteMode,
    ) -> Result<FfiPreview, FfiError> {
        let selected: BTreeSet<String> = candidate_ids.iter().cloned().collect();
        let (scope, scan_id, resolved) = self.resolve_selection(candidate_ids)?;
        // Rules and path comparison run without the state lock (lock order).
        let policy = self.load_policy()?;
        let (allowed, mut excluded) = split_protected(&policy, resolved);
        let mut state = self.clean_state();
        let ttl = state.ttl.unwrap_or(PREVIEW_TTL);
        let discovery = state
            .slot(scope)
            .discovery
            .as_ref()
            // A scan that finished while the rules were read, whichever
            // categories it covered: the selection may be stale.
            .filter(|d| d.id == scan_id)
            .ok_or_else(|| FfiError::PreviewInvalid {
                detail: "discovery was replaced; scan again".into(),
            })?;
        let mut planned = Vec::new();
        let discovery_id = discovery.id;
        let by_path = discovery.by_path();
        // PC-C3 before overlaps: a blocked ancestor must not hide its selected children.
        for (id, plan) in allowed {
            let path = &plan.item.path;
            let unselected = unselected_covers(&by_path.covered(&id, path), path, &selected);
            if unselected.is_empty() {
                planned.push((id, plan));
            } else {
                excluded.push(FfiPreviewExclusion {
                    candidate_id: id,
                    path: crate::lossy(&plan.item.path),
                    reason: FfiExclusionReason::CoversUnselected {
                        candidate_ids: unselected,
                    },
                });
            }
        }
        let (mut kept, covered) = partition_overlaps(planned, |(_, plan)| plan.item.path.as_path());
        let mut covered_ids = Vec::with_capacity(kept.len());
        let mut shown_covers = Vec::with_capacity(kept.len());
        for (id, plan) in &mut kept {
            let found = by_path.covered(id, &plan.item.path);
            plan.covers = covered_items(&found);
            covered_ids.push(found.iter().map(|(other, _)| other.to_string()).collect());
            shown_covers.push(shown_covers_of(&found, &selected));
            let candidate = discovery.candidates.get(id.as_str());
            plan.removal = match candidate.map(|c| c.desktop_action) {
                Some(FfiDesktopAction::EmptyTrash) => Removal::EmptyTrash,
                Some(FfiDesktopAction::DeleteAsAdministrator) => Removal::DeleteAsAdministrator,
                _ => removal_for(
                    &plan.item,
                    &plan.covers,
                    mode,
                    candidate.and_then(|c| c.tool),
                ),
            };
        }
        excluded.extend(
            covered
                .into_iter()
                .map(|((id, plan), overlap)| exclusion(&kept, id, &plan, overlap)),
        );
        let items = kept
            .iter()
            .zip(shown_covers)
            .map(|((id, plan), covers)| preview_item(id, plan, covers))
            .collect();
        let covered = kept
            .iter()
            .zip(covered_ids)
            .map(|((id, _), ids)| (id.clone(), ids))
            .collect();
        let plans = || kept.iter().map(|(_, plan)| plan);
        let with = |removal: Removal| move |plan: &&PlannedItem| plan.removal == removal;
        // A requested removal is neither freed nor moved when the run ends,
        // and a prune has no estimate of its own (`bytes_prune_up_to`).
        // A tool removal counts when its size is its dry run's estimate.
        let frees = |plan: &&PlannedItem| {
            matches!(
                plan.removal,
                Removal::Delete
                    | Removal::DeleteAsAdministrator
                    | Removal::EmptyTrash
                    | Removal::RunTool(DesktopTool::Remove { sure: true })
            )
        };
        let (bytes_to_free, bytes_to_free_is_upper_bound) = freed_together(plans().filter(frees));
        let up_to = |plan: &&PlannedItem| {
            matches!(
                plan.removal,
                Removal::RunTool(DesktopTool::Prune | DesktopTool::Remove { sure: false })
            )
        };
        let request = Removal::RunTool(DesktopTool::Request);
        let as_admin = Removal::DeleteAsAdministrator;
        let preview_id = format!("p{}", state.next_id());
        let preview = FfiPreview {
            preview_id: preview_id.clone(),
            items,
            excluded,
            bytes_selected: total_size(plans().map(|plan| &plan.item)),
            expires_in_seconds: ttl.as_secs(),
            bytes_to_free,
            bytes_to_free_is_upper_bound,
            bytes_to_trash: total_size(plans().filter(with(Removal::MoveToTrash)).map(|p| &p.item)),
            bytes_requested: total_size(plans().filter(with(request)).map(|p| &p.item)),
            bytes_needing_admin: total_size(plans().filter(with(as_admin)).map(|p| &p.item)),
            bytes_prune_up_to: total_size(plans().filter(up_to).map(|p| &p.item)),
        };
        state.slot_mut(scope).preview = Some(StoredPreview {
            id: preview_id,
            discovery_id,
            covered,
            items: kept,
            expires_at: Instant::now() + ttl,
            expires_at_wall: SystemTime::now() + ttl,
            consumed: false,
            selected,
            policy,
        });
        Ok(preview)
    }
}

/// The app's runner: `PATH`, then the Homebrew prefixes.
pub(crate) fn app_runner() -> Arc<dyn CommandRunner> {
    Arc::new(ToolRunner::new(ToolLookup::app()))
}

/// What `resolve_selection` finds: the scan, its discovery's ID and the plan.
type ResolvedSelection = (CleanScope, u64, Vec<(String, PlannedItem)>);

type ProviderFactory<'a> = &'a dyn Fn(&CleanOptions) -> Vec<Box<dyn CleanProvider>>;

#[cfg(test)]
impl TinySession {
    /// Points the session at a temp (`HOME`, account home) pair and a temp
    /// saved-rules store, for tests of features that share Clean's home and
    /// rules. A trusted home passes the same path twice.
    pub(crate) fn inject_clean_inputs(&self, env: &Path, account: &Path, rules: PathBuf) {
        let mut state = self.clean_state();
        state.home_inputs = Some((Some(env.to_path_buf()), Some(account.to_path_buf())));
        state.protection_dir = Some(rules);
    }
}

impl TinySession {
    /// Lock on cleanup state. Locked sections never run foreign or provider
    /// code, so a poisoned lock is recovered rather than failing every call.
    pub(crate) fn clean_state(&self) -> MutexGuard<'_, CleanState> {
        self.clean.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The scan `candidate_ids` belong to, its discovery's ID and the plan
    /// for them, from the stored candidates only: every ID must be one of
    /// that scan's. Short lock.
    fn resolve_selection(&self, candidate_ids: Vec<String>) -> Result<ResolvedSelection, FfiError> {
        let state = self.clean_state();
        let scope = candidate_ids
            .first()
            .map_or(CleanScope::Home, |id| state.scope_of_candidate(id));
        let discovery =
            state
                .slot(scope)
                .discovery
                .as_ref()
                .ok_or_else(|| FfiError::PreviewInvalid {
                    detail: "no current discovery; scan again".into(),
                })?;
        Ok((
            scope,
            discovery.id,
            plan_selection(discovery, candidate_ids)?,
        ))
    }

    /// `clean_discover` with injected providers and probe, and no process
    /// holding anything (the test seam).
    #[cfg(test)]
    pub(crate) fn discover_clean(
        &self,
        options: CleanOptions,
        providers: &[Box<dyn CleanProvider>],
        probe: &dyn AppProbe,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDiscovery, FfiError> {
        self.discover_clean_holding(
            options,
            providers,
            probe,
            &tiny_core::clean::open_files::NoOpenFiles,
            token,
            progress,
        )
    }

    /// `discover_clean` that also asks `open_files` which candidates a
    /// running process holds. It is asked once every category is scanned, so
    /// one pass answers for the whole result, as close to the moment the
    /// user sees it as a scan gets.
    pub(crate) fn discover_clean_holding(
        &self,
        options: CleanOptions,
        providers: &[Box<dyn CleanProvider>],
        probe: &dyn AppProbe,
        open_files: &dyn OpenFiles,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDiscovery, FfiError> {
        // A folder scan is that folder's whole picture (FS10).
        let scope = match options.root {
            Some(_) => CleanScope::Folder,
            None => CleanScope::Home,
        };
        self.discover_clean_scoped(
            scope, options, providers, probe, open_files, token, progress,
        )
    }

    /// `discover_clean_holding` into `scope`'s result, holding `scope`'s gate
    /// slot. A page's scan must name its categories and walk the home.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn discover_clean_scoped(
        &self,
        scope: CleanScope,
        options: CleanOptions,
        providers: &[Box<dyn CleanProvider>],
        probe: &dyn AppProbe,
        open_files: &dyn OpenFiles,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDiscovery, FfiError> {
        validate_options(&options)?;
        if matches!(scope, CleanScope::Projects | CleanScope::Browsers)
            && (options.category.is_empty() || options.root.is_some())
        {
            return Err(FfiError::InvalidInput {
                detail: "a page scan names its categories and walks the whole home".into(),
            });
        }
        let home = self.clean_home()?;
        let _gate = self.begin_scan(scope.scan_slot())?;
        let report = |p: tiny_core::progress::Progress| progress.on_progress(p.into());
        // A folder scan steps over apps and other packages (FS15).
        let ctx = ScanContext::new(Some(token.flag()), probe)
            .refusing_protected_paths(home)
            .skipping_packages(options.root.is_some())
            .with_added_roots(&options.project_folders)
            .measuring_held(options.measure_held)
            .leaving_out(self.left_out_folders());
        // Nothing is stored until the scan completes: a cancelled scan leaves
        // every category as it was.
        // The found figure counts only what a Clean surely frees (FG1).
        let surely_frees = |provider: &dyn CleanProvider| {
            matches!(
                desktop_action(providers, provider.id(), &options),
                (
                    FfiDesktopAction::MoveToTrash | FfiDesktopAction::EmptyTrash,
                    None
                ) | (
                    FfiDesktopAction::RemoveWithTool,
                    Some(DesktopTool::Remove { sure: true })
                )
            )
        };
        let checked = discover_checked_counting(providers, &ctx, Some(&report), &surely_frees);
        if checked.cancelled {
            return Err(FfiError::Cancelled);
        }
        // A folder scan is that folder's whole picture: it replaces the last
        // one and never touches another scan's results.
        let covers = (scope != CleanScope::Folder && !options.category.is_empty())
            .then(|| options.category.clone());
        let options = Arc::new(options);
        // Reserve the scan ID briefly, then run libproc open-files checks and
        // candidate metadata reads outside `self.clean` so concurrent callers
        // (`clean_home`, `clean_protection`, other scans) are never blocked.
        let id = self.clean_state().next_id();
        let mut candidates = HashMap::new();
        let categories = checked
            .categories
            .into_iter()
            .map(|category| {
                let (action, tool) = desktop_action(providers, &category.id, &options);
                store_category(
                    id,
                    &options,
                    category,
                    action,
                    tool,
                    open_files,
                    &mut candidates,
                )
            })
            .collect();
        let mut state = self.clean_state();
        let slot = state.slot_mut(scope);
        if scope == CleanScope::Folder {
            slot.discovery = None;
        }
        let discovery = slot.discovery.get_or_insert_with(Default::default);
        discovery.merge(Scan {
            id,
            covers,
            categories,
            candidates,
        });
        Ok(discovery.record())
    }

    /// `clean_discover_in` with an injected runner, probe and open files
    /// (the test seam): the folder is checked before any provider is built.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn discover_clean_in_holding(
        &self,
        root: &str,
        mut options: CleanOptions,
        runner: Arc<dyn CommandRunner>,
        probe: &dyn AppProbe,
        open_files: &dyn OpenFiles,
        token: &CancellationToken,
        progress: &dyn ProgressListener,
    ) -> Result<FfiDiscovery, FfiError> {
        let home = self.clean_home()?;
        options.root = Some(clean_folder_root(&home, Path::new(root))?);
        let providers = select_providers_with(&options, runner);
        self.discover_clean_holding(options, &providers, probe, open_files, token, progress)
    }

    /// `HOME` checked against the account home before any scan or move.
    pub(crate) fn clean_home(&self) -> Result<PathBuf, FfiError> {
        let (env, account) = self
            .clean_state()
            .home_inputs
            .clone()
            .unwrap_or_else(|| (std::env::var_os("HOME").map(PathBuf::from), account_home()));
        trusted_home(env.as_deref(), account.as_deref())
            .map_err(|detail| FfiError::UntrustedHome { detail })
    }

    /// The saved-rules store of the trusted `home`. Tests must inject a temp
    /// one: falling back to the account's real storage would make them read
    /// and create files in the user's Application Support.
    pub(crate) fn protection_store(&self, home: &Path) -> ProtectionStore {
        match self.clean_state().protection_dir.clone() {
            Some(dir) => ProtectionStore::at(dir),
            None if cfg!(test) => panic!("a test must set `protection_dir` before executing"),
            None => ProtectionStore::for_home(home),
        }
    }
}

/// What the app may do with a category, and the tool it runs for it. The
/// Trash row and tool commands are offered only when the app asks for them.
/// A root-owned category (`needs_admin`) is report-only: macOS denies the
/// deletion even as root, because Full Disk Access is judged for
/// `authtrampoline`, not the app (`docs/internals/clean.md`).
fn desktop_action(
    providers: &[Box<dyn CleanProvider>],
    id: &str,
    options: &CleanOptions,
) -> (FfiDesktopAction, Option<DesktopTool>) {
    let provider = providers.iter().find(|p| p.id() == id);
    if options.include_trash && provider.is_some_and(|p| p.desktop_empties_trash()) {
        return (FfiDesktopAction::EmptyTrash, None);
    }
    let tool = provider.and_then(|p| p.desktop_tool());
    match tool.filter(|_| options.tool_commands) {
        Some(DesktopTool::Prune) => return (FfiDesktopAction::MoveToTrash, tool),
        Some(DesktopTool::Request) => return (FfiDesktopAction::RequestRemoval, tool),
        Some(DesktopTool::Remove { .. }) => return (FfiDesktopAction::RemoveWithTool, tool),
        None => {}
    }
    let reason = match provider {
        Some(provider) => desktop_report_only(provider.as_ref()),
        None => Some(ReportOnly::NotPerPathTrash),
    };
    let action = match reason {
        None => FfiDesktopAction::MoveToTrash,
        Some(reason) => FfiDesktopAction::ReportOnly {
            reason: reason.into(),
        },
    };
    (action, None)
}

/// The process holding a candidate when the scan ends, for the candidates a
/// removal would ask about (`checked_execute`'s `not_in_use`): a path on disk
/// that the app moves to the Trash or deletes itself. A category that prunes
/// with its tool in the delete mode is asked too, because its items are moved
/// in the Trash mode; the tool then judges its own cache, so there the answer
/// errs on leaving the item unticked.
fn held_at_scan(
    desktop_action: FfiDesktopAction,
    item: &CleanItem,
    open_files: &dyn OpenFiles,
) -> Option<String> {
    if desktop_action != FfiDesktopAction::MoveToTrash || !item.path.is_absolute() {
        return None;
    }
    open_files.holder_inside(&item.path)
}

/// The provider's facts, or the path's own mtime when the category rule
/// alone selected it, so every candidate shows at least one fact.
fn candidate_evidence(item: &CleanItem, meta: Option<&std::fs::Metadata>) -> Vec<FfiEvidence> {
    if !item.evidence.is_empty() {
        return item.evidence.iter().cloned().map(Into::into).collect();
    }
    meta.and_then(|meta| meta.modified().ok())
        .and_then(|time| time.duration_since(SystemTime::UNIX_EPOCH).ok())
        .map(|since| FfiEvidence::Modified {
            at: i64::try_from(since.as_secs()).unwrap_or(i64::MAX),
        })
        .into_iter()
        .collect()
}

fn store_category(
    scan_id: u64,
    options: &Arc<CleanOptions>,
    category: CheckedCategory,
    desktop_action: FfiDesktopAction,
    tool: Option<DesktopTool>,
    open_files: &dyn OpenFiles,
    candidates: &mut HashMap<String, StoredCandidate>,
) -> FfiCleanCategory {
    let needs_admin = desktop_action == FfiDesktopAction::DeleteAsAdministrator;
    let family = known_category_ids()
        .contains(&category.id.as_str())
        .then(|| category_family(&category.id).id().to_string());
    let comes_back = comes_back(&category.id).map(Into::into);
    let section = category_section(&category.id).map(Into::into);
    let mut ffi = FfiCleanCategory {
        id: category.id,
        label: category.label,
        inclusion_reason: category.inclusion_reason,
        family,
        risk: category.risk.into(),
        status: FfiCategoryStatus::Found,
        desktop_action,
        candidates: Vec::new(),
        total_bytes: 0,
        unreadable: Vec::new(),
        refused: Vec::new(),
        comes_back,
        section,
        needs_admin,
        prunes: matches!(
            tool,
            Some(DesktopTool::Prune | DesktopTool::Remove { sure: false })
        ),
        held: Vec::new(),
        locked: Vec::new(),
    };
    match category.outcome {
        CategoryOutcome::Found {
            items,
            unreadable,
            roots,
            refused,
            held,
            locked,
        } => {
            ffi.locked = locked.into_iter().map(Into::into).collect();
            ffi.held = held
                .into_iter()
                .map(|folder| FfiHeldCache {
                    path: crate::lossy(&folder.path),
                    process: folder.process,
                    size_bytes: folder.size,
                })
                .collect();
            ffi.refused = refused
                .into_iter()
                .map(|(path, reason)| FfiRefusedPath {
                    path: crate::lossy(&path),
                    needs_access: refusal_needs_access(&reason),
                    reason,
                })
                .collect();
            let roots = Arc::new(roots);
            for checked in items {
                let id = format!("d{scan_id}-{}", candidates.len());
                let item = checked.item;
                // A tool's placeholder names no file: never stat it. Reuse one
                // `symlink_metadata` call for evidence, fingerprint and scope.
                let meta = item
                    .path
                    .is_absolute()
                    .then(|| std::fs::symlink_metadata(&item.path).ok())
                    .flatten();
                ffi.total_bytes = ffi.total_bytes.saturating_add(item.size);
                ffi.candidates.push(FfiCleanCandidate {
                    id: id.clone(),
                    path: crate::lossy(&item.path),
                    size_bytes: item.size,
                    unreadable_entries: checked.unreadable.map_or(0, |u| u.entries),
                    risk: item.risk.into(),
                    evidence: candidate_evidence(&item, meta.as_ref()),
                    size_is_upper_bound: checked.size_is_upper_bound,
                    in_use_by: held_at_scan(desktop_action, &item, open_files),
                });
                let fingerprint = match desktop_action {
                    FfiDesktopAction::EmptyTrash => PathFingerprint::of_listing,
                    _ => PathFingerprint::of,
                };
                candidates.insert(
                    id,
                    StoredCandidate {
                        fingerprint: meta.as_ref().map(fingerprint),
                        keep_scope: candidate_scope(desktop_action, &item.path, meta.as_ref()),
                        item,
                        options: options.clone(),
                        roots: roots.clone(),
                        desktop_action,
                        size_is_upper_bound: checked.size_is_upper_bound,
                        // Derived once every scanned category is merged.
                        shared: SharedBlocks::default(),
                        shared_seen: checked.shared,
                        tool,
                    },
                );
            }
            ffi.unreadable = unreadable.into_iter().map(unreadable_path).collect();
        }
        CategoryOutcome::AppRunning { app } => ffi.status = FfiCategoryStatus::AppRunning { app },
        CategoryOutcome::Unavailable { reason } => {
            ffi.status = FfiCategoryStatus::Unavailable { reason }
        }
        CategoryOutcome::Failed { error } => {
            ffi.status = FfiCategoryStatus::Failed { detail: error }
        }
    }
    ffi
}

/// The items of the candidates a path covers (`StoredDiscovery::covered`):
/// moving the path moves them too, so their providers' guards and app gates
/// must hold (e.g. streaming-caches' Spotify gate on a user-caches folder).
/// Sorted so the checks run in a stable order.
fn covered_items(covered: &[(&str, &StoredCandidate)]) -> Vec<CleanItem> {
    let mut items: Vec<CleanItem> = covered
        .iter()
        .map(|(_, candidate)| candidate.item.clone())
        .collect();
    items.sort_by(|a, b| (&a.path, &a.category_id).cmp(&(&b.path, &b.category_id)));
    items
}

/// The candidates `path` carries along (`covered`) that the user did not
/// select, sorted by ID; while there is one, the path stays (PC-C3). A Safe
/// candidate at `path` itself does not count: another category listed the
/// very path the user selected. Nor does one no longer on disk: an earlier run
/// took it, and it would hold its folder until the next scan.
fn unselected_covers(
    covered: &[(&str, &StoredCandidate)],
    path: &Path,
    selected: &BTreeSet<String>,
) -> Vec<String> {
    covered
        .iter()
        .filter(|(other, candidate)| {
            !selected.contains(*other)
                && (candidate.item.risk != RiskLevel::Safe || candidate.item.path != path)
                && !is_gone(&candidate.item.path)
        })
        .map(|(other, _)| other.to_string())
        .collect()
}

/// Whether nothing is at `path` any more. A tool's placeholder names no file,
/// and a path that cannot be read counts as still there.
fn is_gone(path: &Path) -> bool {
    path.is_absolute()
        && std::fs::symlink_metadata(path)
            .is_err_and(|error| error.kind() == std::io::ErrorKind::NotFound)
}

/// The folder a Smart Clean folder scan walks (FS2): Large Files' check
/// (`folder_in_home`), never a link, since the walk and the removal both
/// refuse to go through one (`project_walk`, `checked_execute::same_file`),
/// and never `Library`, a hidden folder of the home or a package, which hold
/// tools' and apps' own files (`folder_scan_allowed`, FS15: `NotProjectFolder`).
pub(crate) fn clean_folder_root(home: &Path, root: &Path) -> Result<PathBuf, FfiError> {
    if std::fs::symlink_metadata(root).is_ok_and(|meta| meta.file_type().is_symlink()) {
        return Err(FfiError::InvalidInput {
            detail: "that is a link; choose the folder it points to".into(),
        });
    }
    let folder = folder_in_home(home, root, "Smart Clean looks only inside your home folder")?;
    if !folder_scan_allowed(home, &folder) {
        return Err(FfiError::NotProjectFolder {
            detail: "Smart Clean looks in project folders, not in Library, hidden folders or apps"
                .into(),
        });
    }
    Ok(folder)
}

/// Resolves selected IDs against the stored discovery only.
fn plan_selection(
    discovery: &StoredDiscovery,
    candidate_ids: Vec<String>,
) -> Result<Vec<(String, PlannedItem)>, FfiError> {
    let unique: BTreeSet<String> = candidate_ids.into_iter().collect();
    if unique.is_empty() {
        return Err(FfiError::InvalidInput {
            detail: "empty selection".into(),
        });
    }
    unique
        .into_iter()
        .map(|id| {
            let candidate =
                discovery
                    .candidates
                    .get(&id)
                    .ok_or_else(|| FfiError::PreviewInvalid {
                        detail: format!("unknown candidate {id}; scan again"),
                    })?;
            let path = candidate.item.path.display();
            if matches!(
                candidate.desktop_action,
                FfiDesktopAction::ReportOnly { .. }
            ) {
                return Err(FfiError::InvalidInput {
                    detail: format!("{path} is report-only on the desktop"),
                });
            }
            // Only a tool's placeholder may have no fingerprint: a requested
            // removal's, or one a tool removes that names no file.
            let fingerprint = candidate.fingerprint.clone();
            let placeholder = match candidate.desktop_action {
                FfiDesktopAction::RequestRemoval => true,
                FfiDesktopAction::RemoveWithTool => !candidate.item.path.is_absolute(),
                _ => false,
            };
            if fingerprint.is_none() && !placeholder {
                return Err(FfiError::InvalidInput {
                    detail: format!("{path} could not be inspected at discovery"),
                });
            }
            let plan = PlannedItem {
                item: candidate.item.clone(),
                fingerprint,
                roots: candidate.roots.as_ref().clone(),
                covers: Vec::new(),
                // Decided once overlaps are merged.
                removal: Removal::MoveToTrash,
                size_is_upper_bound: candidate.size_is_upper_bound,
                shared: candidate.shared.clone(),
            };
            Ok((id, plan))
        })
        .collect()
}

fn exclusion(
    kept: &[(String, PlannedItem)],
    id: String,
    plan: &PlannedItem,
    overlap: Overlap,
) -> FfiPreviewExclusion {
    let reason = match overlap {
        Overlap::Duplicate { kept: index } => FfiExclusionReason::Duplicate {
            kept_candidate_id: kept[index].0.clone(),
        },
        Overlap::Inside { kept: index } => FfiExclusionReason::InsideSelected {
            parent_candidate_id: kept[index].0.clone(),
        },
    };
    FfiPreviewExclusion {
        candidate_id: id,
        path: crate::lossy(&plan.item.path),
        reason,
    }
}

fn shown_covers_of(
    covered: &[(&str, &StoredCandidate)],
    selected: &BTreeSet<String>,
) -> Vec<FfiCoveredCandidate> {
    let mut covers: Vec<FfiCoveredCandidate> = covered
        .iter()
        .map(|(other, candidate)| FfiCoveredCandidate {
            candidate_id: other.to_string(),
            path: crate::lossy(&candidate.item.path),
            risk: candidate.item.risk.into(),
            selected: selected.contains(*other),
        })
        .collect();
    covers.sort_by(|a, b| (&a.path, &a.candidate_id).cmp(&(&b.path, &b.candidate_id)));
    covers
}

fn preview_item(id: &str, plan: &PlannedItem, covers: Vec<FfiCoveredCandidate>) -> FfiPreviewItem {
    FfiPreviewItem {
        candidate_id: id.to_string(),
        category_id: plan.item.category_id.clone(),
        path: crate::lossy(&plan.item.path),
        size_bytes: plan.item.size,
        risk: plan.item.risk.into(),
        covers,
        permanent: plan.removal != Removal::MoveToTrash,
        needs_admin: plan.removal == Removal::DeleteAsAdministrator,
        can_skip_trash: plan.removal == Removal::MoveToTrash && can_skip_trash(plan),
    }
}

fn total_size<'a>(items: impl Iterator<Item = &'a CleanItem>) -> u64 {
    items.fold(0, |sum, item| sum.saturating_add(item.size))
}

fn unreadable_path((path, unreadable): (PathBuf, Unreadable)) -> FfiUnreadablePath {
    FfiUnreadablePath {
        path: crate::lossy(&path),
        entries: unreadable.entries,
        detail: unreadable.first_error,
    }
}
