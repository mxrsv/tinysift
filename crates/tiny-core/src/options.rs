use std::path::PathBuf;

use crate::clean::providers::project_activity::BUILD_OUTPUT_SAFE_DAYS;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanOptions {
    pub min_size_mb: u64,

    pub older_than_days: u64,

    pub path: Vec<PathBuf>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ScanSort {
    /// Largest files first
    Size,
    /// Oldest files first
    Age,
    /// Lexicographic path order
    Path,
}

#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CleanOptions {
    pub category: Vec<String>,

    pub include_review: bool,

    pub include_destructive: bool,

    pub idle_days: u64,

    /// List the build output (`target/`, `node_modules`) of every project,
    /// not only projects idle for `idle_days`. The desktop sets it; the CLI
    /// never does.
    #[serde(default)]
    pub all_build_output: bool,

    /// With `all_build_output`, the days a project in git must have no
    /// edits, commits or uncommitted changes before its build output is
    /// Safe. At least `BUILD_OUTPUT_SAFE_DAYS` (`validate_options`).
    #[serde(default = "build_output_safe_days")]
    pub build_output_safe_days: u64,

    /// With `all_build_output`, ask when the work on a project stopped rather
    /// than for a clean work tree (`SafeRule::Quiet`): a merged worktree's
    /// build output is Safe after 4 hours, any linked worktree's after a day
    /// and a main checkout's after `build_output_safe_days`. Virtualenvs keep
    /// the other rule. The CLI never sets it.
    #[serde(default)]
    pub quiet_worktrees: bool,

    /// Scan the user's Trash (`trash`) even without `include_destructive`,
    /// so the desktop can offer emptying it. The CLI never sets it.
    #[serde(default)]
    pub include_trash: bool,

    /// The desktop may act on categories cleaned by their own tool
    /// (`CleanProvider::desktop_tool`). Discovery does not read it; the CLI
    /// never sets it.
    #[serde(default)]
    pub tool_commands: bool,

    /// Measure the cache folders left out because their app runs
    /// (`HeldCache::size`). It walks every file in them, which can take as
    /// long as the rest of the scan, so only a client that shows the size
    /// sets it; the CLI never does.
    #[serde(default)]
    pub measure_held: bool,

    /// Also look for web caches in the profiles a Chromium-based app keeps
    /// inside its data folder (`electron-app-caches`), and list such apps'
    /// offline copies (`app-offline-data`). The CLI sets it only when the
    /// second is named.
    #[serde(default)]
    pub web_app_profiles: bool,

    /// Read other apps' containers (`sandbox-caches`, `group-caches`). macOS
    /// asks the person when a program without Full Disk Access does that, so
    /// the desktop sets it only with the access seen on, and the CLI only
    /// when one of the two is named.
    #[serde(default)]
    pub app_containers: bool,

    /// List every pnpm store on the Mac, not only the one the first pnpm found
    /// uses (`pnpm_stores`), and prune each with a pnpm that owns it. The
    /// desktop sets it; the CLI never does.
    #[serde(default)]
    pub every_pnpm_store: bool,

    /// Offer the cache Chrome's headless runs leave behind on its own
    /// (`user-caches`), so an open Chrome does not hold it. The desktop sets
    /// it; the CLI never does.
    #[serde(default)]
    pub headless_chrome: bool,

    /// Folders of the home the person added to the project folders the
    /// build-output categories walk (`project_roots::added_roots`, which
    /// checks each again on every scan). They add to the home's own folders
    /// and change no rule. The CLI never sets it.
    #[serde(default)]
    pub project_folders: Vec<PathBuf>,

    /// Also list the simulator runtimes a simulator uses, each as Review
    /// (`simulator-runtimes`). The desktop sets it; the CLI never does.
    #[serde(default)]
    pub used_simulator_runtimes: bool,

    /// List the packages `npx` downloaded to run (`npx-packages`). The CLI
    /// sets it only when the category is named.
    #[serde(default)]
    pub npx_packages: bool,

    /// One folder to look in instead of the home's project folders: only the
    /// build-output categories (`providers::FOLDER_CATEGORY_IDS`) run, and
    /// their project walk starts here (FS1). Every rule they apply stays. The
    /// desktop sets it through `clean_discover_in`, which checks the folder
    /// is inside the home first; the CLI never sets it.
    #[serde(default)]
    pub root: Option<PathBuf>,
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UninstallOptions {
    pub shallow: bool,

    pub leftovers_only: bool,

    pub force: bool,

    /// Also list the folders named exactly as the app declares itself
    /// (`uninstall::named`). They go only when picked one by one.
    pub by_name: NameSearch,
}

/// Whether leftovers are looked up by the app's declared name too.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum NameSearch {
    Off,
    On,
    /// For a caller that sees only the top level of `/Applications` and has one
    /// answer for every item, `sift`: what the app's helpers keep is told as found
    /// by name, since an app it does not see may carry the same helper.
    Narrow,
    /// List them, each held: a folder of apps could not be read, so another
    /// app that uses the name cannot be ruled out.
    Hold,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SortBy {
    /// Least recently used first (default)
    LastUsed,
    /// Largest size first
    Size,
    /// Alphabetical
    Name,
}

impl Default for CleanOptions {
    fn default() -> Self {
        Self {
            category: Vec::new(),
            include_review: false,
            include_destructive: false,
            idle_days: 30,
            all_build_output: false,
            build_output_safe_days: BUILD_OUTPUT_SAFE_DAYS,
            quiet_worktrees: false,
            include_trash: false,
            tool_commands: false,
            measure_held: false,
            web_app_profiles: false,
            app_containers: false,
            every_pnpm_store: false,
            headless_chrome: false,
            project_folders: Vec::new(),
            used_simulator_runtimes: false,
            npx_packages: false,
            root: None,
        }
    }
}

/// Serde's default for `build_output_safe_days`.
fn build_output_safe_days() -> u64 {
    BUILD_OUTPUT_SAFE_DAYS
}

impl Default for ScanOptions {
    fn default() -> Self {
        Self {
            min_size_mb: 100,
            older_than_days: 90,
            path: Vec::new(),
        }
    }
}
