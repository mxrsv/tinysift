use crate::engine_error;
use crate::error::Result;
use crate::runner::{CommandOutcome, CommandRunner, RealRunner, TOOL_TIMEOUT};
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;
use std::sync::Arc;

use super::fs_safe::{dir_size_checked, list_children};
use super::open_files::Running;
use super::scan_context::ScanContext;
use super::types::{CleanItem, ComesBack, ExecAction, ExecReport, RiskLevel};

pub(crate) use project_roots::dev_search_roots;
pub use tool_command::DesktopTool;

pub mod agent_releases;
pub mod agent_transcripts;
pub mod ai_models;
pub mod android_sdk;
pub mod app_containers;
pub mod app_offline_data;
pub mod app_orphans;
pub mod browser_caches;
pub mod browser_offline_data;
pub mod browser_profiles;
pub mod build_folders;
pub(crate) mod build_guards;
pub mod chat_caches;
pub mod codex_releases;
pub mod crash_reports;
pub mod dev_caches;
pub mod dev_tool_caches;
pub mod device_updates;
pub mod docker;
pub mod dot_cache;
pub mod downloads_old;
pub mod electron_app_caches;
pub mod font_quicklook_caches;
pub mod go_cache;
pub mod gradle_maven;
mod headless_chrome;
pub mod homebrew;
pub mod ios_simulators;
pub mod jetbrains;
pub(crate) mod launch_agents;
pub mod mail_attachments;
mod never_cache;
pub mod node_modules;
pub mod npx_packages;
pub mod ollama_models;
mod pnpm_stores;
pub mod project_activity;
pub(crate) mod project_quiet;
pub mod project_roots;
pub mod project_walk;
pub mod purged_caches;
pub mod python_caches;
pub mod quarantine;
pub mod rust_targets;
pub mod screenshots_old;
pub mod simulator_devices;
pub mod simulator_runtime_images;
pub mod simulator_runtimes;
pub mod streaming_caches;
pub mod system_simulator_caches;
pub mod test_browsers;
pub mod time_machine_local;
pub mod tool_command;
pub mod toolchains;
pub mod trash;
pub mod user_caches;
pub mod user_logs;
pub mod vscode;
mod web_profiles;
pub mod xcode;

/// Top-level grouping for the hierarchical picker. Source of truth lives in
/// `category_family()` below — providers must not declare their own family.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Family {
    Dev,
    UserStorage,
    System,
}

impl Family {
    pub fn id(&self) -> &'static str {
        match self {
            Family::Dev => "dev",
            Family::UserStorage => "user-storage",
            Family::System => "system",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Family::Dev => "Dev caches",
            Family::UserStorage => "User storage",
            Family::System => "System leftovers",
        }
    }
}

/// Maps a category id to its family. Panics on unknown id — every id in
/// `known_category_ids()` MUST be covered (verified by test below).
pub fn category_family(category_id: &str) -> Family {
    match category_id {
        // Dev family
        "cargo" | "npm" | "pnpm" | "yarn" | "uv" | "bun-cache" | "pip-cache" | "npx-packages" => {
            Family::Dev
        }
        "puppeteer" | "huggingface" | "codex-runtimes" | "codex-releases" => Family::Dev,
        "playwright" | "cypress" => Family::Dev,
        "agent-releases" | "agent-transcripts" | "agent-logs" => Family::Dev,
        "lmstudio-models" | "ollama-models" => Family::Dev,
        "node-modules" | "python-caches" | "rust-targets" | "build-folders" => Family::Dev,
        "gradle-maven" | "jetbrains" | "vscode" => Family::Dev,
        "ios-simulators" | "simulator-devices" | "android-sdk" => Family::Dev,
        "system-simulator-caches" | "simulator-runtimes" | "simulator-runtime-images" => {
            Family::Dev
        }
        "go-cache" | "homebrew" | "docker" | "docker-volumes" => Family::Dev,
        "dev-tool-caches" | "conda-cache" => Family::Dev,
        "nvm-versions" | "rustup-toolchains" => Family::Dev,
        "xcode-derived" | "xcode-archives" | "xcode-devicesupport" | "xcode-previews" => {
            Family::Dev
        }
        "xcode-caches" => Family::Dev,
        // UserStorage family
        "downloads-old" | "screenshots-old" | "mail-attachments" => Family::UserStorage,
        "device-updates" => Family::UserStorage,
        "streaming-caches" | "chat-caches" | "browser-caches" => Family::UserStorage,
        "browser-offline-data" | "browser-profiles" => Family::UserStorage,
        // System family
        "user-logs" | "user-caches" | "trash" => Family::System,
        "electron-app-caches" => Family::System,
        "sandbox-caches" | "group-caches" => Family::System,
        "app-offline-data" => Family::UserStorage,
        "quarantine" | "crash-reports" | "font-quicklook-caches" => Family::System,
        "app-orphans" | "time-machine-local" => Family::System,
        "macos-installers" => Family::System,
        other => panic!("unknown category id: {}", other),
    }
}

/// Whether a refusal's `reason` is one Full Disk Access lifts, so a client can
/// offer it: macOS keeps that folder private, and no safety check refused it.
pub fn refusal_needs_access(reason: &str) -> bool {
    reason == browser_caches::SAFARI_REFUSED
}

