//! Package caches whose own tool empties them: Bun (`bun pm cache rm`) and
//! pip (`pip3 cache purge`). Neither has a dry run, so like a uv or pnpm
//! prune the cache's size is only a ceiling ("up to"), never part of a sure
//! figure, and in Trash mode the folder moves to the Trash instead. pip's
//! cache is this category's only when a real `pip3` can empty it
//! ([`real_pip`]); otherwise it stays one of `user-caches`' folders. A `pip3`
//! empties only the parts its version knows, so the cache is offered only
//! while that `pip3` counts something to purge ([`nothing_to_purge`]).

use super::home;
use std::path::Path;
use std::sync::Arc;

use crate::error::Result;

use super::dev_caches::{prunable_cache, still_tool_path, tool_path};
use super::tool_command::run_tool_command;
use super::{execute_tool_command, run_tool, CleanProvider, DesktopTool};
use crate::clean::fs_safe::is_dir_safe;
use crate::clean::scan_context::ScanContext;
use crate::clean::types::{CleanItem, ExecAction, ExecReport, RiskLevel};
use crate::runner::CommandRunner;

// ---------- Bun ----------

const BUN_ID: &str = "bun-cache";
const BUN_LABEL: &str = "Bun cache";
const BUN: &str = "bun";
const BUN_CACHE_DIR: &[&str] = &["pm", "cache"];
const BUN_CLEAR: &[&str] = &["pm", "cache", "rm"];

pub struct BunCache {
    runner: Arc<dyn CommandRunner>,
}

impl BunCache {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self { runner }
    }
}

impl CleanProvider for BunCache {
    fn id(&self) -> &'static str {
        BUN_ID
    }
    fn label(&self) -> &'static str {
        BUN_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "Bun's package cache; bun pm cache rm empties it and Bun downloads packages again when \
         needed"
            .into()
    }
    /// Review: emptied for good whichever action is chosen.
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    /// An install in progress reads the cache.
    fn requires_app_quit(&self) -> Option<&'static str> {
        Some(BUN)
    }
    fn available(&self) -> bool {
        self.runner.which(BUN)
    }
    fn required_tool(&self) -> Option<&'static str> {
        Some(BUN)
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        match tool_path(self.runner.as_ref(), BUN, BUN_CACHE_DIR)? {
            Some(path) if path.is_absolute() => Ok(prunable_cache(
                ctx,
                &path,
                BUN_ID,
                BUN_LABEL,
                RiskLevel::Review,
            )),
            _ => Ok(Vec::new()),
        }
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        execute_tool_command(self.runner.as_ref(), items, action, BUN_ID, BUN, BUN_CLEAR)
    }
    fn desktop_tool(&self) -> Option<DesktopTool> {
        self.runner.which(BUN).then_some(DesktopTool::Prune)
    }
    fn run_desktop_tool(&self, _item: &CleanItem) -> std::result::Result<(), String> {
        run_tool_command(self.runner.as_ref(), BUN, BUN_CLEAR)
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        still_tool_path(self.runner.as_ref(), BUN, BUN_CACHE_DIR, path)
    }
}

// ---------- pip ----------

const PIP_ID: &str = "pip-cache";
const PIP_LABEL: &str = "pip cache";
const PIP_CACHE_DIR: &[&str] = &["cache", "dir"];
const PIP_PURGE: &[&str] = &["cache", "purge"];
const PIP_CACHE_INFO: &[&str] = &["cache", "info"];
/// pip's cache on macOS unless `PIP_CACHE_DIR` moves it.
const PIP_DEFAULT_DIR: &str = "Library/Caches/pip";
/// Real `pip3` binaries, never `/usr/bin/pip3`: without the Command Line
/// Tools that shim asks to install them, a dialog a scan must never raise.
const PIPS: &[&str] = &[
    "/opt/homebrew/bin/pip3",
    "/usr/local/bin/pip3",
    "/Library/Developer/CommandLineTools/usr/bin/pip3",
];

pub struct PipCache {
    runner: Arc<dyn CommandRunner>,
}

impl PipCache {
    pub fn with_runner(runner: Arc<dyn CommandRunner>) -> Self {
        Self { runner }
    }

    fn pip(&self) -> Option<&'static str> {
        real_pip(self.runner.as_ref())
    }
}

/// The first real `pip3` of `PIPS` the runner finds. Only then does
/// `pip-cache` own `~/Library/Caches/pip`, and `user-caches` leave it out.
pub(super) fn real_pip(runner: &dyn CommandRunner) -> Option<&'static str> {
    real_pip_from(runner, PIPS)
}

