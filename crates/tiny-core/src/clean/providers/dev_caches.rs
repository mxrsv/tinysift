use super::home;
use crate::engine_error;
use crate::error::Result;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

use super::never_cache::root_sparing_user_data;
use super::pnpm_stores::SharedStores;
use super::tool_command::run_tool_command;
use super::{
    execute_tool_command, pnpm_stores, root_as_item, run_tool, CleanProvider, DesktopTool,
};
use crate::clean::fs_safe::{dir_size_checked, dir_size_newest_checked, is_dir_safe};
use crate::clean::open_files::Running;
use crate::clean::process::{command_line_running, running_by_command_line};
use crate::clean::scan_context::{LockReason, ScanContext};
use crate::clean::types::{CleanItem, Evidence, ExecAction, ExecReport, RiskLevel};
use crate::options::CleanOptions;
use crate::runner::CommandRunner;

/// Cache directory printed by a package manager. A tool that cannot run is
/// an error; a non-zero exit or empty output means "no cache".
pub(super) fn tool_path(
    runner: &dyn CommandRunner,
    bin: &str,
    args: &[&str],
) -> Result<Option<PathBuf>> {
    let output = run_tool(runner, bin, args)?;
    let s = output.stdout.trim();
    if !output.success() || s.is_empty() {
        return Ok(None);
    }
    Ok(Some(PathBuf::from(s)))
}

/// Refuses unless the tool still names `path` as its cache, so its prune
/// acts on the cache that was reviewed.
pub(super) fn still_tool_path(
    runner: &dyn CommandRunner,
    bin: &str,
    args: &[&str],
    path: &Path,
) -> std::result::Result<(), String> {
    match tool_path(runner, bin, args) {
        Ok(Some(now)) if now == path => Ok(()),
        Ok(Some(now)) => Err(format!("{bin} now uses {}", now.display())),
        Ok(None) => Err(format!("{bin} {} printed no path", args.join(" "))),
        Err(e) => Err(e.to_string()),
    }
}

/// A cache that its tool prunes: listed with its full size, which the prune
/// frees at most, so the size is only an upper bound.
pub(super) fn prunable_cache(
    ctx: &ScanContext<'_>,
    path: &Path,
    id: &str,
    label: &str,
    risk: RiskLevel,
) -> Vec<CleanItem> {
    if !is_dir_safe(path) {
        return Vec::new();
    }
    let items = root_as_item(ctx, path, id, label, risk);
    ctx.note_size_upper_bound(path);
    items
}

// ---------- Cargo ----------

const CARGO_ID: &str = "cargo";
const CARGO_LABEL: &str = "Cargo cache";

/// Cargo subdirs we will touch — pinned. Anything else under `~/.cargo`
/// (especially `bin/`, `config.toml`, `credentials*`) is off-limits.
const CARGO_SUBDIRS: &[&str] = &["registry/cache", "registry/src", "git/db", "git/checkouts"];
/// A build reads the sources it compiles from `registry/src` and `git/checkouts`.
const CARGO_TOOLS: &[&str] = &["cargo", "rustc"];

pub struct CargoCache;

impl CleanProvider for CargoCache {
    fn id(&self) -> &'static str {
        CARGO_ID
    }
    fn label(&self) -> &'static str {
        CARGO_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Cargo registry and git caches Cargo re-downloads on the next build".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        CARGO_TOOLS.to_vec()
    }
    fn available(&self) -> bool {
        home().map(|h| h.join(".cargo").is_dir()).unwrap_or(false)
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let h = match home() {
            Some(h) => h,
            None => return Ok(Vec::new()),
        };
        let cargo = h.join(".cargo");
        let mut items = Vec::new();
        for sub in CARGO_SUBDIRS {
            let path = cargo.join(sub);
            items.extend(root_as_item(
                ctx,
                &path,
                CARGO_ID,
                CARGO_LABEL,
                RiskLevel::Review,
            ));
        }
        Ok(items)
    }
    fn check_item(&self, path: &std::path::Path) -> std::result::Result<(), String> {
        if is_safe_cargo_path(path) {
            Ok(())
        } else {
            Err("not a pinned cargo cache dir".into())
        }
    }
}

/// Guard: returned only true for paths under `~/.cargo/<one of CARGO_SUBDIRS>`.
/// Enforced by execute() and by the desktop's per-item check.
pub fn is_safe_cargo_path(path: &std::path::Path) -> bool {
    let h = match home() {
        Some(h) => h,
        None => return false,
    };
    let cargo = h.join(".cargo");
    CARGO_SUBDIRS
        .iter()
        .any(|sub| path == cargo.join(sub).as_path())
}

// ---------- npm ----------

const NPM_ID: &str = "npm";
const NPM_LABEL: &str = "npm cache";
/// The packages npm downloads, inside the folder `npm config get cache`
/// prints. Its sibling `_npx` holds the packages `npx` runs, often servers
/// that keep running (an agent's MCP servers), so it is never offered.
const NPM_PACKAGES: &str = "_cacache";
/// npm's cache when npm is not found, so the configured one is unknown.
const NPM_DEFAULT_DIR: &str = ".npm";

pub struct NpmCache {
    runner: Arc<dyn CommandRunner>,
}

impl NpmCache {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self { runner }
    }
}

impl CleanProvider for NpmCache {
    fn id(&self) -> &'static str {
        NPM_ID
    }
    fn label(&self) -> &'static str {
        NPM_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "npm package cache npm re-downloads when needed".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    /// Also true without npm when its default cache exists: an npm that was
    /// removed leaves it behind, and one that only a version manager installed
    /// is not found by an app opened from Finder.
    fn available(&self) -> bool {
        self.runner.which("npm") || home().is_some_and(|h| default_npm_packages(&h).is_some())
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some("npm")
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        npm_cache(ctx, self.runner.as_ref(), home().as_deref())
    }
}

/// npm's packages below the cache it names, or below the default one in
/// `home` when npm is not found. npm checks each package it takes from there
/// and downloads a missing one again, so a hidden npm loses nothing.
fn npm_cache(
    ctx: &ScanContext<'_>,
    runner: &dyn CommandRunner,
    home: Option<&Path>,
) -> Result<Vec<CleanItem>> {
    let path = if runner.which("npm") {
        tool_path(runner, "npm", &["config", "get", "cache"])?.map(|path| path.join(NPM_PACKAGES))
    } else {
        home.and_then(default_npm_packages)
    };
    Ok(path
        .map(|path| root_sparing_user_data(ctx, &path, NPM_ID, NPM_LABEL, RiskLevel::Review))
        .unwrap_or_default())
}