/// How a category's items come back after a move to Trash. `None` for an
/// id outside `known_category_ids()`. It decides the desktop section
/// (`category_section`).
pub fn comes_back(category_id: &str) -> Option<ComesBack> {
    let rebuild = |command| Some(ComesBack::Rebuild { command });
    match category_id {
        "cargo" | "npm" | "pnpm" | "yarn" | "gradle-maven" | "android-sdk" | "docker"
        | "homebrew" => Some(ComesBack::Redownload),
        "streaming-caches" | "chat-caches" => Some(ComesBack::Redownload),
        "uv" | "bun-cache" | "pip-cache" | "npx-packages" => Some(ComesBack::Redownload),
        "dev-tool-caches" | "conda-cache" => Some(ComesBack::Redownload),
        "nvm-versions" | "rustup-toolchains" => Some(ComesBack::Redownload),
        "huggingface" | "codex-runtimes" | "codex-releases" => Some(ComesBack::Redownload),
        "agent-releases" => Some(ComesBack::Redownload),
        "agent-logs" => Some(ComesBack::AppRecreates),
        // Only the Trash gives back a conversation (I1).
        "agent-transcripts" => Some(ComesBack::TrashOnly),
        "lmstudio-models" | "ollama-models" => Some(ComesBack::Redownload),
        "simulator-runtimes" | "simulator-runtime-images" => Some(ComesBack::Redownload),
        "device-updates" | "macos-installers" => Some(ComesBack::Redownload),
        "puppeteer" => rebuild("npx puppeteer browsers install"),
        "playwright" => rebuild("npx playwright install"),
        "cypress" => rebuild("npx cypress install"),
        "node-modules" => rebuild("npm, pnpm or yarn install"),
        "python-caches" => rebuild("python -m venv, then pip install"),
        "rust-targets" => rebuild("cargo build"),
        "build-folders" => rebuild("Build the project again"),
        "go-cache" => rebuild("go build"),
        "xcode-derived" => rebuild("Build in Xcode"),
        "user-logs" | "user-caches" | "jetbrains" | "vscode" | "ios-simulators" => {
            Some(ComesBack::AppRecreates)
        }
        "electron-app-caches" => Some(ComesBack::AppRecreates),
        "sandbox-caches" | "group-caches" => Some(ComesBack::AppRecreates),
        "xcode-devicesupport" | "browser-caches" | "quarantine" | "crash-reports" => {
            Some(ComesBack::AppRecreates)
        }
        "browser-profiles" => Some(ComesBack::AppRecreates),
        "font-quicklook-caches" | "system-simulator-caches" | "xcode-previews" => {
            Some(ComesBack::AppRecreates)
        }
        "xcode-caches" => Some(ComesBack::AppRecreates),
        // A device that cannot boot; Xcode creates devices for an installed
        // runtime again.
        "simulator-devices" => Some(ComesBack::AppRecreates),
        "xcode-archives" | "downloads-old" | "screenshots-old" | "mail-attachments" => {
            Some(ComesBack::TrashOnly)
        }
        "app-orphans" => Some(ComesBack::TrashOnly),
        // Sites download their offline copies again, but files a user
        // saved for offline reading are gone: only the Trash restores them.
        "browser-offline-data" | "app-offline-data" => Some(ComesBack::TrashOnly),
        "time-machine-local" | "trash" | "docker-volumes" => Some(ComesBack::NotRecoverable),
        _ => None,
    }
}

/// Categories that go to the Trash in Permanent mode too, although a
/// download brings most of their items back: a model imported or built on
/// this Mac does not download again (AM5), and a macOS installer takes hours
/// to download again, so a mistaken Clean must stay one Put Back away. A package
/// npx downloaded may keep its own data beside its code (an MCP server's
/// memory file), which no download brings back. Single
/// items go there too when no app claims them (`Evidence::OwningAppUnknown`,
/// in `removal_for`).
pub fn trash_in_every_mode(category_id: &str) -> bool {
    matches!(
        category_id,
        ai_models::HUGGING_FACE_ID
            | ai_models::LM_STUDIO_ID
            | device_updates::INSTALLERS_ID
            | npx_packages::ID
    )
}

/// Single items that go to the Trash in every mode although their category
/// is deleted in Permanent mode: an installer's backup of a replaced agent
/// release (owner, 2026-11-30).
pub fn item_trash_only(item: &CleanItem) -> bool {
    agent_releases::is_backup_item(item)
}

/// Your files that Clean may delete for good when the person ticks the box
/// for it on that Clean's confirmation (docs/specs/2026-12-26-delete-for-good.md).
/// Deny by default: only categories that list single files a person knows by
/// name. Xcode archives and saved offline data are folders whose contents the
/// confirmation could not name, so they stay in the Trash.
pub fn may_skip_trash(category_id: &str) -> bool {
    matches!(
        category_id,
        "downloads-old" | "screenshots-old" | "mail-attachments"
    )
}

/// The desktop section a category sits in, by what the user can expect
/// after cleanup. Report-only categories are grouped by their desktop
/// decision instead.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Section {
    /// A tool or app recreates the items.
    Rebuilt,
    /// Build output inside projects; a build or install recreates it.
    BuildOutput,
    /// Nothing recreates the items.
    YourFiles,
}