/// The first of `candidates` the runner finds; an absolute path counts only
/// when an executable file is there (`ToolLookup::resolve`).
pub(crate) fn real_pip_from<'a>(
    runner: &dyn CommandRunner,
    candidates: &[&'a str],
) -> Option<&'a str> {
    candidates.iter().copied().find(|pip| runner.which(pip))
}

/// The cache folder name `pip-cache` owns inside `~/Library/Caches`.
pub(super) const PIP_FOLDER: &str = "pip";

impl CleanProvider for PipCache {
    fn id(&self) -> &'static str {
        PIP_ID
    }
    fn label(&self) -> &'static str {
        PIP_LABEL
    }
    fn inclusion_reason(&self) -> String {
        "pip's cache of downloaded wheels and pages; pip3 cache purge empties it and pip \
         downloads them again when needed"
            .into()
    }
    /// Review: emptied for good whichever action is chosen.
    fn risk(&self) -> RiskLevel {
        RiskLevel::Review
    }
    /// Only when the default cache exists and a real `pip3` can empty it;
    /// otherwise `user-caches` lists the folder, so it is never counted twice.
    fn available(&self) -> bool {
        home().is_some_and(|h| is_dir_safe(&h.join(PIP_DEFAULT_DIR))) && self.pip().is_some()
    }
    fn roots_from_tool_output(&self) -> bool {
        true
    }
    fn discover(&self, ctx: &ScanContext<'_>) -> Result<Vec<CleanItem>> {
        let Some(h) = home() else {
            return Ok(Vec::new());
        };
        pip_cache(ctx, self.runner.as_ref(), self.pip(), &h)
    }
    fn execute(&self, items: &[CleanItem], action: ExecAction) -> Result<ExecReport> {
        let pip = self.pip().unwrap_or(PIPS[0]);
        execute_tool_command(self.runner.as_ref(), items, action, PIP_ID, pip, PIP_PURGE)
    }
    /// Never without a real `pip3`, which also lists nothing then.
    fn desktop_tool(&self) -> Option<DesktopTool> {
        self.pip().map(|_| DesktopTool::Prune)
    }
    fn run_desktop_tool(&self, _item: &CleanItem) -> std::result::Result<(), String> {
        let pip = self.pip().ok_or("pip3 was not found")?;
        // Before pip 22 a purge that finds nothing exits 1 ("No matching
        // packages"): nothing was left to remove, so nothing failed.
        run_tool_command(self.runner.as_ref(), pip, PIP_PURGE).or_else(|failure| {
            match nothing_to_purge(self.runner.as_ref(), pip) {
                true => Ok(()),
                false => Err(failure),
            }
        })
    }
    fn check_item(&self, path: &Path) -> std::result::Result<(), String> {
        let pip = self.pip().ok_or("pip3 was not found")?;
        still_tool_path(self.runner.as_ref(), pip, PIP_CACHE_DIR, path)
    }
}

/// Whether `pip` itself counts no file its purge would remove. A pip before
/// 23.3 neither counts nor empties `http-v2`, where later ones keep their
/// downloads, and none empties `selfcheck/`. False when it does not clearly
/// say so.
fn nothing_to_purge(runner: &dyn CommandRunner, pip: &str) -> bool {
    let Ok(info) = run_tool(runner, pip, PIP_CACHE_INFO) else {
        return false;
    };
    // "Number of HTTP files: 0", and "Number of wheels: 0" or, later,
    // "Number of locally built wheels: 0".
    let count = |kind: &str| {
        info.stdout.lines().find_map(|line| {
            let (name, count) = line.trim().split_once(": ")?;
            (name.starts_with("Number of ") && name.ends_with(kind))
                .then(|| count.trim().parse::<u64>().ok())?
        })
    };
    info.success() && count("HTTP files") == Some(0) && count("wheels") == Some(0)
}