/// The packages in npm's default cache, when it and the folder around it are
/// real folders.
fn default_npm_packages(home: &Path) -> Option<PathBuf> {
    let cache = home.join(NPM_DEFAULT_DIR);
    let packages = cache.join(NPM_PACKAGES);
    (is_dir_safe(&cache) && is_dir_safe(&packages)).then_some(packages)
}

// ---------- pnpm ----------

const PNPM_ID: &str = "pnpm";
const PNPM_LABEL: &str = "pnpm store";
const PNPM_PRUNE: &[&str] = &["store", "prune"];

/// `pgrep -f` pattern for a running pnpm: the native binary, `pnpm-native`
/// (what Corepack's `pnpm.mjs` starts for pnpm 12), its other names (`pn`,
/// `pnpx`, `pnx`), or the script Node runs for npm installs, whose process
/// name is `node`. Anchored on a path component, so `pnpm-lock.yaml` or the store
/// path `…/pnpm/store` does not match.
const PNPM_COMMAND_LINE: &str = "(^|/)(pnpm|pnpx|pn|pnx)(-native|\\.[cm]?js)?( |$)";

/// Where macOS mounts other drives.
const VOLUMES: &str = "/Volumes";

pub struct PnpmStore {
    runner: Arc<dyn CommandRunner>,
    /// Every store on the Mac, found from this home
    /// (`CleanOptions::every_pnpm_store`). `None`: only the store of the pnpm
    /// found first.
    every: Option<Every>,
}

struct Every {
    home: PathBuf,
    found: SharedStores,
}

impl PnpmStore {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            runner,
            every: None,
        }
    }

    pub(super) fn with_options(
        opts: &CleanOptions,
        runner: Arc<dyn CommandRunner>,
        found: SharedStores,
    ) -> Self {
        let home = opts.every_pnpm_store.then(home).flatten();
        Self {
            runner,
            every: home.map(|home| Every { home, found }),
        }
    }

    /// Each store as an item its own pnpm prunes, or as a locked cache.
    fn discover_every(&self, ctx: &ScanContext<'_>, every: &Every) -> Result<Vec<CleanItem>> {
        let runner = self.runner.as_ref();
        let found = every
            .found
            .get_or_init(|| pnpm_stores::stores(runner, &every.home, &|| ctx.is_cancelled()));
        if let (true, Some(failed)) = (found.stores.is_empty(), &found.unasked.failed) {
            return Err(engine_error!("{failed}"));
        }
        let mut items = Vec::new();
        for store in &found.stores {
            let pnpm = match &store.pnpm {
                None => Err(match found.unasked.why() {
                    None => LockReason::NoMatchingPnpm,
                    Some(detail) => LockReason::Unknown { detail },
                }),
                Some(pnpm) => store_lock(&store.path).map_or(Ok(pnpm), Err),
            };
            match pnpm {
                Err(reason) => {
                    ctx.note_locked(&store.path, reason, dir_size_checked(&store.path, ctx));
                }
                Ok(pnpm) => {
                    let mut found =
                        prunable_cache(ctx, &store.path, PNPM_ID, PNPM_LABEL, RiskLevel::Review);
                    if let Some(version) = pnpm_stores::release(self.runner.as_ref(), pnpm) {
                        for item in &mut found {
                            let version = version.clone();
                            item.evidence.push(Evidence::PrunedBy { version });
                        }
                    }
                    items.extend(found);
                }
            }
        }
        Ok(items)
    }
}

/// Why a store that has its pnpm must not be pruned now.
fn store_lock(store: &Path) -> Option<LockReason> {
    pnpm_stores::unsafe_to_prune(store, Path::new(VOLUMES), &pnpm_stores::is_mounted)
}

impl CleanProvider for PnpmStore {
    fn id(&self) -> &'static str {
        PNPM_ID
    }
    fn label(&self) -> &'static str {
        PNPM_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Store packages no project references; pnpm store prune removes them and pnpm \
         re-downloads them when needed"
            .into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    /// The native binary; `check_item` also finds pnpm run by Node.
    fn requires_app_quit(&self) -> Option<&'static str> {
        Some("pnpm")
    }
    /// With `every`, a store can be there when no pnpm is on the search path.
    fn available(&self) -> bool {
        self.runner.which("pnpm")
            || self
                .every
                .as_ref()
                .is_some_and(|every| pnpm_stores::may_exist(&every.home))
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some("pnpm")
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        if let Some(every) = &self.every {
            return self.discover_every(ctx, every);
        }
        let path = match tool_path(self.runner.as_ref(), "pnpm", &["store", "path"])? {
            Some(p) => p,
            None => return Ok(Vec::new()),
        };
        Ok(prunable_cache(
            ctx,
            &path,
            PNPM_ID,
            PNPM_LABEL,
            RiskLevel::Review,
        ))
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_tool_command(
            self.runner.as_ref(),
            items,
            action,
            PNPM_ID,
            "pnpm",
            PNPM_PRUNE,
        )
    }
    /// With `every`, never the Trash route a `Prune` has: moving a store away
    /// breaks what links into it (`pnpm_stores`).
    fn desktop_tool(&self) -> Option<DesktopTool> {
        if self.every.is_some() {
            return Some(DesktopTool::Remove { sure: false });
        }
        self.runner.which("pnpm").then_some(DesktopTool::Prune)
    }
    fn run_desktop_tool(&self, item: &CleanItem) -> std::result::Result<(), String> {
        let Some(every) = &self.every else {
            return run_tool_command(self.runner.as_ref(), "pnpm", PNPM_PRUNE);
        };
        let pnpm = pnpm_stores::pnpm_of(self.runner.as_ref(), &every.home, &item.path)?;
        // Sizing a large store and finding its pnpm take a while.
        self.check_item(&item.path)?;
        run_tool_command(self.runner.as_ref(), &pnpm, PNPM_PRUNE)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        match command_line_running(self.runner.as_ref(), PNPM_COMMAND_LINE) {
            Ok(false) => {}
            Ok(true) => return Err("pnpm is running".into()),
            Err(e) => return Err(format!("running-pnpm check failed: {e}")),
        }
        // `run_desktop_tool` asks for the store's pnpm again, right before it runs it.
        if self.every.is_some() {
            return match store_lock(path) {
                None => Ok(()),
                Some(LockReason::DriveDisconnected { drive }) => Err(format!(
                    "a project that uses it is on {drive}, which is not connected"
                )),
                Some(LockReason::Unknown { detail }) => Err(detail),
                Some(reason) => Err(format!("{reason:?}")),
            };
        }
        still_tool_path(self.runner.as_ref(), "pnpm", &["store", "path"], path)
    }
    fn blocks_put_back(&self, _path: &Path) -> Running {
        running_by_command_line(self.runner.as_ref(), PNPM_COMMAND_LINE, "pnpm")
    }
}

