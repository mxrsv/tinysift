//! Records and enums the cleanup API exposes to Swift, mirroring core data.

use crate::lossy;
use tiny_core::clean::background_tool::{ToolState, ToolStop};
use tiny_core::clean::checked_execute::{ItemOutcome, SkipReason, StopReason};
use tiny_core::clean::finder_trash::TrashError;
use tiny_core::clean::providers::{ReportOnly, Section};
use tiny_core::clean::scan_context::{LockReason, LockedCache};
use tiny_core::clean::types::{ComesBack, Evidence, RiskLevel};
use tiny_core::options::CleanOptions;

use super::FfiProtectionGuard;
use crate::browsers::FfiBrowserKind;

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCleanOptions {
    /// Category IDs to scan; empty means "filter by risk flags".
    pub categories: Vec<String>,
    pub include_review: bool,
    pub include_destructive: bool,
    pub idle_days: u64,
    /// List every project's build output (`node-modules`, `rust-targets`,
    /// `build-folders`),
    /// not only projects idle for `idle_days`: a candidate is Safe when its
    /// project is in a git work tree and has no edits, commits or uncommitted
    /// changes for `build_output_safe_days`, every fact checked, and Review
    /// otherwise (outside git too). The CLI never sets it.
    #[uniffi(default = false)]
    pub all_build_output: bool,
    /// The days of `all_build_output`'s Safe rule. A scan refuses fewer than
    /// 7 (`InvalidInput`), so no value makes build output Safe sooner.
    #[uniffi(default = 7)]
    pub build_output_safe_days: u64,
    /// `all_build_output`'s Safe rule asks instead when the work on a project
    /// stopped, uncommitted files included: a merged worktree's build output
    /// is Safe after 4 hours, any linked worktree's after a day and a main
    /// checkout's after `build_output_safe_days`; never one a process works
    /// in. Virtualenvs keep the rule above.
    #[uniffi(default = false)]
    pub quiet_worktrees: bool,
    /// Also scan the user's Trash (`trash`) and offer it as a row that an
    /// explicit selection empties for good (`FfiDesktopAction::EmptyTrash`).
    /// Other Destructive categories stay report only.
    #[uniffi(default = false)]
    pub include_trash: bool,
    /// Let the app act on categories cleaned by their own tool, when the
    /// tool is found: uv, pnpm, Bun and pip caches become `MoveToTrash`
    /// (pruned by the tool with `FfiDeleteMode::Permanent`, moved to the
    /// Trash otherwise), simulator runtimes `RequestRemoval`, Homebrew,
    /// Docker and unavailable simulator devices `RemoveWithTool`. Off, they
    /// stay report only.
    #[uniffi(default = false)]
    pub tool_commands: bool,
    /// Measure the cache folders left out because their app runs
    /// (`FfiHeldCache::size_bytes`, 0 otherwise). It reads every file in them,
    /// so set it only where the size is shown.
    #[uniffi(default = false)]
    pub measure_held: bool,
    /// Also look in the web profiles apps nest in their data folders
    /// (`electron-app-caches`) and list their offline copies
    /// (`app-offline-data`).
    #[uniffi(default = false)]
    pub web_app_profiles: bool,
    /// Read other apps' containers (`sandbox-caches`, `group-caches`). Set it
    /// only with Full Disk Access seen on: without it macOS asks the person.
    /// Off, the two are not scanned even when named.
    #[uniffi(default = false)]
    pub app_containers: bool,
    /// List every pnpm store on the Mac, each pruned by a pnpm that owns it
    /// (`RemoveWithTool`, no Trash route), not only the store of the pnpm
    /// found first.
    #[uniffi(default = false)]
    pub every_pnpm_store: bool,
    /// Offer what headless Chrome runs left in the caches on its own, so an
    /// open Chrome does not hold it.
    #[uniffi(default = false)]
    pub headless_chrome: bool,
    /// Folders of the home to look for projects in besides the home's own
    /// project folders, as absolute paths. One a scan may not walk is
    /// skipped (`check_project_folders` says why).
    #[uniffi(default = [])]
    pub project_folders: Vec<String>,
    /// Also list the simulator runtimes a simulator uses, as Review
    /// candidates (`simulator-runtimes`).
    #[uniffi(default = false)]
    pub used_simulator_runtimes: bool,
    /// List the packages npx downloaded to run (`npx-packages`).
    #[uniffi(default = false)]
    pub npx_packages: bool,
}