/// `None` for an id outside `known_category_ids()`. Project build output
/// has its own section; otherwise `comes_back` decides.
pub fn category_section(category_id: &str) -> Option<Section> {
    if matches!(
        category_id,
        "node-modules" | "rust-targets" | "build-folders"
    ) {
        return Some(Section::BuildOutput);
    }
    comes_back(category_id).map(|back| match back {
        ComesBack::Rebuild { .. } | ComesBack::Redownload | ComesBack::AppRecreates => {
            Section::Rebuilt
        }
        ComesBack::TrashOnly | ComesBack::NotRecoverable => Section::YourFiles,
    })
}

/// Work a provider does ahead of its turn, on a thread of its own
/// ([`CleanProvider::head_start`]). It gets the scan's cancel flag and must
/// end soon after the flag is raised: the scan waits for it.
pub type HeadStart = Box<dyn FnOnce(Option<&AtomicBool>) + Send>;

pub trait CleanProvider {
    /// A provider-owned tool identifier, never an arbitrary relative filesystem path.
    fn owns_tool_id(&self, _path: &Path) -> bool {
        false
    }

    fn id(&self) -> &'static str;
    fn label(&self) -> &'static str;
    /// One English sentence on why this category's items are candidates,
    /// shown beside them on the desktop (PC-C1). Not printed by the CLI.
    fn inclusion_reason(&self) -> String;
    fn risk(&self) -> RiskLevel;

    /// Process name that should NOT be running before discover/execute.
    /// `None` means no app gating.
    fn requires_app_quit(&self) -> Option<&'static str> {
        None
    }

    /// False when a scan with `opts` must not run this category, named or
    /// not: it reads what macOS asks the person about, or what a client has
    /// not said it shows.
    fn allowed_by(&self, _opts: &crate::options::CleanOptions) -> bool {
        true
    }

    /// Every process name that must NOT be running before discover/execute:
    /// `requires_app_quit`, unless the provider gates on more than one app.
    fn quit_apps(&self) -> Vec<&'static str> {
        self.requires_app_quit().into_iter().collect()
    }

    /// The folders `discover` would offer, named without reading them. A scan
    /// that measures held caches ([`ScanContext::measures_held`]) reports them
    /// under the app that keeps the whole category back, so it has a size.
    /// Empty: the category only says that its app runs.
    fn folders_while_open(&self) -> Vec<PathBuf> {
        Vec::new()
    }

    /// Returns false when the provider is fundamentally unavailable on this
    /// system (e.g. CLI not installed). A provider that returns true here may
    /// still legitimately discover zero items.
    fn available(&self) -> bool {
        true
    }

    /// Tool whose absence makes `available()` false. Checked discovery
    /// reports such a provider as unavailable instead of omitting it.
    fn required_tool(&self) -> Option<&'static str> {
        None
    }

    /// Walks and running-app checks go through `ctx`, so they observe
    /// cancellation and record what could not be read.
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>>;

    /// The slow, read-only part of `discover` that needs nothing from the
    /// categories before it. A scan starts it beside the first category, and
    /// `discover` waits for its answer. `None` when there is nothing slow to
    /// do. Called on the scan's thread, so it must return at once; `ctx` is
    /// for app probes only, never for findings: no category is running yet.
    fn head_start(&self, _ctx: &ScanContext<'_>) -> Option<HeadStart> {
        None
    }

    /// Runs the category's own tool on `items` for `sift clean`. A category
    /// of paths (`desktop_trash_paths`, `desktop_empties_trash`) keeps this
    /// refusal: only `checked_execute` removes a path.
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        refuse_every_item(items, action, self.id(), NO_TOOL)
    }

    /// Why `sift clean`'s Hard delete never takes `item`, when only the Trash
    /// may. `None` lets the person's choice stand.
    fn hard_delete_refusal(&self, _item: &CleanItem) -> Option<&'static str> {
        None
    }

    /// Deny by default. True only when cleanup is exactly "move each listed
    /// path to Trash": the desktop then moves those paths itself and never
    /// calls `execute`. Everything else is report-only on the desktop.
    fn desktop_trash_paths(&self) -> bool {
        false
    }

    /// True when item paths come from a tool's output; such items must lie
    /// inside the home folder (see `trash_plan::protected_reason`).
    fn roots_from_tool_output(&self) -> bool {
        false
    }

    /// Why a provider without `desktop_trash_paths` is report-only.
    fn desktop_report_only_reason(&self) -> ReportOnly {
        ReportOnly::NotPerPathTrash
    }

    /// Apps that must not be running when `path` is acted on.
    fn item_apps(&self, _path: &Path) -> Vec<String> {
        self.quit_apps().into_iter().map(String::from).collect()
    }

    /// Provider-specific guard re-checked immediately before acting on
    /// `path`; `Err` carries the reason it is refused.
    fn check_item(&self, _path: &Path) -> std::result::Result<(), String> {
        Ok(())
    }

    /// The program, besides `item_apps`, that must not run while `path` goes
    /// back from the Trash: one that keeps a cache or a data folder there in
    /// memory and could mix it with the old files. Only that is asked, since
    /// `path` is in the Trash and every other rule of `check_item` reads it in
    /// its place. A program that runs or writes inside `path` itself needs no
    /// question: it would have to make `path` again first, and Put Back
    /// replaces nothing.
    fn blocks_put_back(&self, _path: &Path) -> Running {
        Running::Nobody
    }

    /// True only for `trash`: when the app asks for its row
    /// (`include_trash`), an explicitly selected row is emptied through
    /// Finder (`Removal::EmptyTrash`). `desktop_report_only` still says
    /// Destructive, so it is never moved or deleted path by path.
    fn desktop_empties_trash(&self) -> bool {
        false
    }

    /// The command the desktop may run instead of acting on paths, when the
    /// app asks for tool commands and the tool is found: `Prune` for a cache
    /// its tool prunes, `Request` for a removal its tool finishes in the
    /// background. `None` for every per-path category. `desktop_report_only`
    /// still names why a path-by-path action is not offered.
    fn desktop_tool(&self) -> Option<DesktopTool> {
        None
    }

    /// Runs the `desktop_tool` command for `item` through
    /// `tool_command::run_tool_command`; `Err` says why it failed.
    fn run_desktop_tool(&self, _item: &CleanItem) -> std::result::Result<(), String> {
        Err(format!("{} has no tool command", self.id()))
    }

    /// For a `DesktopTool::Remove` item that names no file (Homebrew's
    /// cleanup, a Docker prune): what its tool would free right now, by the
    /// same rule as its discovery size. Measured right before and right
    /// after the tool runs, so the freed bytes are the difference. `None`
    /// measures the item's path instead; `Err` says why it could not be
    /// measured.
    fn tool_freeable(&self, _item: &CleanItem) -> Option<std::result::Result<u64, String>> {
        None
    }

    /// Right before `item` is acted on: `Err` when what it was offered for
    /// no longer holds. Build output `offered_as_idle`, and a virtualenv,
    /// were listed because their project was idle at the scan, which can be
    /// days old; they are judged again now. `run` is one context for the
    /// whole run, so a project is asked once however many items it holds.
    fn recheck_idle(
        &self,
        _item: &CleanItem,
        _run: &ScanContext<'_>,
    ) -> std::result::Result<(), String> {
        Ok(())
    }

    /// For an item that names no file: the paths its tool may delete, or
    /// delete inside. A saved "Always keep" rule on, inside or above one
    /// skips the run, since no path of the item itself can carry the rule.
    /// `Err` says why they cannot be told, which skips the run too.
    fn tool_touches(&self) -> std::result::Result<Vec<std::path::PathBuf>, String> {
        Ok(Vec::new())
    }

    /// For an item that names no file: the folders its tool takes something
    /// from. One on, inside or above a folder the user leaves alone takes the
    /// item off the list. `tool_touches` unless the tool works somewhere a
    /// saved rule is not asked about.
    fn tool_works_in(&self) -> std::result::Result<Vec<std::path::PathBuf>, String> {
        self.tool_touches()
    }

    /// True when acting on the items needs administrator rights. The
    /// desktop never moves or deletes them unprivileged
    /// (`desktop_report_only`), only as administrator
    /// (`Removal::DeleteAsAdministrator`). The CLI, which never runs `sudo`,
    /// leaves such a category out unless it is named and refuses its items
    /// before `execute`.
    fn needs_admin(&self) -> bool {
        false
    }
}

