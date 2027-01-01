use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum RiskLevel {
    Safe,
    Review,
    Destructive,
}

impl RiskLevel {
    pub fn badge(&self) -> &'static str {
        match self {
            RiskLevel::Safe => "safe",
            RiskLevel::Review => "review",
            RiskLevel::Destructive => "destructive",
        }
    }
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CleanItem {
    pub category_id: String,
    pub category_label: String,
    pub path: PathBuf,
    pub size: u64,
    pub risk: RiskLevel,
    /// Facts showing why this path was offered; the desktop shows them
    /// beside the path. Empty means the category rule alone selected it.
    #[serde(default)]
    pub evidence: Vec<Evidence>,
}

impl CleanItem {
    /// Build output listed because nobody works in its project: Safe, or kept
    /// from it only by what no build gives back. A run judges the project again.
    pub(crate) fn offered_as_idle(&self) -> bool {
        self.risk == RiskLevel::Safe || self.evidence.contains(&Evidence::IdleProject)
    }
}

/// One checkable fact behind a candidate. Times are Unix seconds.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum Evidence {
    /// The path's own modification time.
    Modified { at: i64 },
    /// A project manifest (`Cargo.toml`, `package.json`, ...) and its mtime.
    ManifestModified { file: String, at: i64 },
    /// Last commit of the git work tree holding the project.
    LastCommit { at: i64 },
    /// The git work tree has no uncommitted changes.
    WorkTreeClean,
    /// The project is not inside a git work tree.
    NotGitRepo,
    /// The newest trace of work in the project: a commit, a checkout, or an
    /// edit of its manifest or of an uncommitted file. At least this recent.
    LastActivity { at: i64 },
    /// What the worktree committed is on the repository's default branch.
    MergedBranch,
    /// A running process works in the project.
    WorkedIn,
    /// The folder holds `pyvenv.cfg`, so it is a virtualenv.
    VenvMarker,
    /// Nobody works in the project any more: only `HardToRestore` or
    /// `EditedInside` beside this keeps the folder from Safe.
    IdleProject,
    /// Nothing brings the folder back quickly or exactly: an import that takes
    /// hours, or packages no lockfile names. Never offered as Safe.
    HardToRestore,
    /// Files of a `node_modules` changed after the install that wrote it.
    /// Never offered as Safe.
    EditedInside,
    /// A background job or a linked command leads into the project, or the
    /// user's jobs cannot all be read, so one may need it. Never offered as Safe.
    JobMayNeedIt,
    /// Spotlight's last-opened date.
    LastOpened { at: i64 },
    /// The app that owns the path; it was not running at scan time.
    OwningApp { name: String },
    /// No owning app could be resolved.
    OwningAppUnknown,
    /// The name looks like private data (keys, recovery codes, ...).
    Sensitive { reason: String },
    /// `xcrun simctl` reports the simulator device unavailable, with its
    /// `availabilityError` (empty when simctl gave none). `system`: what it ran
    /// (`iOS 17.0`), empty when simctl's runtime id does not say.
    SimulatorUnavailable {
        name: String,
        system: String,
        reason: String,
    },
    /// A simulator runtime image: its `runtimeIdentifier`
    /// (`com.apple.CoreSimulator.SimRuntime.iOS-26-0`), version and build.
    SimulatorRuntime {
        identifier: String,
        version: String,
        build: String,
    },
    /// Simulators of the runtime that were started before, and Xcode Previews'
    /// and test devices: they stay, and work again once it is back.
    SimulatorsUse { count: u64 },
    /// The packages `npx` made the folder for (`@acme/server`).
    NpxPackages { names: Vec<String> },
    /// One of the Trash's largest top-level items: its name in `~/.Trash`,
    /// the space it takes on disk, and when it arrived there (`None` when the
    /// volume does not record it).
    TrashEntry {
        name: String,
        bytes: u64,
        added_at: Option<i64>,
    },
    /// The Trash's other top-level items, after the listed `TrashEntry`s.
    TrashRest { count: u64, bytes: u64 },
    /// The browser and profile a browser category's folder belongs to: the
    /// browser's name and kind, the profile's key (`Default`, `Profile 1`,
    /// Firefox's `Path`; empty for Safari) and its name as the browser shows
    /// it. Kind plus key is how the app files the item under the profile
    /// the Browsers scan lists.
    BrowserProfile {
        browser: String,
        browser_kind: crate::browsers::BrowserKind,
        profile_id: String,
        profile_name: String,
    },
    /// Every name of one Ollama model (`llama3.2:latest`, `llama3.2:3b`):
    /// the tags whose manifests name exactly the same layers, so one row
    /// stands for all of them.
    ModelTags { names: Vec<String> },
    /// The project folder a coding agent's session ran in, by its last
    /// component (`tiny-cli`), decoded from the agent's folder for it. Absent
    /// when that folder's name cannot be traced back to a folder on disk.
    AgentProject { name: String },
    /// The version of the installed tool that will prune this cache (`12.18`),
    /// where more than one can be installed.
    PrunedBy { version: String },
}

/// How a category's items come back after they are moved to the Trash.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub enum ComesBack {
    /// A build or install command recreates them.
    Rebuild { command: &'static str },
    /// The tool or app downloads them again when needed.
    Redownload,
    /// The app or system writes them again on its own.
    AppRecreates,
    /// Nothing recreates them; only the Trash can restore them.
    TrashOnly,
    /// Removal is permanent (snapshots, Empty Trash).
    NotRecoverable,
}

/// What reaches a provider's execute(). Three semantics, distinct on
/// purpose so providers can't accidentally conflate them.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ExecAction {
    Trash,
    HardDelete,
    EmptyTrash,
}

/// What the user sees in the action menu. Mapped to per-provider
/// ExecAction by execute.rs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum CleanAction {
    Trash,
    HardDelete,
    DryRun,
    Cancel,
}

#[derive(Debug, Default, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExecReport {
    pub removed_paths: Vec<PathBuf>,
    /// Removal a tool accepted and finishes in the background
    /// (`xcrun simctl runtime delete`): not removed, and not freed, yet.
    #[serde(default)]
    pub removal_requested: Vec<PathBuf>,
    /// Folders a Hard delete took only part of, with the bytes it freed for
    /// good. Each is in `failed` too, with why the rest stayed.
    #[serde(default)]
    pub partly_removed: Vec<(PathBuf, u64)>,
    pub failed: Vec<(PathBuf, String)>,
    pub skipped_running_app: Option<String>,
}

impl ExecReport {
    pub fn merge(&mut self, other: ExecReport) {
        self.removed_paths.extend(other.removed_paths);
        self.removal_requested.extend(other.removal_requested);
        self.partly_removed.extend(other.partly_removed);
        self.failed.extend(other.failed);
        if self.skipped_running_app.is_none() {
            self.skipped_running_app = other.skipped_running_app;
        }
    }
}