// ---------- yarn ----------

const YARN_ID: &str = "yarn";
const YARN_LABEL: &str = "yarn cache";

pub struct YarnCache {
    runner: Arc<dyn CommandRunner>,
}

impl YarnCache {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self { runner }
    }
}

impl CleanProvider for YarnCache {
    fn id(&self) -> &'static str {
        YARN_ID
    }
    fn label(&self) -> &'static str {
        YARN_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Yarn package cache Yarn re-downloads when needed".into()
    }
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn desktop_trash_paths(&self) -> bool {
        true
    }
    fn available(&self) -> bool {
        self.runner.which("yarn")
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some("yarn")
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let path = match tool_path(self.runner.as_ref(), "yarn", &["cache", "dir"])? {
            Some(p) => p,
            None => return Ok(Vec::new()),
        };
        Ok(root_sparing_user_data(
            ctx,
            &path,
            YARN_ID,
            YARN_LABEL,
            RiskLevel::Review,
        ))
    }
}

// ---------- uv ----------

const UV_ID: &str = "uv";
const UV_LABEL: &str = "uv cache";
const UV_CACHE_DIR: &[&str] = &["cache", "dir"];
const UV_PRUNE: &[&str] = &["cache", "prune"];
/// uv's cache when uv is not found, so the configured one is unknown.
const UV_DEFAULT_DIR: &str = ".cache/uv";
/// What uv writes in its cache and asks for before it clears one.
const UV_TAG: &str = "CACHEDIR.TAG";
const UV_TAG_SIGNATURE: &str = "Signature: 8a477f597d28d172789f06886806bc55";
/// The folders below uv's cache that hold environments, by release:
/// `environments-v2`.
const UV_ENVIRONMENTS: &str = "environments-v";
/// What makes a folder a Python environment.
const PYTHON_ENVIRONMENT: &str = "pyvenv.cfg";
const DAY: i64 = 24 * 60 * 60;
const UV_TRASH_ONLY: &str =
    "uv was not found, and a virtualenv may link into its cache, so it only \
                             goes to the Trash";

pub struct UvCache {
    runner: Arc<dyn CommandRunner>,
    home: Option<PathBuf>,
}

impl UvCache {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self {
            runner,
            home: home(),
        }
    }

    /// uv's default cache, when no uv is found to prune it.
    fn left_behind(&self) -> Option<PathBuf> {
        let found = self.runner.which("uv");
        self.home
            .as_deref()
            .filter(|_| !found)
            .and_then(default_uv_cache)
    }
}

impl CleanProvider for UvCache {
    fn id(&self) -> &'static str {
        UV_ID
    }
    fn label(&self) -> &'static str {
        UV_LABEL
    }
    fn inclusion_reason(&self) -> String {
        if self.runner.which("uv") {
            return "uv cache entries nothing uses any more; uv cache prune removes them".into();
        }
        "Package cache of a uv that is not found; uv downloads packages again if it returns".into()
    }
    /// Review although a prune removes only unreferenced entries: it is
    /// permanent whichever action is chosen, so `tiny clean` must not tick it
    /// under "Move to Trash (recoverable)".
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    fn quit_apps(&self) -> Vec<&'static str> {
        vec!["uv", "uvx"]
    }
    /// Also true without uv when its default cache exists.
    fn available(&self) -> bool {
        self.runner.which("uv") || self.left_behind().is_some()
    }
    /// Only without uv: then nothing can prune the cache, and it goes as one
    /// folder. A uv that is found prunes its own.
    fn desktop_trash_paths(&self) -> bool {
        !self.runner.which("uv")
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some("uv")
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        if self.runner.which("uv") {
            return uv_cache(ctx, self.runner.as_ref());
        }
        Ok(self
            .left_behind()
            .map(|cache| left_behind_uv_cache(ctx, &cache))
            .unwrap_or_default())
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_tool_command(self.runner.as_ref(), items, action, UV_ID, "uv", UV_PRUNE)
    }
    /// Asked again at the run: a uv that went away since the scan would turn
    /// its prune into a deletion of the whole folder.
    fn hard_delete_refusal(&self, item: &CleanItem) -> Option<&'static str> {
        (item.evidence.contains(&Evidence::OwningAppUnknown) || !self.runner.which("uv"))
            .then_some(UV_TRASH_ONLY)
    }
    /// None without uv: its default cache is a folder like any other then
    /// (`desktop_trash_paths`).
    fn desktop_tool(&self) -> Option<DesktopTool> {
        self.runner.which("uv").then_some(DesktopTool::Prune)
    }
    fn run_desktop_tool(&self, _item: &CleanItem) -> std::result::Result<(), String> {
        run_tool_command(self.runner.as_ref(), "uv", UV_PRUNE)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        if self.runner.which("uv") {
            return still_tool_path(self.runner.as_ref(), "uv", UV_CACHE_DIR, path);
        }
        if self.left_behind().as_deref() != Some(path) {
            return Err("not uv's default cache".into());
        }
        let ctx = ScanContext::worker(None);
        let (_, newest) = dir_size_newest_checked(path, &ctx);
        if !ctx.take_findings().unreadable.is_empty() {
            return Err("part of it could not be read".into());
        }
        match left_behind_lock(path, newest) {
            None => Ok(()),
            Some(LockReason::UsedRecently) => Err("it changed in the last 24 hours".into()),
            Some(LockReason::Unknown { detail }) => Err(detail),
            Some(reason) => Err(format!("{reason:?}")),
        }
    }
}

/// uv's default cache below `home`, when every folder to it is real and uv's
/// own tag in it says that it is a cache.
fn default_uv_cache(home: &Path) -> Option<PathBuf> {
    let cache = home.join(UV_DEFAULT_DIR);
    let real = cache
        .ancestors()
        .take_while(|dir| *dir != home)
        .all(is_dir_safe);
    let tag = cache.join(UV_TAG);
    let tagged = real
        && std::fs::symlink_metadata(&tag).is_ok_and(|meta| meta.is_file() && meta.len() < 4096)
        && std::fs::read(&tag).is_ok_and(|text| text.starts_with(UV_TAG_SIGNATURE.as_bytes()));
    tagged.then_some(cache)
}