/// Why `CleanProvider::execute` refuses a category that has no tool of its own.
const NO_TOOL: &str = "removed only through the checked executor";

/// Why the CLI refuses a category that `needs_admin`.
pub(crate) const NEEDS_ADMIN: &str = "needs administrator rights; the sift CLI never runs sudo";

/// Why the desktop only reports a category instead of moving its items.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReportOnly {
    /// Permanent deletion or Empty Trash.
    Destructive,
    /// Cleanup is a tool command, not a per-path move to Trash.
    NotPerPathTrash,
    /// The rule that selects items can flag data still in use.
    UnreliableMatch,
    /// Acting needs administrator rights: no unprivileged route. The app
    /// deletes such items only as administrator.
    NeedsAdministrator,
    /// Xcode is not installed, so only System Settings > General > Storage
    /// can remove the items.
    XcodeNotInstalled,
}

/// `None` when the desktop may move this provider's items to Trash.
pub fn desktop_report_only(provider: &dyn CleanProvider) -> Option<ReportOnly> {
    if provider.risk() == RiskLevel::Destructive {
        Some(ReportOnly::Destructive)
    } else if provider.needs_admin() {
        Some(ReportOnly::NeedsAdministrator)
    } else if provider.desktop_trash_paths() {
        None
    } else {
        Some(provider.desktop_report_only_reason())
    }
}

/// Whether `sift clean` removes this category's items for good whichever
/// action is chosen: it runs the category's own tool, and no tool here moves
/// anything to the Trash. False for a category it only reports.
pub fn removed_for_good(provider: &dyn CleanProvider) -> bool {
    let by_path = provider.desktop_trash_paths() || provider.desktop_empties_trash();
    !by_path
        && !provider.needs_admin()
        && provider.desktop_report_only_reason() == ReportOnly::NotPerPathTrash
        // `sift` only lists these models; `ollama rm` removes one.
        && provider.id() != ollama_models::ID
}