/// The cache `pip` names, which must be absolute. Nothing when the default
/// is absent or no real `pip3` is found (`user-caches` lists it then), or
/// when that `pip3` has nothing in it to purge.
fn pip_cache(
    ctx: &ScanContext<'_>,
    runner: &dyn CommandRunner,
    pip: Option<&str>,
    home: &Path,
) -> Result<Vec<CleanItem>> {
    let default = home.join(PIP_DEFAULT_DIR);
    if !is_dir_safe(&default) {
        return Ok(Vec::new());
    }
    let Some(pip) = pip else {
        return Ok(Vec::new());
    };
    let path = match tool_path(runner, pip, PIP_CACHE_DIR)? {
        Some(path) if path.is_absolute() => path,
        _ => return Ok(Vec::new()),
    };
    if nothing_to_purge(runner, pip) {
        return Ok(Vec::new());
    }
    Ok(prunable_cache(
        ctx,
        &path,
        PIP_ID,
        PIP_LABEL,
        RiskLevel::Review,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runner::test_support::MockRunner;

    const BREW_PIP: &str = "/opt/homebrew/bin/pip3";

    fn cache_with_a_file(path: &Path) {
        std::fs::create_dir_all(path.join("wheels")).unwrap();
        std::fs::write(path.join("wheels/w"), vec![1u8; 8192]).unwrap();
    }

    fn printed(path: &Path) -> String {
        format!("{}\n", path.display())
    }

    fn item(id: &str, path: &Path) -> CleanItem {
        CleanItem {
            category_id: id.into(),
            category_label: id.into(),
            path: path.to_path_buf(),
            size: 1,
            risk: RiskLevel::Review,
            evidence: Vec::new(),
        }
    }

    #[test]
    fn bun_lists_the_cache_it_names_as_a_ceiling_and_empties_it_with_its_own_command() {
        let dir = tempfile::tempdir().unwrap();
        let cache = dir.path().join("install/cache");
        cache_with_a_file(&cache);
        let runner = Arc::new(
            MockRunner::new()
                .with_which(BUN)
                .with_exit(BUN, BUN_CACHE_DIR, 0, &printed(&cache))
                .with_exit(BUN, BUN_CLEAR, 0, ""),
        );
        let bun = BunCache::with_runner(runner.clone());
        let ctx = ScanContext::unchecked();
        let items = bun.discover(&ctx).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, cache);
        assert!(items[0].size >= 8192);
        assert!(ctx.take_findings().size_upper_bound.contains(&cache));
        assert!(!bun.desktop_trash_paths());
        assert_eq!(bun.desktop_tool(), Some(DesktopTool::Prune));
        assert!(bun.check_item(&cache).is_ok());
        assert!(bun.check_item(&dir.path().join("other")).is_err());
        assert_eq!(bun.run_desktop_tool(&item(BUN_ID, &cache)), Ok(()));
        let calls = runner.output_calls.lock().unwrap().clone();
        assert_eq!(calls.last().unwrap(), "bun pm cache rm");
        assert!(cache.join("wheels/w").exists(), "Bun decides what goes");
    }

    #[test]
    fn bun_lists_nothing_without_an_absolute_cache_and_offers_no_tool_without_bun() {
        let runner =
            MockRunner::new()
                .with_which(BUN)
                .with_exit(BUN, BUN_CACHE_DIR, 0, "relative\n");
        let bun = BunCache::with_runner(Arc::new(runner));
        assert!(bun.discover(&ScanContext::unchecked()).unwrap().is_empty());
        let missing = BunCache::with_runner(Arc::new(MockRunner::new()));
        assert!(!missing.available());
        assert_eq!(missing.desktop_tool(), None);
        assert_eq!(missing.quit_apps(), [BUN]);
    }

    #[test]
    fn pip_spawns_nothing_without_its_default_cache() {
        let home = tempfile::tempdir().unwrap();
        let runner = MockRunner::new().with_which(BREW_PIP);
        let items = pip_cache(
            &ScanContext::unchecked(),
            &runner,
            Some(BREW_PIP),
            home.path(),
        )
        .unwrap();
        assert!(items.is_empty());
        assert!(runner.output_calls.lock().unwrap().is_empty());
    }

    #[test]
    fn pip_lists_the_cache_a_real_pip_names_and_purges_it() {
        let home = tempfile::tempdir().unwrap();
        let cache = home.path().join(PIP_DEFAULT_DIR);
        cache_with_a_file(&cache);
        let runner = Arc::new(
            MockRunner::new()
                .with_which(BREW_PIP)
                .with_exit(BREW_PIP, PIP_CACHE_DIR, 0, &printed(&cache))
                .with_exit(BREW_PIP, PIP_PURGE, 0, ""),
        );
        let ctx = ScanContext::unchecked();
        let items = pip_cache(&ctx, runner.as_ref(), Some(BREW_PIP), home.path()).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, cache);
        assert!(ctx.take_findings().size_upper_bound.contains(&cache));
        let pip = PipCache::with_runner(runner.clone());
        assert_eq!(pip.desktop_tool(), Some(DesktopTool::Prune));
        assert!(pip.check_item(&cache).is_ok());
        assert_eq!(pip.run_desktop_tool(&item(PIP_ID, &cache)), Ok(()));
        let calls = runner.output_calls.lock().unwrap().clone();
        assert_eq!(calls.last().unwrap(), "/opt/homebrew/bin/pip3 cache purge");
    }

    /// `pip3 cache info` of pip 21.2.4, which says "Number of wheels".
    fn old_info(http: u32, wheels: u32) -> String {
        format!(
            "Package index page cache location: /c/pip/http\n\
             Package index page cache size: 0 bytes\n\
             Number of HTTP files: {http}\n\
             Wheels location: /c/pip/wheels\n\
             Wheels size: 0 bytes\n\
             Number of wheels: {wheels}\n"
        )
    }

    /// The same of pip 23.3 and later.
    fn new_info(http: u32, wheels: u32) -> String {
        format!(
            "Package index page cache location (pip v23.3+): /c/pip/http-v2\n\
             Package index page cache location (older pips): /c/pip/http\n\
             Package index page cache size: 0 bytes\n\
             Number of HTTP files: {http}\n\
             Locally built wheels location: /c/pip/wheels\n\
             Locally built wheels size: 0 bytes\n\
             Number of locally built wheels: {wheels}\n"
        )
    }

    /// MXR-240: a newer pip filled `http-v2`, which the Command Line Tools'
    /// pip 21.2.4 never empties, so every scan offered the same bytes again.
    #[test]
    fn pip_offers_its_cache_only_while_its_own_purge_has_something_to_remove() {
        let home = tempfile::tempdir().unwrap();
        let cache = home.path().join(PIP_DEFAULT_DIR);
        std::fs::create_dir_all(cache.join("http-v2")).unwrap();
        std::fs::write(cache.join("http-v2/f"), vec![1u8; 8192]).unwrap();
        let listed = |status: i32, info: &str| {
            let runner = MockRunner::new()
                .with_which(BREW_PIP)
                .with_exit(BREW_PIP, PIP_CACHE_DIR, 0, &printed(&cache))
                .with_exit(BREW_PIP, PIP_CACHE_INFO, status, info);
            pip_cache(
                &ScanContext::unchecked(),
                &runner,
                Some(BREW_PIP),
                home.path(),
            )
            .unwrap()
            .len()
        };
        assert_eq!(listed(0, &old_info(0, 0)), 0);
        assert_eq!(listed(0, &new_info(0, 0)), 0);
        for info in [old_info(3, 0), old_info(0, 1), new_info(10, 0)] {
            assert_eq!(listed(0, &info), 1, "{info}");
        }
        // Only a clear "nothing" takes the row away.
        assert_eq!(listed(1, &old_info(0, 0)), 1);
        assert_eq!(listed(0, ""), 1);
        assert_eq!(listed(0, "Number of HTTP files: 0\n"), 1);
        assert_eq!(
            listed(0, "Number of HTTP files: 0\nNumber of wheels: ?\n"),
            1
        );
    }

    /// Before pip 22 a purge with nothing to remove exits 1.
    #[test]
    fn a_failed_pip_purge_is_a_failure_only_while_something_is_left_to_purge() {
        let cache = Path::new("/c/pip");
        let purge = |info: Option<String>| {
            let mut runner = MockRunner::new().with_which(BREW_PIP).with_output(
                BREW_PIP,
                PIP_PURGE,
                Ok(crate::runner::CommandOutcome {
                    status: Some(1),
                    stdout: String::new(),
                    stderr: "ERROR: No matching packages\n".into(),
                }),
            );
            if let Some(info) = info {
                runner = runner.with_exit(BREW_PIP, PIP_CACHE_INFO, 0, &info);
            }
            PipCache::with_runner(Arc::new(runner)).run_desktop_tool(&item(PIP_ID, cache))
        };
        assert_eq!(purge(Some(old_info(0, 0))), Ok(()));
        let failed = "/opt/homebrew/bin/pip3 cache purge failed: ERROR: No matching packages";
        assert_eq!(purge(Some(old_info(2, 0))), Err(failed.into()));
        assert_eq!(purge(None), Err(failed.into()), "pip could not say");
    }

    #[test]
    fn pip_never_runs_the_system_shim_and_without_a_real_pip_lists_nothing() {
        let home = tempfile::tempdir().unwrap();
        let cache = home.path().join(PIP_DEFAULT_DIR);
        cache_with_a_file(&cache);
        // `pip3` on PATH is the shim; it is never asked anything.
        let runner = Arc::new(
            MockRunner::new()
                .with_which("pip3")
                .with_which("/usr/bin/pip3"),
        );
        let pip = PipCache::with_runner(runner.clone());
        assert_eq!(pip.desktop_tool(), None);
        let items = pip_cache(
            &ScanContext::unchecked(),
            runner.as_ref(),
            pip.pip(),
            home.path(),
        )
        .unwrap();
        assert!(items.is_empty(), "user-caches lists it instead");
        assert!(!pip.available());
        assert!(pip.check_item(&cache).is_err());
        assert!(pip.run_desktop_tool(&item(PIP_ID, &cache)).is_err());
        assert!(runner.output_calls.lock().unwrap().is_empty());
        assert!(PIPS.iter().all(|p| !p.starts_with("/usr/bin")));
    }
}