/// The whole cache a missing uv left, or why it stays. "Not found" is no proof
/// that uv is gone (mise, conda and an app may keep one this cannot see), so a
/// cache that changed within the last day stays. One that is only read does not
/// change, and a virtualenv installed with `link-mode = "symlink"` links into
/// it, which nothing in it shows. So it is offered as what no app claims: never
/// ticked ahead, and only to the Trash.
fn left_behind_uv_cache(ctx: &ScanContext<'_>, cache: &Path) -> Vec<CleanItem> {
    let local = ScanContext::worker(ctx.cancel_flag());
    let (size, newest) = dir_size_newest_checked(cache, &local);
    let findings = local.take_findings();
    if let Some(unread) = findings.unreadable.values().next() {
        let why = format!("it could not be read ({})", unread.first_error);
        // `sift` prints what was refused; the app lists what is locked.
        ctx.note_refused(cache, why.clone());
        ctx.note_locked(cache, LockReason::Unknown { detail: why }, size);
        return Vec::new();
    }
    if size == 0 {
        return Vec::new();
    }
    if let Some(reason) = left_behind_lock(cache, newest) {
        ctx.note_locked(cache, reason, size);
        return Vec::new();
    }
    ctx.absorb(findings);
    ctx.add_root(cache);
    vec![CleanItem {
        category_id: UV_ID.to_string(),
        category_label: UV_LABEL.to_string(),
        path: cache.to_path_buf(),
        size,
        risk: RiskLevel::Review,
        evidence: vec![Evidence::OwningAppUnknown],
    }]
}

fn left_behind_lock(cache: &Path, newest: Option<i64>) -> Option<LockReason> {
    match holds_environment(cache) {
        Ok(false) => {}
        Ok(true) => {
            return Some(LockReason::Unknown {
                detail: "a project may use a Python environment in it".into(),
            })
        }
        Err(e) => {
            return Some(LockReason::Unknown {
                detail: format!("its environments could not be read: {e}"),
            })
        }
    }
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_secs() as i64);
    newest
        .is_some_and(|at| at > now - DAY)
        .then_some(LockReason::UsedRecently)
}

/// Whether the cache holds an environment uv made for a script or a project
/// (`environments-v2/<name>-<hash>`). A project's `.venv` can be a link to one,
/// and without uv nothing makes it again. The environments of `uvx` tools are
/// links one folder deeper, and nothing outside the cache leads to them.
fn holds_environment(cache: &Path) -> std::io::Result<bool> {
    for entry in std::fs::read_dir(cache)? {
        let bucket = entry?;
        let named = bucket.file_name();
        if !named.to_string_lossy().starts_with(UV_ENVIRONMENTS) || !is_dir_safe(&bucket.path()) {
            continue;
        }
        for entry in std::fs::read_dir(bucket.path())? {
            let environment = entry?.path();
            match std::fs::symlink_metadata(environment.join(PYTHON_ENVIRONMENT)) {
                Ok(_) => return Ok(true),
                Err(e) if matches!(e.kind(), ErrorKind::NotFound | ErrorKind::NotADirectory) => {}
                Err(e) => return Err(e),
            }
        }
    }
    Ok(false)
}