/// Returns every provider in canonical id order. Filtering by risk level,
/// `--category`, and runtime availability happens in `discover.rs`.
///
/// Takes `&CleanOpts` so providers needing tunables (idle_days, search
/// roots, ...) can read them at construction. M0 providers don't yet, but
/// the param exists so M1+ can land without re-threading callers.
pub fn all_providers(opts: &crate::options::CleanOptions) -> Vec<Box<dyn CleanProvider>> {
    all_providers_with(opts, Arc::new(RealRunner))
}

/// `all_providers` with the runner tool-backed providers use, so the app can
/// pass its own tool lookup and tests a mock.
pub fn all_providers_with(
    opts: &crate::options::CleanOptions,
    runner: Arc<dyn CommandRunner>,
) -> Vec<Box<dyn CleanProvider>> {
    if opts.root.is_some() {
        return folder_providers(opts, runner);
    }
    // One walk of the dev roots for the pin files both toolchain categories read.
    let pins = toolchains::PinWalk::new(search_roots(opts));
    // One pass over the running processes for the categories of apps' own folders.
    let open_files = Arc::new(super::open_files::ProcessOpenFiles::new());
    // What one of the two categories of Chromium profiles proved, the other knows.
    let proven = electron_app_caches::ProvenProfiles::of_this_process();
    // One question to Spotlight for the two categories of containers.
    let installed = app_containers::InstalledApps::new(runner.clone());
    let stores = pnpm_stores::SharedStores::default();
    vec![
        Box::new(user_logs::UserLogs),
        Box::new(xcode::XcodeDerivedData),
        Box::new(user_caches::UserCaches::with_options(
            opts,
            runner.clone(),
            stores.clone(),
        )),
        Box::new(electron_app_caches::ElectronAppCaches::with_options(
            opts,
            open_files.clone(),
            proven.clone(),
        )),
        Box::new(app_offline_data::AppOfflineData::new(
            open_files.clone(),
            proven,
        )),
        Box::new(app_containers::SandboxCaches::new(
            installed.clone(),
            open_files.clone(),
        )),
        Box::new(app_containers::GroupCaches::new(
            installed,
            open_files.clone(),
        )),
        Box::new(xcode::XcodeArchives),
        Box::new(xcode::XcodeDeviceSupport),
        Box::new(xcode::XcodePreviews),
        Box::new(xcode::XcodeCaches),
        Box::new(dev_caches::CargoCache),
        Box::new(dev_caches::NpmCache::with_runner(runner.clone())),
        Box::new(npx_packages::NpxPackages::new(runner.clone(), open_files)),
        Box::new(dev_caches::PnpmStore::with_options(
            opts,
            runner.clone(),
            stores,
        )),
        Box::new(dev_caches::YarnCache::with_runner(runner.clone())),
        Box::new(dev_caches::UvCache::with_runner(runner.clone())),
        Box::new(purged_caches::BunCache::with_runner(runner.clone())),
        Box::new(purged_caches::PipCache::with_runner(runner.clone())),
        Box::new(dot_cache::Puppeteer),
        Box::new(test_browsers::Playwright),
        Box::new(test_browsers::Cypress),
        Box::new(ai_models::HuggingFace),
        Box::new(ai_models::LmStudio),
        Box::new(ollama_models::OllamaModels),
        Box::new(dot_cache::CodexRuntimes),
        Box::new(codex_releases::CodexReleases),
        Box::new(agent_releases::AgentReleases::new()),
        Box::new(agent_transcripts::AgentTranscripts::new()),
        Box::new(agent_transcripts::AgentLogs),
        Box::new(node_modules::NodeModules::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(python_caches::PythonCaches::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(rust_targets::RustTargets::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(build_folders::BuildFolders::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(gradle_maven::GradleMaven::with_runner(runner.clone())),
        Box::new(jetbrains::JetBrains),
        Box::new(vscode::VsCode),
        Box::new(ios_simulators::IosSimulators),
        Box::new(simulator_devices::SimulatorDevices::with_runner(
            runner.clone(),
        )),
        Box::new(system_simulator_caches::SystemSimulatorCaches::with_runner(
            runner.clone(),
        )),
        Box::new(simulator_runtimes::SimulatorRuntimes::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(simulator_runtime_images::SimulatorRuntimeImages::with_runner(runner.clone())),
        Box::new(android_sdk::AndroidSdk::new(opts.idle_days)),
        Box::new(go_cache::GoCache::with_runner(runner.clone())),
        Box::new(dev_tool_caches::DevToolCaches),
        Box::new(dev_tool_caches::CondaCache::with_runner(runner.clone())),
        Box::new(toolchains::NvmVersions::new(pins.clone())),
        Box::new(toolchains::RustupToolchains::with_runner(
            runner.clone(),
            pins,
        )),
        Box::new(homebrew::Homebrew::with_runner(runner.clone())),
        Box::new(docker::Docker::with_runner(runner.clone())),
        Box::new(docker::DockerVolumes::with_runner(runner.clone())),
        Box::new(downloads_old::DownloadsOld::with_runner(
            opts.idle_days,
            runner.clone(),
        )),
        Box::new(screenshots_old::ScreenshotsOld::with_runner(
            opts.idle_days,
            runner.clone(),
        )),
        Box::new(mail_attachments::MailAttachments),
        Box::new(device_updates::DeviceUpdates),
        Box::new(device_updates::MacosInstallers::new()),
        Box::new(streaming_caches::StreamingCaches::new()),
        Box::new(chat_caches::ChatCaches::new()),
        Box::new(browser_caches::BrowserCaches::new()),
        Box::new(browser_offline_data::BrowserOfflineData),
        Box::new(browser_profiles::BrowserProfiles),
        Box::new(quarantine::Quarantine),
        Box::new(crash_reports::CrashReports),
        Box::new(app_orphans::AppOrphans::with_runner(runner.clone())),
        Box::new(time_machine_local::TimeMachineLocal::with_runner(
            runner.clone(),
        )),
        Box::new(font_quicklook_caches::FontQuicklookCaches::with_runner(
            runner,
        )),
        Box::new(trash::TrashProvider),
    ]
}

/// The categories a scan of one folder runs (`CleanOptions::root`), in
/// canonical order: the build output inside projects, which their providers
/// find by walking from the folder. Every other category looks in fixed
/// places a folder says nothing about.
pub const FOLDER_CATEGORY_IDS: &[&str] = &[
    node_modules::ID,
    python_caches::ID,
    rust_targets::ID,
    build_folders::ID,
];

/// `all_providers_with` for a scan of `opts.root`: only the build-output
/// providers, each walking from the folder with every rule it applies to the
/// home's project folders.
fn folder_providers(
    opts: &crate::options::CleanOptions,
    runner: Arc<dyn CommandRunner>,
) -> Vec<Box<dyn CleanProvider>> {
    vec![
        Box::new(node_modules::NodeModules::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(python_caches::PythonCaches::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(rust_targets::RustTargets::with_options(
            opts,
            runner.clone(),
        )),
        Box::new(build_folders::BuildFolders::with_options(opts, runner)),
    ]
}

/// Canonical list of category ids accepted by `--category`.
pub fn known_category_ids() -> &'static [&'static str] {
    &[
        "user-logs",
        "xcode-derived",
        "user-caches",
        "electron-app-caches",
        "app-offline-data",
        "sandbox-caches",
        "group-caches",
        "xcode-archives",
        "xcode-devicesupport",
        "xcode-previews",
        "xcode-caches",
        "cargo",
        "npm",
        "npx-packages",
        "pnpm",
        "yarn",
        "uv",
        "bun-cache",
        "pip-cache",
        "puppeteer",
        "playwright",
        "cypress",
        "huggingface",
        "lmstudio-models",
        "ollama-models",
        "codex-runtimes",
        "codex-releases",
        "agent-releases",
        "agent-transcripts",
        "agent-logs",
        "node-modules",
        "python-caches",
        "rust-targets",
        "build-folders",
        "gradle-maven",
        "jetbrains",
        "vscode",
        "ios-simulators",
        "simulator-devices",
        "system-simulator-caches",
        "simulator-runtimes",
        "simulator-runtime-images",
        "android-sdk",
        "go-cache",
        "dev-tool-caches",
        "conda-cache",
        "nvm-versions",
        "rustup-toolchains",
        "homebrew",
        "docker",
        "docker-volumes",
        "downloads-old",
        "screenshots-old",
        "mail-attachments",
        "device-updates",
        "macos-installers",
        "streaming-caches",
        "chat-caches",
        "browser-caches",
        "browser-offline-data",
        "browser-profiles",
        "quarantine",
        "crash-reports",
        "app-orphans",
        "time-machine-local",
        "font-quicklook-caches",
        "trash",
    ]
}

/// Whether a scan of one folder (`CleanOptions::root`) may start at
/// `folder`, inside `home` (FS15, the owner's decision of 2026-11-30): never
/// in `Library` or a hidden folder of the home, at any depth, and never in or
/// at a macOS package such as an `.app`. Those hold apps' and tools' own files
/// (an editor's extensions, a language's packages), whose `dist`,
/// `node_modules` and `__pycache__` the project rules would offer as build
/// output that comes back; an installed extension's code does not. The
/// whole-home scan keeps its own roots. `Library` is compared without case,
/// as the home's volume usually is.
pub fn folder_scan_allowed(home: &std::path::Path, folder: &std::path::Path) -> bool {
    let Ok(inside) = folder.strip_prefix(home) else {
        return false;
    };
    if let Some(first) = inside.components().next() {
        let first = first.as_os_str().to_string_lossy();
        if first.eq_ignore_ascii_case("Library") || first.starts_with('.') {
            return false;
        }
    }
    let mut at = home.to_path_buf();
    !inside.components().any(|part| {
        at.push(part);
        crate::clean::large_files::package_dir::is_package(&at)
    })
}

/// `execute` of a provider that removes nothing itself: every item is
/// refused with `reason`, and emptying the Trash is an error.
pub(crate) fn refuse_every_item(
    items: &[CleanItem],
    action: ExecAction,
    id: &str,
    reason: &str,
) -> Result<ExecReport> {
    if matches!(action, ExecAction::EmptyTrash) {
        return Err(engine_error!("{} provider does not accept EmptyTrash", id));
    }
    Ok(ExecReport {
        failed: items
            .iter()
            .map(|item| (item.path.clone(), reason.to_string()))
            .collect(),
        ..ExecReport::default()
    })
}

/// Where the walking providers search with `opts`: the one folder it names
/// (`CleanOptions::root`), else the home's project folders and those the
/// person added (`CleanOptions::project_folders`).
pub(crate) fn search_roots(opts: &crate::options::CleanOptions) -> Vec<std::path::PathBuf> {
    match &opts.root {
        Some(root) => vec![root.clone()],
        None => project_roots::with_added(dev_search_roots(), &opts.project_folders),
    }
}

/// The user's home folder from `HOME`, as every provider resolves it.
pub(crate) fn home() -> Option<std::path::PathBuf> {
    std::env::var_os("HOME").map(std::path::PathBuf::from)
}

/// Whether a process runs from `path`, asked for it as spelled and at its
/// real location, since the process list names files by their real path
/// (a symlinked home or `~/.local` would hide the runner otherwise).
pub(crate) fn running_from_either(
    open_files: &dyn crate::clean::open_files::OpenFiles,
    path: &Path,
) -> crate::clean::open_files::Running {
    use crate::clean::open_files::Running;
    match open_files.running_from(path) {
        Running::Nobody => match std::fs::canonicalize(path) {
            Ok(real) if real != path => open_files.running_from(&real),
            _ => Running::Nobody,
        },
        known => known,
    }
}

/// Whether process `pid` exists; one of another user's counts too.
pub(crate) fn pid_alive(pid: i32) -> bool {
    if pid <= 0 {
        return false;
    }
    // SAFETY: signal 0 only asks whether the process exists.
    let found = unsafe { libc::kill(pid, 0) } == 0;
    found || std::io::Error::last_os_error().raw_os_error() == Some(libc::EPERM)
}

/// True for a directory named `node_modules`. Walks for other ecosystems stop
/// there: it holds most of a dev folder's entries and the node-modules
/// provider already lists it whole.
pub(crate) fn is_node_modules(dir: &std::path::Path) -> bool {
    dir.file_name().and_then(|n| n.to_str()) == Some("node_modules")
}

/// The file build tools leave in a folder of theirs so that backups skip it.
pub(crate) const CACHE_TAG: &str = "CACHEDIR.TAG";
/// How every such file starts (<https://bford.info/cachedir/>).
const CACHE_TAG_SIGNATURE: &str = "Signature: 8a477f597d28d172789f06886806bc55";
const CACHE_TAG_BYTES: u64 = 1_024;

/// The text of `folder`'s cache tag, or `None` without a valid one and in a
/// project's own folder, which a build may be told to write into. The tag
/// alone proves no build output, as any program may write it: the caller
/// looks for its tool's name in it.
pub(crate) fn cache_tag(folder: &Path) -> Option<String> {
    use std::io::Read;
    let path = folder.join(CACHE_TAG);
    if !std::fs::symlink_metadata(&path).is_ok_and(|meta| meta.is_file()) {
        return None;
    }
    let mut text = Vec::new();
    let file = std::fs::File::open(path).ok()?;
    file.take(CACHE_TAG_BYTES).read_to_end(&mut text).ok()?;
    let text = String::from_utf8_lossy(&text).into_owned();
    (text.starts_with(CACHE_TAG_SIGNATURE) && !is_project(folder)).then_some(text)
}

/// True iff `manifest_path` exists and was modified more than `idle_days`
/// days ago. Treats unreadable mtime as "not idle" (conservative — won't
/// flag a project we can't measure).
pub(crate) fn is_idle(manifest_path: &std::path::Path, idle_days: u64) -> bool {
    let meta = match std::fs::symlink_metadata(manifest_path) {
        Ok(m) => m,
        Err(_) => return false,
    };
    let mtime = match meta.modified() {
        Ok(t) => t,
        Err(_) => return false,
    };
    let elapsed = match std::time::SystemTime::now().duration_since(mtime) {
        Ok(d) => d,
        Err(_) => return false,
    };
    elapsed.as_secs() > idle_days * 86_400
}

/// Lists immediate children of `root` as `CleanItem`s, sized via the
/// symlink-safe walk. Returns empty when `root` does not exist.
pub(crate) fn top_level_entries(
    ctx: &ScanContext<'_>,
    root: &Path,
    category_id: &str,
    category_label: &str,
    risk: RiskLevel,
) -> Vec<CleanItem> {
    let paths = list_children(root, ctx);
    let refs: Vec<&Path> = paths.iter().map(std::path::PathBuf::as_path).collect();
    let sizes = crate::clean::fs_safe::size_all_checked(&refs, ctx);
    paths
        .into_iter()
        .zip(sizes)
        .map(|(path, size)| CleanItem {
            category_id: category_id.to_string(),
            category_label: category_label.to_string(),
            path,
            size,
            risk,
            evidence: Vec::new(),
        })
        .collect()
}

/// Treats `root` itself as a single CleanItem (used for category-rooted
/// providers like xcode-derived). Returns empty when missing.
pub(crate) fn root_as_item(
    ctx: &ScanContext<'_>,
    root: &Path,
    category_id: &str,
    category_label: &str,
    risk: RiskLevel,
) -> Vec<CleanItem> {
    if !root.exists() {
        return Vec::new();
    }
    ctx.add_root(root);
    let size = dir_size_checked(root, ctx);
    vec![CleanItem {
        category_id: category_id.to_string(),
        category_label: category_label.to_string(),
        path: root.to_path_buf(),
        size,
        risk,
        evidence: Vec::new(),
    }]
}

/// `root` as one item when every entry under it could be read. One that
/// could not (macOS refuses another app's folder without Full Disk Access)
/// is not offered, since what it holds cannot be told, and is noted as
/// refused rather than as a partial read, so the rest of the scan stands.
pub(crate) fn fully_read_item(
    ctx: &ScanContext<'_>,
    root: &Path,
    category_id: &str,
    category_label: &str,
    risk: RiskLevel,
) -> Vec<CleanItem> {
    let local = ScanContext::worker(ctx.cancel_flag());
    let items = root_as_item(&local, root, category_id, category_label, risk);
    let findings = local.take_findings();
    if let Some(unreadable) = findings.unreadable.values().next() {
        ctx.note_refused(
            root,
            format!("it could not be read ({})", unreadable.first_error),
        );
        return Vec::new();
    }
    ctx.absorb(findings);
    items
}

/// Runs a discovery tool through the bounded runner. A missing tool, spawn
/// failure or timeout is an error (checked discovery reports the category
/// as failed); the exit status is left to the provider.
pub(crate) fn run_tool(
    runner: &dyn CommandRunner,
    bin: &str,
    args: &[&str],
) -> Result<CommandOutcome> {
    runner
        .output(bin, args, TOOL_TIMEOUT)
        .map_err(|e| engine_error!("{e}"))
}

/// Runs a tool's own cleanup (`bin args...`) once for all `items`: the tool
/// decides what it removes, so every item shares the outcome. Unbounded, like
/// Docker's prune, because pruning a large cache can take minutes. Rejects
/// `EmptyTrash`; a missing tool removes nothing.
pub(crate) fn execute_tool_command(
    runner: &dyn CommandRunner,
    items: &[CleanItem],
    action: ExecAction,
    provider_id: &str,
    bin: &str,
    args: &[&str],
) -> Result<ExecReport> {
    if matches!(action, ExecAction::EmptyTrash) {
        return Err(engine_error!(
            "{} provider does not accept EmptyTrash",
            provider_id
        ));
    }
    let mut report = ExecReport::default();
    if items.is_empty() {
        return Ok(report);
    }
    let failure = if !runner.which(bin) {
        Some(format!("{bin} was not found; nothing was removed"))
    } else if runner.run(bin, args).success {
        None
    } else {
        Some(format!("{bin} {} failed", args.join(" ")))
    };
    for item in items {
        match &failure {
            None => report.removed_paths.push(item.path.clone()),
            Some(reason) => report.failed.push((item.path.clone(), reason.clone())),
        }
    }
    Ok(report)
}

#[cfg(test)]
mod tests;

/// Project manifests, in the order that names a folder's project: a JS, Rust, Python,
/// Swift, CocoaPods, JVM, Dart, Go, PHP, Ruby, Elixir, C, Zig, Haskell, Elm, Clojure or
/// Godot project's own file.
const PROJECT_MANIFESTS: &[&str] = &[
    "package.json",
    "Cargo.toml",
    "pyproject.toml",
    "requirements.txt",
    "setup.py",
    "Package.swift",
    "Podfile",
    "build.gradle",
    "build.gradle.kts",
    "settings.gradle",
    "settings.gradle.kts",
    "pom.xml",
    "build.sbt",
    "pubspec.yaml",
    "go.mod",
    "composer.json",
    "Gemfile",
    "mix.exs",
    "CMakeLists.txt",
    "build.zig",
    "stack.yaml",
    "cabal.project",
    "elm.json",
    "deps.edn",
    "project.godot",
];

/// The nearest folder of `output`'s parent and its ancestors that holds a project
/// manifest: the project's manifest folder.
pub(crate) fn project_manifest_dir(output: &Path) -> Option<std::path::PathBuf> {
    output
        .parent()?
        .ancestors()
        .find(|dir| project_manifest_in(dir).is_some())
        .map(Path::to_path_buf)
}

/// The first project manifest file in `dir`.
pub(crate) fn project_manifest_in(dir: &Path) -> Option<std::path::PathBuf> {
    PROJECT_MANIFESTS
        .iter()
        .map(|name| dir.join(name))
        .find(|file| file.is_file())
}

/// Whether `dir` is a project's own folder: a manifest or a repository in it.
pub(crate) fn is_project(dir: &Path) -> bool {
    std::fs::symlink_metadata(dir.join(".git")).is_ok() || project_manifest_in(dir).is_some()
}

/// The top of the git work tree holding `dir`, if any.
pub(crate) fn repository_root_of(dir: &Path) -> Option<&Path> {
    project_activity::repository_root(dir)
}