/// One category a scan with the same options can return, known before the
/// scan. A category that does not apply on this Mac (its tool or folder is
/// absent) may still be left out of the scan's result.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCleanPlace {
    pub id: String,
    pub label: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiRisk {
    Safe,
    Review,
    Destructive,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiCategoryStatus {
    Found,
    /// The owning app is running, so the category was not scanned.
    AppRunning {
        app: String,
    },
    /// A required tool or safety probe is unavailable.
    Unavailable {
        reason: String,
    },
    Failed {
        detail: String,
    },
}

/// What the desktop may do with a category's candidates.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDesktopAction {
    /// The app may act on the candidates: a preview moves them to the Trash
    /// or, with `FfiDeleteMode::Permanent`, deletes Rebuilt automatically
    /// and Project build output for good (not a model or a cache folder no
    /// app claims, `OwningAppUnknown`), or has a cache's own tool prune it
    /// (uv, pnpm, Bun, pip with `tool_commands`).
    MoveToTrash,
    /// The Trash row (`include_trash` only): a selected row is emptied for
    /// good through Finder, in either delete mode. Never preselected
    /// (Destructive).
    EmptyTrash,
    /// Simulator runtimes (`tool_commands` only): the category's own tool
    /// removes each selected item for good in either delete mode, and
    /// finishes in the background, so the result says it was requested.
    RequestRemoval,
    /// Homebrew's cleanup, Docker's prunes and unavailable simulator devices
    /// (`tool_commands` only): the category's own tool removes each selected
    /// item for good now, in either delete mode (no Trash route). It counts
    /// in the figures unless `prunes` says its size is only a ceiling.
    RemoveWithTool,
    /// Deleted for good as administrator, in either delete mode, after one
    /// macOS authentication dialog per Clean. No category is routed here any
    /// more: macOS denies that deletion even as root, so root-owned categories
    /// are `ReportOnly { NeedsAdministrator }`. Kept for the app's contract.
    DeleteAsAdministrator,
    /// Shown for information; the app does not act on it (`reason` says why).
    ReportOnly { reason: FfiReportOnlyReason },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiReportOnlyReason {
    /// Permanent deletion or Empty Trash.
    Destructive,
    /// Cleanup is a tool command (e.g. `docker image prune`), not a
    /// per-path move to Trash.
    NotPerPathTrash,
    /// The selection rule can flag data still in use (app-orphans).
    UnreliableMatch,
    /// Root owns these and macOS denies their deletion to the app, even
    /// after an administrator's authentication (system simulator caches).
    NeedsAdministrator,
    /// Xcode is not installed, so only System Settings > General > Storage
    /// removes these simulator runtimes (`simulator-runtime-images`).
    XcodeNotInstalled,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiUnreadablePath {
    pub path: String,
    pub entries: u64,
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCleanCandidate {
    /// Opaque; valid only for the discovery that returned it.
    pub id: String,
    pub path: String,
    pub size_bytes: u64,
    /// Entries the size walk could not read; non-zero makes `size_bytes` a
    /// lower bound.
    pub unreadable_entries: u64,
    pub risk: FfiRisk,
    /// Why this path was offered; never empty for a discovered candidate.
    pub evidence: Vec<FfiEvidence>,
    /// The volume could not tell which blocks other files share, so
    /// `size_bytes` counts them all: deleting frees at most that ("up to").
    #[uniffi(default = false)]
    pub size_is_upper_bound: bool,
    /// The name of a running process that held this path or something inside
    /// it when the scan ended: its executable, its working folder or an open
    /// file (`open_files.rs`). A Clean would skip the candidate as
    /// `HeldByProcess`, so a client does not tick it for the user. `None`
    /// when no readable process did, and for a candidate the app does not
    /// move or delete itself (a tool's, the Trash row's, report-only). It is
    /// a floor, as the check before a removal is.
    #[uniffi(default = None)]
    pub in_use_by: Option<String>,
}

/// One checkable fact behind a candidate; Swift writes the copy. Times are
/// Unix seconds.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiEvidence {
    Modified {
        at: i64,
    },
    ManifestModified {
        file: String,
        at: i64,
    },
    LastCommit {
        at: i64,
    },
    WorkTreeClean,
    NotGitRepo,
    /// The newest trace of work in the project: a commit, a checkout, or an
    /// edit of its manifest or of an uncommitted file. At least this recent.
    LastActivity {
        at: i64,
    },
    /// What the worktree committed is on the repository's default branch.
    MergedBranch,
    /// A running process works in the project.
    WorkedIn,
    VenvMarker,
    /// Nobody works in the project any more: only `HardToRestore` or
    /// `EditedInside` beside this keeps the folder from Safe.
    IdleProject,
    /// Nothing brings the folder back quickly or exactly.
    HardToRestore,
    /// Files of a `node_modules` changed after the install that wrote it.
    EditedInside,
    /// A background job or a linked command may need the folder.
    JobMayNeedIt,
    LastOpened {
        at: i64,
    },
    OwningApp {
        name: String,
    },
    OwningAppUnknown,
    Sensitive {
        reason: String,
    },
    /// `system`: what it ran (`iOS 17.0`), or empty.
    SimulatorUnavailable {
        name: String,
        system: String,
        reason: String,
    },
    /// A simulator runtime image: `runtimeIdentifier`, version and build.
    SimulatorRuntime {
        identifier: String,
        version: String,
        build: String,
    },
    /// One of the Trash's largest top-level items, largest first: its name
    /// in `~/.Trash`, its allocated bytes, and when it was added (Unix
    /// seconds; `None` when the volume does not record it).
    TrashEntry {
        name: String,
        bytes: u64,
        added_at: Option<i64>,
    },
    /// The Trash's other top-level items.
    TrashRest {
        count: u64,
        bytes: u64,
    },
    /// The browser and profile a browser category's folder belongs to:
    /// the browser's name and kind, the profile's key (empty for Safari)
    /// and its name as the browser shows it. `kind` plus `profile_id`
    /// match an `FfiBrowser.kind` and `FfiBrowserProfile.id` of
    /// `browsers_scan`, so the Browsers page files the item under its
    /// profile.
    BrowserProfile {
        browser: String,
        kind: FfiBrowserKind,
        profile_id: String,
        profile_name: String,
    },
    /// Every name of one Ollama model: the tags naming exactly the same
    /// layers, shown as one row.
    ModelTags {
        names: Vec<String>,
    },
    /// The project folder an agent transcript's session ran in, by its last
    /// component; absent when it cannot be told.
    AgentProject {
        name: String,
    },
    /// How many simulators use the runtime; they stay and work again once it
    /// is back.
    SimulatorsUse {
        count: u64,
    },
    /// The packages npx made the folder for.
    NpxPackages {
        names: Vec<String>,
    },
    /// The version of the installed tool that will prune this cache
    /// (`12.18`), where more than one can be installed.
    PrunedBy {
        version: String,
    },
}

/// How a category's items come back after a move to Trash.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiComesBack {
    Rebuild { command: String },
    Redownload,
    AppRecreates,
    TrashOnly,
    NotRecoverable,
}

/// The desktop section of a category's movable items, by what the user can
/// expect after cleanup. Report-only categories are grouped by
/// `desktop_action` instead.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCleanSection {
    /// A tool or app recreates them ("Rebuilt automatically").
    Rebuilt,
    /// Build output inside projects: `rust-targets`, `node-modules`,
    /// `build-folders` ("Project build output").
    BuildOutput,
    /// Nothing recreates them ("Your files").
    YourFiles,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCleanCategory {
    pub id: String,
    pub label: String,
    /// Why this category's items are candidates; English diagnostic text
    /// Swift may show or replace with its own copy.
    pub inclusion_reason: String,
    /// `dev`, `user-storage` or `system`; `None` for an unregistered ID.
    pub family: Option<String>,
    pub risk: FfiRisk,
    pub status: FfiCategoryStatus,
    pub desktop_action: FfiDesktopAction,
    pub candidates: Vec<FfiCleanCandidate>,
    pub total_bytes: u64,
    /// Listing or search paths with unreadable entries.
    pub unreadable: Vec<FfiUnreadablePath>,
    /// Paths the provider found but that are never offered: the root, the
    /// home folder or its ancestors, tool output outside the home folder, or
    /// build output whose tracked files git could not list, or whose
    /// `deploy/` holds a program keypair or could not be read.
    pub refused: Vec<FfiRefusedPath>,
    /// `None` for an unregistered ID.
    pub comes_back: Option<FfiComesBack>,
    /// `None` for an unregistered ID.
    #[uniffi(default = None)]
    pub section: Option<FfiCleanSection>,
    /// The candidates are deleted as administrator (a lock marker): only
    /// with `FfiDesktopAction::DeleteAsAdministrator`, so never at present.
    #[uniffi(default = false)]
    pub needs_admin: bool,
    /// The category's own tool removes it when the run removes it for good,
    /// and its size is only a ceiling: a prune keeps what is still
    /// referenced (a uv or pnpm cache), a tool without a dry run purges a
    /// cache (Bun, pip), Docker's Reclaimable also counts images its
    /// filtered prune keeps. It frees at most the candidates' sizes, often
    /// far less, and is never part of a sure figure.
    #[uniffi(default = false)]
    pub prunes: bool,
    /// Folders left out because their app runs. None is a candidate and no
    /// total counts one: only a scan after the app quits offers it.
    #[uniffi(default = [])]
    pub held: Vec<FfiHeldCache>,
    /// Caches nothing can clean safely now, with why. None is a candidate and
    /// no total counts one.
    #[uniffi(default = [])]
    pub locked: Vec<FfiLockedCache>,
}

/// A cache a scan found and measured but does not offer.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiLockedCache {
    pub path: String,
    pub reason: FfiLockReason,
    pub size_bytes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLockReason {
    /// No installed pnpm names this store as its own.
    NoMatchingPnpm,
    /// A project that uses the store is on a drive that is not connected.
    DriveDisconnected { drive: String },
    /// Chrome runs without a window.
    HeadlessChromeRunning,
    /// A program in it runs.
    PackageRunning,
    /// Something in it changed less than a day ago.
    UsedRecently,
    /// A safety check gave no answer.
    Unknown { detail: String },
}

impl From<LockedCache> for FfiLockedCache {
    fn from(cache: LockedCache) -> Self {
        Self {
            path: cache.path.to_string_lossy().into_owned(),
            reason: match cache.reason {
                LockReason::NoMatchingPnpm => FfiLockReason::NoMatchingPnpm,
                LockReason::DriveDisconnected { drive } => {
                    FfiLockReason::DriveDisconnected { drive }
                }
                LockReason::HeadlessChromeRunning => FfiLockReason::HeadlessChromeRunning,
                LockReason::PackageRunning => FfiLockReason::PackageRunning,
                LockReason::UsedRecently => FfiLockReason::UsedRecently,
                LockReason::Unknown { detail } => FfiLockReason::Unknown { detail },
            },
            size_bytes: cache.size,
        }
    }
}

/// A cache folder left out of a scan because `process` was running.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHeldCache {
    pub path: String,
    /// The process name found running, as in `FfiCategoryStatus::AppRunning`.
    pub process: String,
    /// What the folder held at the scan; the app may still be writing to it.
    /// 0 unless the scan asked with `FfiCleanOptions::measure_held`.
    pub size_bytes: u64,
}