/// The cache `uv cache dir` names, which must be absolute. A uv that answers
/// anything else lists nothing: its configured cache is unknown.
fn uv_cache(ctx: &ScanContext<'_>, runner: &dyn CommandRunner) -> Result<Vec<CleanItem>> {
    let path = match tool_path(runner, "uv", UV_CACHE_DIR)? {
        Some(path) if path.is_absolute() => path,
        _ => return Ok(Vec::new()),
    };
    Ok(prunable_cache(
        ctx,
        &path,
        UV_ID,
        UV_LABEL,
        RiskLevel::Review,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::test_support::MockRunner;

    #[test]
    fn cargo_safe_path_accepts_pinned_subdirs() {
        let h = match home() {
            Some(h) => h,
            None => return,
        };
        for sub in CARGO_SUBDIRS {
            assert!(is_safe_cargo_path(&h.join(".cargo").join(sub)));
        }
    }

    #[test]
    fn cargo_safe_path_rejects_dangerous_paths() {
        let h = match home() {
            Some(h) => h,
            None => return,
        };
        assert!(!is_safe_cargo_path(&h.join(".cargo/bin")));
        assert!(!is_safe_cargo_path(&h.join(".cargo/config.toml")));
        assert!(!is_safe_cargo_path(&h.join(".cargo/credentials")));
        assert!(!is_safe_cargo_path(&h.join(".cargo/credentials.toml")));
        assert!(!is_safe_cargo_path(&h.join(".rustup")));
        assert!(!is_safe_cargo_path(&h.join(".cargo")));
    }

    const PGREP: &str = "/usr/bin/pgrep";

    fn cache_with_a_file(root: &Path) -> PathBuf {
        let cache = root.join("cache");
        std::fs::create_dir_all(cache.join("entries")).unwrap();
        std::fs::write(cache.join("entries/blob"), vec![1u8; 8192]).unwrap();
        cache
    }

    fn printed(path: &Path) -> String {
        format!("{}\n", path.display())
    }

    fn paths(items: &[CleanItem]) -> Vec<PathBuf> {
        items.iter().map(|i| i.path.clone()).collect()
    }

    fn calls(runner: &MockRunner) -> Vec<String> {
        runner.run_calls.lock().unwrap().clone()
    }

    // ---------- npm and cargo ----------

    /// RP-06: `_npx` holds what `npx` runs, so it stays.
    #[test]
    fn npm_offers_its_package_cache_never_npx() {
        let dir = tempfile::tempdir().unwrap();
        let cache = dir.path().join(".npm");
        for sub in ["_cacache/content-v2", "_npx/0123abcd/node_modules", "_logs"] {
            std::fs::create_dir_all(cache.join(sub)).unwrap();
        }
        let runner = MockRunner::new().with_which("npm").with_exit(
            "npm",
            &["config", "get", "cache"],
            0,
            &printed(&cache),
        );
        let ctx = ScanContext::unchecked();
        let items = NpmCache::with_runner(Arc::new(runner))
            .discover(&ctx)
            .unwrap();
        assert_eq!(paths(&items), vec![cache.join("_cacache")]);
    }

    /// npm is gone or hidden: its default package cache is still offered,
    /// with the same exception for `_npx`.
    #[test]
    fn without_npm_its_default_package_cache_is_offered() {
        let dir = tempfile::tempdir().unwrap();
        let cache = dir.path().join(".npm");
        for sub in ["_cacache/content-v2", "_npx/0123abcd/node_modules", "_logs"] {
            std::fs::create_dir_all(cache.join(sub)).unwrap();
        }
        let listed = |runner: &MockRunner, home: &Path| {
            npm_cache(&ScanContext::unchecked(), runner, Some(home)).map(|items| paths(&items))
        };
        let missing = MockRunner::new();
        let offered = listed(&missing, dir.path()).unwrap();
        assert_eq!(offered, vec![cache.join("_cacache")]);
        assert!(missing.output_calls.lock().unwrap().is_empty());

        // An npm that answers nothing may keep its cache elsewhere.
        let silent = MockRunner::new().with_which("npm").with_exit(
            "npm",
            &["config", "get", "cache"],
            0,
            "",
        );
        assert!(listed(&silent, dir.path()).unwrap().is_empty());

        // A link is not followed.
        let linked = tempfile::tempdir().unwrap();
        std::os::unix::fs::symlink(&cache, linked.path().join(".npm")).unwrap();
        assert!(listed(&missing, linked.path()).unwrap().is_empty());
    }

    /// RP-06: a build compiles from the registry sources.
    #[test]
    fn cargo_waits_for_cargo_and_rustc() {
        assert_eq!(CargoCache.quit_apps(), ["cargo", "rustc"]);
        assert_eq!(CargoCache.item_apps(Path::new("/x")), ["cargo", "rustc"]);
    }

    // ---------- uv ----------

    #[test]
    fn uv_lists_the_cache_uv_names_as_an_upper_bound() {
        let dir = tempfile::tempdir().unwrap();
        let cache = cache_with_a_file(dir.path());
        let runner =
            MockRunner::new()
                .with_which("uv")
                .with_exit("uv", UV_CACHE_DIR, 0, &printed(&cache));
        let ctx = ScanContext::unchecked();
        let items = uv_cache(&ctx, &runner).unwrap();
        assert_eq!(paths(&items), vec![cache.clone()]);
        assert_eq!(items[0].risk, RiskLevel::Review);
        assert_eq!(
            UvCache::with_runner(Arc::new(runner)).risk(),
            RiskLevel::Review
        );
        assert!(items[0].size >= 8192);
        // `uv cache prune` removes only what nothing uses, so at most this.
        assert!(ctx.take_findings().size_upper_bound.contains(&cache));
    }

    #[test]
    fn uv_lists_nothing_when_it_names_no_absolute_cache() {
        let dir = tempfile::tempdir().unwrap();
        // The default exists but is not a fallback: uv may use another.
        std::fs::create_dir_all(dir.path().join(UV_DEFAULT_DIR)).unwrap();
        // `src` exists relative to the test's working directory.
        for (status, stdout) in [(0, "src\n"), (0, ""), (2, "/abs/uv\n")] {
            let runner =
                MockRunner::new()
                    .with_which("uv")
                    .with_exit("uv", UV_CACHE_DIR, status, stdout);
            let items = uv_cache(&ScanContext::unchecked(), &runner).unwrap();
            assert!(items.is_empty(), "{status} {stdout:?}");
        }
    }

    /// A cache uv left in `home`, unchanged for two days.
    fn left_by_uv(home: &Path) -> PathBuf {
        let cache = home.join(UV_DEFAULT_DIR);
        std::fs::create_dir_all(cache.join("archive-v0")).unwrap();
        std::fs::write(cache.join(UV_TAG), UV_TAG_SIGNATURE).unwrap();
        std::fs::write(cache.join("archive-v0/blob"), vec![1u8; 8192]).unwrap();
        for file in [UV_TAG, "archive-v0/blob"] {
            set_age(&cache.join(file), 2 * DAY);
        }
        cache
    }

    fn set_age(file: &Path, seconds: i64) {
        let at = SystemTime::now() - std::time::Duration::from_secs(seconds as u64);
        let file = std::fs::File::options().write(true).open(file).unwrap();
        file.set_modified(at).unwrap();
    }

    fn without_uv(home: &Path) -> UvCache {
        UvCache {
            runner: Arc::new(MockRunner::new()),
            home: Some(home.to_path_buf()),
        }
    }

    /// What a scan without uv offers, and why what it does not offer stays.
    fn scanned(home: &Path) -> (Vec<PathBuf>, Vec<LockReason>) {
        let ctx = ScanContext::unchecked();
        let items = without_uv(home).discover(&ctx).unwrap();
        let locked = ctx.take_findings().locked;
        let reasons = locked.into_iter().map(|locked| locked.reason).collect();
        (paths(&items), reasons)
    }

    #[test]
    fn without_uv_its_default_cache_goes_as_a_folder() {
        use crate::clean::trash_plan::{can_hard_delete, removal_for, DeleteMode, Removal};
        let dir = tempfile::tempdir().unwrap();
        let cache = left_by_uv(dir.path());
        let uv = without_uv(dir.path());
        assert!(uv.available());
        assert!(uv.desktop_trash_paths());
        assert_eq!(uv.desktop_tool(), None);
        let items = uv.discover(&ScanContext::unchecked()).unwrap();
        assert_eq!(paths(&items), vec![cache.clone()]);
        assert_eq!(uv.check_item(&cache), Ok(()));
        assert!(uv.check_item(&dir.path().join("elsewhere")).is_err());
        // A virtualenv may link into it: the Trash in every mode.
        for mode in [DeleteMode::Trash, DeleteMode::Permanent] {
            let removal = removal_for(&items[0], &[], mode, None);
            assert_eq!(removal, Removal::MoveToTrash);
        }
        assert!(!can_hard_delete(&uv, &items[0]));
        // uv's own command never runs, and nothing stands in for it.
        let report = uv.execute(&items, ExecAction::HardDelete).unwrap();
        assert!(report.removed_paths.is_empty());
        assert!(cache.exists());
    }

    #[test]
    fn a_found_uv_keeps_its_cache_from_going_as_a_folder() {
        let dir = tempfile::tempdir().unwrap();
        let cache = left_by_uv(dir.path());
        let uv = UvCache {
            runner: Arc::new(MockRunner::new().with_which("uv")),
            ..without_uv(dir.path())
        };
        assert!(!uv.desktop_trash_paths());
        assert!(uv.check_item(&cache).is_err(), "uv names no cache");
        // Listed while uv was found, then run once it is gone.
        let pruned = CleanItem {
            category_id: UV_ID.to_string(),
            category_label: UV_LABEL.to_string(),
            path: cache,
            size: 1,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        };
        assert_eq!(uv.hard_delete_refusal(&pruned), None);
        let gone = without_uv(dir.path());
        assert_eq!(gone.hard_delete_refusal(&pruned), Some(UV_TRASH_ONLY));
    }

    #[test]
    fn a_cache_used_within_the_last_day_stays_without_uv() {
        let dir = tempfile::tempdir().unwrap();
        let cache = left_by_uv(dir.path());
        set_age(&cache.join("archive-v0/blob"), 60);
        assert_eq!(
            scanned(dir.path()),
            (vec![], vec![LockReason::UsedRecently])
        );
        assert!(without_uv(dir.path()).check_item(&cache).is_err());
    }

    /// As uv 0.14 lays them out: a script's or project's environment is a
    /// folder, a `uvx` tool's is a link one folder deeper.
    #[test]
    fn a_cache_with_a_projects_environment_stays_without_uv() {
        let dir = tempfile::tempdir().unwrap();
        let cache = left_by_uv(dir.path());
        let tool = cache.join("environments-v2/62d60e549a3c48c9");
        std::fs::create_dir_all(&tool).unwrap();
        std::os::unix::fs::symlink("../../archive-v0/x", tool.join("f9f1a148b2a4282b")).unwrap();
        assert_eq!(scanned(dir.path()), (vec![cache.clone()], vec![]));

        let project = cache.join("environments-v2/app-0cccf39194affe07");
        std::fs::create_dir_all(&project).unwrap();
        std::fs::write(project.join(PYTHON_ENVIRONMENT), "home = /usr").unwrap();
        set_age(&project.join(PYTHON_ENVIRONMENT), 2 * DAY);
        let (items, reasons) = scanned(dir.path());
        assert!(items.is_empty());
        assert!(matches!(&reasons[..], [LockReason::Unknown { .. }]));
        assert!(without_uv(dir.path()).check_item(&cache).is_err());
    }

    #[test]
    fn a_cache_that_cannot_be_read_whole_stays_without_uv() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let cache = left_by_uv(dir.path());
        let closed = cache.join("closed");
        std::fs::create_dir(&closed).unwrap();
        let mode = std::fs::Permissions::from_mode;
        std::fs::set_permissions(&closed, mode(0o000)).unwrap();
        let ctx = ScanContext::unchecked();
        let items = without_uv(dir.path()).discover(&ctx).unwrap();
        let checked = without_uv(dir.path()).check_item(&cache);
        std::fs::set_permissions(&closed, mode(0o700)).unwrap();
        assert!(items.is_empty());
        let findings = ctx.take_findings();
        assert_eq!((findings.refused.len(), findings.locked.len()), (1, 1));
        assert!(checked.is_err());
    }

    #[test]
    fn only_a_real_folder_with_uvs_tag_counts_as_its_cache() {
        let dir = tempfile::tempdir().unwrap();
        let cache = left_by_uv(dir.path());
        std::fs::write(cache.join(UV_TAG), "mine").unwrap();
        assert!(!without_uv(dir.path()).available(), "not uv's tag");
        assert_eq!(scanned(dir.path()), (vec![], vec![]));

        let real = tempfile::tempdir().unwrap();
        left_by_uv(real.path());
        let linked = tempfile::tempdir().unwrap();
        std::os::unix::fs::symlink(real.path().join(".cache"), linked.path().join(".cache"))
            .unwrap();
        assert_eq!(scanned(linked.path()), (vec![], vec![]));
    }

    #[test]
    fn uv_is_skipped_while_uv_or_uvx_runs() {
        use crate::clean::discover::{discover_checked, CategoryOutcome};
        use crate::clean::process::test_support::MockChecker;
        let runner = Arc::new(MockRunner::new().with_which("uv"));
        let providers: Vec<Box<dyn CleanProvider>> =
            vec![Box::new(UvCache::with_runner(runner.clone()))];
        let checker = MockChecker::with_running(["uvx"]);
        let found = discover_checked(&providers, &ScanContext::new(None, &checker), None);
        assert!(matches!(
            &found.categories[0].outcome,
            CategoryOutcome::AppRunning { app } if app == "uvx"
        ));
        assert!(runner.output_calls.lock().unwrap().is_empty());
        // The executors re-check the same names right before pruning.
        assert_eq!(providers[0].item_apps(Path::new("/x")), ["uv", "uvx"]);
    }

    #[test]
    fn uv_prunes_with_its_own_command_only_the_reviewed_cache() {
        let dir = tempfile::tempdir().unwrap();
        let cache = cache_with_a_file(dir.path());
        let runner = Arc::new(
            MockRunner::new()
                .with_which("uv")
                .with_exit("uv", UV_CACHE_DIR, 0, &printed(&cache))
                .with_response("uv", UV_PRUNE, true, ""),
        );
        let uv = UvCache::with_runner(runner.clone());
        assert!(!uv.desktop_trash_paths());
        assert!(uv.check_item(&cache).is_ok());
        assert_eq!(
            uv.check_item(&dir.path().join("elsewhere")),
            Err(format!("uv now uses {}", cache.display()))
        );
        let item = CleanItem {
            category_id: UV_ID.into(),
            category_label: UV_LABEL.into(),
            path: cache.clone(),
            size: 1,
            risk: RiskLevel::Safe,
            evidence: Vec::new(),
        };
        assert!(uv
            .execute(std::slice::from_ref(&item), ExecAction::EmptyTrash)
            .is_err());
        let report = uv.execute(&[item], ExecAction::Trash).unwrap();
        assert_eq!(report.removed_paths, vec![cache.clone()]);
        assert_eq!(calls(&runner), ["uv cache prune"]);
        assert!(cache.exists(), "uv decides what to remove");
    }

    #[test]
    fn the_desktop_prunes_with_uv_or_pnpm_bounded_and_only_when_found() {
        let item = |id: &str| CleanItem {
            category_id: id.into(),
            category_label: id.into(),
            path: PathBuf::from("/reviewed/cache"),
            size: 1,
            risk: RiskLevel::Safe,
            evidence: Vec::new(),
        };
        let missing: Arc<dyn CommandRunner> = Arc::new(MockRunner::new());
        assert_eq!(UvCache::with_runner(missing.clone()).desktop_tool(), None);
        assert_eq!(PnpmStore::with_runner(missing).desktop_tool(), None);

        let runner = Arc::new(
            MockRunner::new()
                .with_which("uv")
                .with_which("pnpm")
                .with_exit("uv", UV_PRUNE, 0, "")
                .with_exit("pnpm", PNPM_PRUNE, 1, ""),
        );
        let uv = UvCache::with_runner(runner.clone());
        let pnpm = PnpmStore::with_runner(runner.clone());
        assert_eq!(uv.desktop_tool(), Some(DesktopTool::Prune));
        assert_eq!(pnpm.desktop_tool(), Some(DesktopTool::Prune));
        assert_eq!(uv.run_desktop_tool(&item(UV_ID)), Ok(()));
        assert!(pnpm.run_desktop_tool(&item(PNPM_ID)).is_err());
        let bounded = runner.output_calls.lock().unwrap().clone();
        assert_eq!(bounded, ["uv cache prune", "pnpm store prune"]);
        assert!(calls(&runner).is_empty(), "never the CLI's unbounded run");
    }

    // ---------- pnpm ----------

    fn pnpm_runner(store: &Path, pgrep_status: i32) -> MockRunner {
        MockRunner::new()
            .with_which("pnpm")
            .with_exit("pnpm", &["store", "path"], 0, &printed(store))
            .with_exit(
                PGREP,
                &["-a", "-f", "--", PNPM_COMMAND_LINE],
                pgrep_status,
                "",
            )
    }

    #[test]
    fn the_running_pnpm_pattern_matches_what_pnpm_runs_as_and_nothing_else() {
        // `pgrep -f` and `grep -E` take the same extended regular expressions.
        let matches = |line: &str| {
            let mut grep = std::process::Command::new("/usr/bin/grep")
                .args(["-E", "-q", "--", PNPM_COMMAND_LINE])
                .stdin(std::process::Stdio::piped())
                .spawn()
                .unwrap();
            std::io::Write::write_all(&mut grep.stdin.take().unwrap(), line.as_bytes()).unwrap();
            grep.wait().unwrap().success()
        };
        for running in [
            "/opt/homebrew/bin/pnpm store prune",
            "node /Users/me/.nvm/versions/node/v24/lib/node_modules/pnpm/bin/pnpm.cjs install",
            "/Users/me/.cache/node/corepack/v1/pnpm/12.3.4/bin/pnpm-native store prune",
        ] {
            assert!(matches(running), "{running}");
        }
        for other in [
            "/usr/bin/vim pnpm-lock.yaml",
            "/Users/me/Library/pnpm/store/v11",
            "/usr/bin/pnpm-native-helper run",
        ] {
            assert!(!matches(other), "{other}");
        }
    }

    #[test]
    fn pnpm_store_is_pruned_by_pnpm_never_moved() {
        let dir = tempfile::tempdir().unwrap();
        let store = cache_with_a_file(dir.path());
        let runner = Arc::new(pnpm_runner(&store, 1).with_response("pnpm", PNPM_PRUNE, true, ""));
        let pnpm = PnpmStore::with_runner(runner.clone());
        assert!(!pnpm.desktop_trash_paths());
        let ctx = ScanContext::unchecked();
        let items = pnpm.discover(&ctx).unwrap();
        assert_eq!(paths(&items), vec![store.clone()]);
        assert!(ctx.take_findings().size_upper_bound.contains(&store));
        assert!(pnpm.check_item(&store).is_ok());
        let report = pnpm.execute(&items, ExecAction::Trash).unwrap();
        assert_eq!(report.removed_paths, vec![store.clone()]);
        assert!(report.failed.is_empty());
        assert_eq!(calls(&runner), ["pnpm store prune"]);
        assert!(
            store.join("entries/blob").exists(),
            "nothing moved or deleted"
        );
    }

    #[test]
    fn pnpm_is_refused_while_it_runs_or_when_that_is_unknown() {
        let dir = tempfile::tempdir().unwrap();
        let store = cache_with_a_file(dir.path());
        // Native pnpm is a process name; pnpm run by Node is only on the command line.
        let native = PnpmStore::with_runner(Arc::new(pnpm_runner(&store, 1)));
        assert_eq!(native.quit_apps(), ["pnpm"]);
        let running = PnpmStore::with_runner(Arc::new(pnpm_runner(&store, 0)));
        assert_eq!(running.check_item(&store), Err("pnpm is running".into()));
        let unknown = PnpmStore::with_runner(Arc::new(pnpm_runner(&store, 2)));
        assert!(unknown
            .check_item(&store)
            .unwrap_err()
            .starts_with("running-pnpm check failed"));
        assert!(matches!(
            unknown.blocks_put_back(&store),
            Running::CannotTell(_)
        ));
        let failed = Arc::new(MockRunner::new().with_which("pnpm").with_output(
            PGREP,
            &["-a", "-f", "--", PNPM_COMMAND_LINE],
            Err(crate::runner::CommandError::Timeout {
                bin: PGREP.into(),
                timeout_ms: 5000,
            }),
        ));
        assert!(PnpmStore::with_runner(failed.clone())
            .check_item(&store)
            .is_err());
        assert!(calls(&failed).is_empty());
    }

    #[test]
    fn pnpm_prune_is_refused_when_pnpm_now_uses_another_store() {
        let dir = tempfile::tempdir().unwrap();
        let reviewed = cache_with_a_file(dir.path());
        let runner = Arc::new(pnpm_runner(&dir.path().join("other"), 1));
        let pnpm = PnpmStore::with_runner(runner.clone());
        assert!(pnpm
            .check_item(&reviewed)
            .unwrap_err()
            .starts_with("pnpm now uses"));
        assert!(calls(&runner).is_empty());
    }

    fn every(home: &Path, runner: Arc<MockRunner>) -> PnpmStore {
        PnpmStore {
            runner,
            every: Some(Every {
                home: home.to_path_buf(),
                found: SharedStores::default(),
            }),
        }
    }

    fn default_store(home: &Path, format: &str) -> PathBuf {
        let store = home.join(pnpm_stores::DEFAULT_STORES).join(format);
        std::fs::create_dir_all(store.join("files")).unwrap();
        std::fs::write(store.join("files/f"), [1u8; 8192]).unwrap();
        store
    }

    /// App Caches cuts such a store out, so the category must still run to
    /// list it.
    #[test]
    fn a_store_found_only_in_the_caches_is_listed_without_any_pnpm() {
        let home = tempfile::tempdir().unwrap();
        let pnpm = every(home.path(), Arc::new(MockRunner::new()));
        assert!(!pnpm.available());
        let store = home.path().join("Library/Caches/pnpm-store/v10");
        std::fs::create_dir_all(store.join("files/0a")).unwrap();
        std::fs::write(store.join("files/0a/f"), [1u8; 8192]).unwrap();
        assert!(pnpm.available());
        let ctx = ScanContext::unchecked();
        assert!(pnpm.discover(&ctx).unwrap().is_empty());
        let locked = ctx.take_findings().locked;
        assert_eq!(locked.len(), 1);
        assert_eq!(
            (&locked[0].path, &locked[0].reason),
            (&store, &LockReason::NoMatchingPnpm)
        );
    }

    /// The store's own pnpm prunes it, in either delete mode: no route moves
    /// a store, which other folders link into.
    #[test]
    fn every_store_is_pruned_by_its_own_pnpm_and_one_without_is_locked() {
        let home = tempfile::tempdir().unwrap();
        let (v10, v11) = (
            default_store(home.path(), "v10"),
            default_store(home.path(), "v11"),
        );
        let runner = Arc::new(
            pnpm_runner(&v11, 1)
                .with_exit("pnpm", PNPM_PRUNE, 0, "")
                .with_exit("pnpm", &["--version"], 0, "12.18.0\n"),
        );
        let pnpm = every(home.path(), runner.clone());
        assert_eq!(
            pnpm.desktop_tool(),
            Some(DesktopTool::Remove { sure: false })
        );
        let ctx = ScanContext::unchecked();
        let items = pnpm.discover(&ctx).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, v11);
        assert!(items[0].evidence.contains(&Evidence::PrunedBy {
            version: "12.18".into()
        }));
        let findings = ctx.take_findings();
        assert!(findings.size_upper_bound.contains(&v11));
        assert_eq!(findings.locked.len(), 1);
        assert_eq!(findings.locked[0].path, v10);
        assert_eq!(findings.locked[0].reason, LockReason::NoMatchingPnpm);
        assert!(findings.locked[0].size >= 8192);

        assert_eq!(pnpm.check_item(&v11), Ok(()));
        assert_eq!(pnpm.run_desktop_tool(&items[0]), Ok(()));
        let prunes = |runner: &MockRunner| {
            let calls = runner.output_calls.lock().unwrap();
            calls.iter().filter(|c| c.ends_with("prune")).count()
        };
        assert_eq!(prunes(&runner), 1);
        // Its pnpm is gone, or names another store, since the scan.
        let other = CleanItem {
            path: v10,
            ..items[0].clone()
        };
        let refused = pnpm.run_desktop_tool(&other).unwrap_err();
        assert!(refused.starts_with("no installed pnpm"), "{refused}");
        assert_eq!(prunes(&runner), 1, "no pnpm prunes a store it does not own");
        let busy = every(home.path(), Arc::new(pnpm_runner(&v11, 0)));
        assert_eq!(busy.check_item(&v11), Err("pnpm is running".into()));
        // One that started after the check before: asked again right before.
        assert_eq!(
            busy.run_desktop_tool(&items[0]),
            Err("pnpm is running".into())
        );
    }

    #[test]
    fn a_store_whose_pnpm_does_not_answer_is_not_said_to_have_none() {
        let home = tempfile::tempdir().unwrap();
        default_store(home.path(), "v11");
        let silent =
            MockRunner::new()
                .with_which("pnpm")
                .with_exit("pnpm", &["store", "path"], 127, "");
        let ctx = ScanContext::unchecked();
        let pnpm = every(home.path(), Arc::new(silent));
        assert!(pnpm.discover(&ctx).unwrap().is_empty());
        assert_eq!(
            ctx.take_findings().locked[0].reason,
            LockReason::Unknown {
                detail: "pnpm did not name its store".into()
            }
        );
    }

    #[test]
    fn a_store_a_project_on_a_disconnected_drive_uses_is_locked() {
        let home = tempfile::tempdir().unwrap();
        let v11 = default_store(home.path(), "v11");
        std::fs::create_dir_all(v11.join("projects")).unwrap();
        let project = "/Volumes/tinysift-test-no-such-drive/app";
        std::os::unix::fs::symlink(project, v11.join("projects/a")).unwrap();
        let pnpm = every(home.path(), Arc::new(pnpm_runner(&v11, 1)));
        let ctx = ScanContext::unchecked();
        assert!(pnpm.discover(&ctx).unwrap().is_empty());
        assert_eq!(
            ctx.take_findings().locked[0].reason,
            LockReason::DriveDisconnected {
                drive: "tinysift-test-no-such-drive".into()
            }
        );
        assert!(pnpm.check_item(&v11).unwrap_err().contains("not connected"));
    }

    #[test]
    fn pnpm_command_line_pattern_matches_pnpm_and_nothing_near_it() {
        use std::io::Write;
        // pgrep -f takes an extended regex; grep -E applies the same syntax.
        let matches = |line: &str| {
            let mut grep = std::process::Command::new("/usr/bin/grep")
                .args(["-Eq", "--", PNPM_COMMAND_LINE])
                .stdin(std::process::Stdio::piped())
                .spawn()
                .unwrap();
            grep.stdin
                .take()
                .unwrap()
                .write_all(line.as_bytes())
                .unwrap();
            grep.wait().unwrap().success()
        };
        for pnpm in [
            "pnpm install",
            "/opt/homebrew/bin/pnpm add left-pad",
            "/usr/local/bin/pnpm",
            "node /Users/a/.nvm/versions/node/v24/lib/node_modules/corepack/dist/pnpm.js i",
            "node /usr/local/lib/node_modules/pnpm/bin/pnpm.cjs store prune",
            "node /a/.cache/node/corepack/v1/pnpm/11.29.1/bin/pnpm.mjs i",
            "/opt/homebrew/bin/pn install",
            "pnx create-app",
        ] {
            assert!(matches(pnpm), "{pnpm}");
        }
        for other in [
            "vim pnpm-lock.yaml",
            "ls /Users/a/Library/pnpm/store/v11",
            "node /a/node_modules/.pnpm/vite@5/node_modules/vite/bin/vite.js",
            "cat notpnpm",
            "node /a/pn-tools/x.js",
            "vim open",
            "zsh -c pnpmfile",
        ] {
            assert!(!matches(other), "{other}");
        }
    }
}