/// What can be done about a background tool that holds a cache.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiToolState {
    /// It runs, and no build that may use it does.
    Stoppable,
    /// A build that may use it runs: stopping the tool could fail it.
    InUse {
        by: String,
    },
    NotRunning,
    /// It runs, and it is no tool TinySift stops or its command was not found.
    Unsupported,
    /// A process check gave no answer, so nothing may be stopped.
    Unknown {
        detail: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiToolStop {
    /// No process of that name is left.
    Stopped,
    /// Nothing was run, and why.
    Refused {
        state: FfiToolState,
    },
    /// The command ran and the tool is still there.
    StillRunning,
    Failed {
        detail: String,
    },
}

impl From<ToolState> for FfiToolState {
    fn from(state: ToolState) -> Self {
        match state {
            ToolState::Stoppable => Self::Stoppable,
            ToolState::InUse { by } => Self::InUse { by },
            ToolState::NotRunning => Self::NotRunning,
            ToolState::Unsupported => Self::Unsupported,
            ToolState::Unknown { detail } => Self::Unknown { detail },
        }
    }
}

impl From<ToolStop> for FfiToolStop {
    fn from(stop: ToolStop) -> Self {
        match stop {
            ToolStop::Stopped => Self::Stopped,
            ToolStop::Refused(state) => Self::Refused {
                state: state.into(),
            },
            ToolStop::StillRunning => Self::StillRunning,
            ToolStop::Failed { detail } => Self::Failed { detail },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiRefusedPath {
    pub path: String,
    /// English diagnostic text.
    pub reason: String,
    /// macOS keeps the path private, and Full Disk Access lifts that; false
    /// when a safety check refused it.
    #[uniffi(default = false)]
    pub needs_access: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiDiscovery {
    pub discovery_id: String,
    pub categories: Vec<FfiCleanCategory>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPreviewItem {
    pub candidate_id: String,
    pub category_id: String,
    pub path: String,
    pub size_bytes: u64,
    pub risk: FfiRisk,
    /// Other discovered candidates at this path or inside it, selected or
    /// not, sorted by path. Moving this item moves them too.
    pub covers: Vec<FfiCoveredCandidate>,
    /// Removed for good: deleted, pruned by its tool, removal requested from
    /// its tool, or the Trash row emptied. False means moved to the Trash.
    #[uniffi(default = false)]
    pub permanent: bool,
    /// Deleted as administrator, behind the run's one authentication dialog
    /// (a lock marker). Always `permanent`.
    #[uniffi(default = false)]
    pub needs_admin: bool,
    /// Moves to the Trash, and `clean_remove_for_good` may delete it for
    /// good instead when the person asks. Never with `permanent`.
    #[uniffi(default = false)]
    pub can_skip_trash: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCoveredCandidate {
    pub candidate_id: String,
    pub path: String,
    pub risk: FfiRisk,
    pub selected: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiExclusionReason {
    /// Another selected category found the same path.
    Duplicate { kept_candidate_id: String },
    /// A selected ancestor moves this path with it.
    InsideSelected { parent_candidate_id: String },
    /// Moving this path would also move candidates the user did not select
    /// (PC-C3): any inside it, or a Review-risk one at the same path. It goes
    /// only when all of them are selected.
    CoversUnselected { candidate_ids: Vec<String> },
    /// A saved "always keep" rule holds this path (or Tiny's own storage, or
    /// whether a rule applies could not be decided). Not a Review risk: only
    /// removing the rule (or fixing the store) lets it move. Its selected
    /// siblings stay in the preview.
    Protected { held_by: FfiProtectionGuard },
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPreviewExclusion {
    pub candidate_id: String,
    pub path: String,
    pub reason: FfiExclusionReason,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPreview {
    pub preview_id: String,
    pub items: Vec<FfiPreviewItem>,
    pub excluded: Vec<FfiPreviewExclusion>,
    /// Sum of `items` sizes as measured at discovery. Not freed space.
    pub bytes_selected: u64,
    pub expires_in_seconds: u64,
    /// What the deleted items and the Trash row surely free together: their
    /// sizes, plus blocks they share only with each other (hard links, APFS
    /// clones) counted once. Prunes are left out (`bytes_prune_up_to`), and
    /// so are moves and requested removals. Report-only candidates are never
    /// in a preview.
    #[uniffi(default = 0)]
    pub bytes_to_free: u64,
    /// `bytes_to_free` counts blocks the volume could not show as unshared
    /// ("up to").
    #[uniffi(default = false)]
    pub bytes_to_free_is_upper_bound: bool,
    /// Sum of the sizes of the items moved to the Trash, which frees nothing
    /// until the Trash is emptied.
    #[uniffi(default = 0)]
    pub bytes_to_trash: u64,
    /// Sum of the sizes of the items whose removal a tool is asked for
    /// (simulator runtimes): neither freed nor moved when the run ends.
    #[uniffi(default = 0)]
    pub bytes_requested: u64,
    /// Sum of the sizes of the items deleted as administrator, part of
    /// `bytes_to_free`. Non-zero means the run shows the authentication
    /// dialog once, before anything changes.
    #[uniffi(default = 0)]
    pub bytes_needing_admin: u64,
    /// Sum of the sizes whose own tool removes them without an estimate
    /// (`FfiCleanCategory::prunes`: uv, pnpm, Bun, pip, Docker). It frees
    /// "up to" this, often far less, and is never part of `bytes_to_free`.
    #[uniffi(default = 0)]
    pub bytes_prune_up_to: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiTrashFailure {
    AutomationDenied,
    TrashFailed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSkipReason {
    ReportOnly,
    UnknownCategory,
    Missing,
    Symlink,
    /// Replaced or edited since discovery.
    Changed,
    /// What had to stay for it (a duplicate's keeper, a copy's original, an
    /// archive's unpacked copy) moved, changed, vanished or is no longer on
    /// this Mac, so it stayed too.
    KeeperChanged,
    OutsideScanRoots,
    /// The root, the home folder or an ancestor, a tool-reported path
    /// outside the home folder, or anything in `/System`.
    ProtectedPath,
    /// On another volume than the home folder, where Finder may delete
    /// permanently instead of moving to Trash.
    NotOnHomeVolume,
    ProviderGuard,
    AppRunning,
    /// A required safety check could not run.
    SafetyCheckUnavailable,
    /// A saved "always keep" rule covers it. `detail` is the rule's path.
    Kept,
    /// It would carry a kept path along, found by the scan or not. `detail`
    /// is that path.
    HoldsKept,
    /// Whether a saved rule covers it could not be decided; `detail` says why.
    KeepUncertain,
    /// A running process holds it or something inside it: its executable,
    /// its working folder or an open file. `detail` is that process's name,
    /// which is not always an app's: a shell or a background helper holds
    /// files too, and cannot be quit from the Dock.
    HeldByProcess,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiItemOutcome {
    MovedToTrash,
    /// The source is re-checked after the failure; nothing else is tried.
    Failed {
        reason: FfiTrashFailure,
        detail: String,
        source_still_present: bool,
    },
    Skipped {
        reason: FfiSkipReason,
        /// The guard message, app name, failed check or kept path, when there
        /// is one.
        detail: Option<String>,
    },
    NotAttempted,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiStopReason {
    Cancelled,
    AutomationDenied,
    /// The saved "always keep" rules changed while the run was moving
    /// items; the rest were not attempted.
    ProtectionChanged,
    /// The saved rules could not be read again mid-run; the rest were not
    /// attempted.
    ProtectionUnavailable {
        detail: String,
    },
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiItemResult {
    pub candidate_id: String,
    pub category_id: String,
    pub path: String,
    pub size_bytes: u64,
    pub outcome: FfiItemOutcome,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiExecReport {
    /// One entry per preview item, in preview order.
    pub results: Vec<FfiItemResult>,
    /// Discovery-time sizes of every preview item.
    pub bytes_selected: u64,
    /// Discovery-time sizes of the moved items. Trash keeps them on disk,
    /// so this is not freed space.
    pub bytes_moved_to_trash: u64,
    pub moved_count: u64,
    pub failed_count: u64,
    pub skipped_count: u64,
    pub not_attempted_count: u64,
    pub stopped: Option<FfiStopReason>,
}

impl From<FfiCleanOptions> for CleanOptions {
    fn from(options: FfiCleanOptions) -> Self {
        Self {
            category: options.categories,
            include_review: options.include_review,
            include_destructive: options.include_destructive,
            idle_days: options.idle_days,
            all_build_output: options.all_build_output,
            build_output_safe_days: options.build_output_safe_days,
            quiet_worktrees: options.quiet_worktrees,
            include_trash: options.include_trash,
            tool_commands: options.tool_commands,
            measure_held: options.measure_held,
            web_app_profiles: options.web_app_profiles,
            app_containers: options.app_containers,
            every_pnpm_store: options.every_pnpm_store,
            headless_chrome: options.headless_chrome,
            project_folders: options
                .project_folders
                .into_iter()
                .map(Into::into)
                .collect(),
            used_simulator_runtimes: options.used_simulator_runtimes,
            npx_packages: options.npx_packages,
            // Only `clean_discover_in` sets a folder, once it checked it.
            root: None,
        }
    }
}

impl From<Evidence> for FfiEvidence {
    fn from(evidence: Evidence) -> Self {
        match evidence {
            Evidence::Modified { at } => Self::Modified { at },
            Evidence::ManifestModified { file, at } => Self::ManifestModified { file, at },
            Evidence::LastCommit { at } => Self::LastCommit { at },
            Evidence::WorkTreeClean => Self::WorkTreeClean,
            Evidence::NotGitRepo => Self::NotGitRepo,
            Evidence::LastActivity { at } => Self::LastActivity { at },
            Evidence::MergedBranch => Self::MergedBranch,
            Evidence::WorkedIn => Self::WorkedIn,
            Evidence::VenvMarker => Self::VenvMarker,
            Evidence::IdleProject => Self::IdleProject,
            Evidence::HardToRestore => Self::HardToRestore,
            Evidence::EditedInside => Self::EditedInside,
            Evidence::JobMayNeedIt => Self::JobMayNeedIt,
            Evidence::LastOpened { at } => Self::LastOpened { at },
            Evidence::OwningApp { name } => Self::OwningApp { name },
            Evidence::OwningAppUnknown => Self::OwningAppUnknown,
            Evidence::Sensitive { reason } => Self::Sensitive { reason },
            Evidence::SimulatorUnavailable {
                name,
                system,
                reason,
            } => Self::SimulatorUnavailable {
                name,
                system,
                reason,
            },
            Evidence::SimulatorRuntime {
                identifier,
                version,
                build,
            } => Self::SimulatorRuntime {
                identifier,
                version,
                build,
            },
            Evidence::TrashEntry {
                name,
                bytes,
                added_at,
            } => Self::TrashEntry {
                name,
                bytes,
                added_at,
            },
            Evidence::TrashRest { count, bytes } => Self::TrashRest { count, bytes },
            Evidence::BrowserProfile {
                browser,
                browser_kind,
                profile_id,
                profile_name,
            } => Self::BrowserProfile {
                browser,
                kind: browser_kind.into(),
                profile_id,
                profile_name,
            },
            Evidence::ModelTags { names } => Self::ModelTags { names },
            Evidence::AgentProject { name } => Self::AgentProject { name },
            Evidence::SimulatorsUse { count } => Self::SimulatorsUse { count },
            Evidence::NpxPackages { names } => Self::NpxPackages { names },
            Evidence::PrunedBy { version } => Self::PrunedBy { version },
        }
    }
}

impl From<ComesBack> for FfiComesBack {
    fn from(comes_back: ComesBack) -> Self {
        match comes_back {
            ComesBack::Rebuild { command } => Self::Rebuild {
                command: command.to_string(),
            },
            ComesBack::Redownload => Self::Redownload,
            ComesBack::AppRecreates => Self::AppRecreates,
            ComesBack::TrashOnly => Self::TrashOnly,
            ComesBack::NotRecoverable => Self::NotRecoverable,
        }
    }
}

impl From<Section> for FfiCleanSection {
    fn from(section: Section) -> Self {
        match section {
            Section::Rebuilt => Self::Rebuilt,
            Section::BuildOutput => Self::BuildOutput,
            Section::YourFiles => Self::YourFiles,
        }
    }
}

impl From<RiskLevel> for FfiRisk {
    fn from(risk: RiskLevel) -> Self {
        match risk {
            RiskLevel::Safe => Self::Safe,
            RiskLevel::Review => Self::Review,
            RiskLevel::Destructive => Self::Destructive,
        }
    }
}

impl From<ReportOnly> for FfiReportOnlyReason {
    fn from(reason: ReportOnly) -> Self {
        match reason {
            ReportOnly::Destructive => Self::Destructive,
            ReportOnly::NotPerPathTrash => Self::NotPerPathTrash,
            ReportOnly::UnreliableMatch => Self::UnreliableMatch,
            ReportOnly::NeedsAdministrator => Self::NeedsAdministrator,
            ReportOnly::XcodeNotInstalled => Self::XcodeNotInstalled,
        }
    }
}

impl From<StopReason> for FfiStopReason {
    fn from(reason: StopReason) -> Self {
        match reason {
            // `FfiRemovalReport.authentication_cancelled` tells them apart.
            StopReason::Cancelled | StopReason::AuthenticationCancelled => Self::Cancelled,
            StopReason::AutomationDenied => Self::AutomationDenied,
            StopReason::ProtectionChanged => Self::ProtectionChanged,
            StopReason::ProtectionUnavailable(detail) => Self::ProtectionUnavailable { detail },
        }
    }
}

impl From<ItemOutcome> for FfiItemOutcome {
    fn from(outcome: ItemOutcome) -> Self {
        match outcome {
            ItemOutcome::MovedToTrash => Self::MovedToTrash,
            ItemOutcome::Failed {
                error,
                source_present,
            } => {
                let (reason, detail) = match error {
                    TrashError::AutomationDenied(d) => (FfiTrashFailure::AutomationDenied, d),
                    TrashError::Failed(d) | TrashError::Os { detail: d, .. } => {
                        (FfiTrashFailure::TrashFailed, d)
                    }
                };
                Self::Failed {
                    reason,
                    detail,
                    source_still_present: source_present,
                }
            }
            ItemOutcome::Skipped(reason) => {
                let (reason, detail) = skip_reason(reason);
                Self::Skipped { reason, detail }
            }
            ItemOutcome::NotAttempted => Self::NotAttempted,
            // `clean_execute` refuses a preview that removes anything for
            // good, and uninstall only moves to the Trash.
            ItemOutcome::Deleted
            | ItemOutcome::TrashEmptied
            | ItemOutcome::DeleteFailed { .. }
            | ItemOutcome::Pruned { .. }
            | ItemOutcome::RemovalRequested
            | ItemOutcome::ToolFailed { .. } => {
                unreachable!("a Trash-only run reported a permanent removal")
            }
        }
    }
}

pub(super) fn skip_reason(reason: SkipReason) -> (FfiSkipReason, Option<String>) {
    match reason {
        SkipReason::ReportOnly => (FfiSkipReason::ReportOnly, None),
        SkipReason::UnknownCategory => (FfiSkipReason::UnknownCategory, None),
        SkipReason::Missing => (FfiSkipReason::Missing, None),
        SkipReason::Symlink => (FfiSkipReason::Symlink, None),
        SkipReason::Changed => (FfiSkipReason::Changed, None),
        SkipReason::KeeperChanged => (FfiSkipReason::KeeperChanged, None),
        SkipReason::OutsideRoots => (FfiSkipReason::OutsideScanRoots, None),
        SkipReason::ProtectedPath(d) => (FfiSkipReason::ProtectedPath, Some(d)),
        SkipReason::NotOnHomeVolume => (FfiSkipReason::NotOnHomeVolume, None),
        SkipReason::ProviderGuard(d) => (FfiSkipReason::ProviderGuard, Some(d)),
        SkipReason::AppRunning(app) => (FfiSkipReason::AppRunning, Some(app)),
        SkipReason::InUse { holder } => (FfiSkipReason::HeldByProcess, Some(holder)),
        SkipReason::SafetyCheckFailed(d) => (FfiSkipReason::SafetyCheckUnavailable, Some(d)),
        SkipReason::Kept { rule_path } => (FfiSkipReason::Kept, Some(lossy(&rule_path))),
        SkipReason::HoldsKept { rule_path } => (FfiSkipReason::HoldsKept, Some(lossy(&rule_path))),
        SkipReason::KeepUncertain(d) => (FfiSkipReason::KeepUncertain, Some(d)),
    }
}
